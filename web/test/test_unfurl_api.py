import base64
import importlib.util
import io
import json
import sys
import time
from pathlib import Path

import httpx
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient
from PIL import Image

SOURCE = Path(__file__).resolve().parents[1] / "api" / "unfurl.py"
spec = importlib.util.spec_from_file_location("unfurl_api", SOURCE)
unfurl = importlib.util.module_from_spec(spec)
sys.modules["unfurl_api"] = unfurl
spec.loader.exec_module(unfurl)

FIXTURES = json.loads((Path(__file__).resolve().parents[2] / "shared" / "unfurl-fixtures.json").read_text("utf-8"))
TICKET = "0D3F5C2A-6B1E-4C7D-9A8B-1234567890AB"
PUBLIC = "93.184.216.34"


def product(**values):
    return unfurl.Product(**values)


def no_throttle():
    return unfurl.HostThrottle(interval=0)


def resolver(table):
    calls = []

    def resolve(host):
        calls.append(host)
        answer = table[host]
        return answer.pop(0) if answer and isinstance(answer[0], list) else answer

    resolve.calls = calls
    return resolve


def png(width=1000, height=800) -> bytes:
    out = io.BytesIO()
    Image.effect_noise((width, height), 80).convert("RGB").save(out, format="PNG")
    return out.getvalue()


# MARK: Shared fixtures, matched by the web and the Mac and iPhone

def test_tracking_parameters_are_stripped_like_every_client():
    for raw, expected in FIXTURES["strip"]:
        assert unfurl.strip_tracking(raw) == expected, raw


def test_amazon_and_target_are_manual_entry():
    for host, expected in FIXTURES["manual_hosts"]:
        assert unfurl.is_manual_only_host(host) is expected, host


def test_store_names_and_shopify_paths():
    for url, expected in FIXTURES["store"]:
        assert unfurl.store_name(url) == expected, url
    for url, expected in FIXTURES["shopify_path"]:
        assert unfurl.shopify_js_url(url) == expected, url


def test_prices_and_availability_normalize():
    for raw, expected in FIXTURES["availability"]:
        assert unfurl.parse_availability(raw) == expected, raw
    for raw, expected in FIXTURES["price"]:
        assert unfurl.parse_price(raw) == expected, raw


def test_pages_read_json_ld_then_opengraph():
    for page in FIXTURES["pages"]:
        found = unfurl.extract_page(page["html"], page["url"])
        assert found == product(**page["product"]), page["name"]
        assert unfurl.is_ready(found, unfurl.looks_blocked(page["html"])) is page["ready"], page["name"]


def test_shopify_product_files_and_merge():
    for case in FIXTURES["shopify"]:
        assert unfurl.extract_shopify(case["json"]) == product(**case["product"]), case["name"]
    merge = FIXTURES["merge"]
    assert unfurl.merge(product(**merge["primary"]), product(**merge["fallback"])) == product(**merge["out"])


def test_json_ld_that_nests_too_deep_is_ignored():
    deep = {"@type": "Product", "name": "Deep"}
    for _ in range(40):
        deep = {"x": deep}
    page = f'<script type="application/ld+json">{json.dumps([{"@type": "Product", "name": "Deep", "nest": deep}])}</script>'
    assert unfurl.extract_page(page, "https://deep.test/x").title == ""


# MARK: H1, SSRF

@pytest.mark.parametrize("url", [
    "ftp://shop.test/x",
    "file:///etc/passwd",
    "javascript:alert(1)",
    "gopher://shop.test/",
    "https://user:pass@shop.test/x",
    "https://shop.test@127.0.0.1/x",
    "https://shop.test:8080/x",
    "https://localhost/x",
    "https://127.0.0.1/x",
    "https://[::1]/x",
    "https://169.254.169.254/latest/meta-data/",
    "https://10.0.0.1/x",
    "https://172.16.5.4/x",
    "https://192.168.1.1/x",
    "https://100.64.0.1/x",
    "https://[fc00::1]/x",
    "https://[fe80::1]/x",
    "https://[::ffff:127.0.0.1]/x",
    "https://[::ffff:169.254.169.254]/x",
    "https://0.0.0.0/x",
    "https://2130706433/x",
    "https://0177.0.0.1/x",
    "https://0x7f.0.0.1/x",
    "https://017700000001/x",
])
def test_unsafe_targets_are_rejected_before_any_connection(url):
    with pytest.raises(unfurl.Unsafe):
        target = unfurl.check_target(url)
        unfurl.public_address(target.host, lambda host: pytest.fail("resolved a rejected target"))


def test_http_is_upgraded_and_public_targets_pass():
    target = unfurl.check_target("http://Shop.Test:80/products/mug?x=1")
    assert target.url == "https://Shop.Test/products/mug?x=1"
    assert (target.host, target.port, target.path) == ("shop.test", 443, "/products/mug?x=1")
    assert unfurl.check_target(f"https://{PUBLIC}/").host == PUBLIC


@pytest.mark.parametrize("answer", [["127.0.0.1"], ["10.1.2.3"], ["169.254.169.254"], ["::1"], ["::ffff:10.0.0.1"], ["fd12::1"], [PUBLIC, "192.168.0.9"], ["224.0.0.1"]])
def test_a_name_that_resolves_to_any_private_address_is_rejected(answer):
    with pytest.raises(unfurl.Unsafe):
        unfurl.public_address("shop.test", lambda host: list(answer))


def handler_for(routes, seen):
    def handle(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        key = (request.headers["host"], request.url.raw_path.decode())
        status, headers, body = routes[key]
        return httpx.Response(status, headers=headers, content=body)
    return handle


def test_the_request_goes_to_the_checked_address_with_the_original_host():
    seen = []
    routes = {("shop.test", "/p?a=1"): (200, {"content-type": "text/html; charset=utf-8"}, b"<html></html>")}
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    fetched = fetcher.get("http://shop.test/p?a=1", unfurl.PAGE_TYPES)
    request = seen[0]
    assert request.url.host == PUBLIC and request.url.scheme == "https"
    assert request.headers["host"] == "shop.test"
    assert request.extensions["sni_hostname"] == "shop.test"
    assert request.headers["user-agent"] == unfurl.USER_AGENT
    assert "cookie" not in request.headers and "referer" not in request.headers
    assert fetched.body == b"<html></html>" and fetched.url == "https://shop.test/p?a=1"


def test_a_redirect_to_an_internal_address_is_refused():
    seen = []
    routes = {("shop.test", "/p"): (302, {"location": "http://169.254.169.254/latest/meta-data/"}, b"")}
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    with pytest.raises(unfurl.Unsafe):
        fetcher.get("https://shop.test/p", unfurl.PAGE_TYPES)
    assert len(seen) == 1


def test_a_redirect_to_a_name_with_a_private_address_is_refused():
    seen = []
    routes = {("shop.test", "/p"): (301, {"location": "https://internal.test/admin"}, b"")}
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolver({"shop.test": [PUBLIC], "internal.test": ["10.0.0.5"]}), host_throttle=no_throttle())
    with pytest.raises(unfurl.Unsafe):
        fetcher.get("https://shop.test/p", unfurl.PAGE_TYPES)
    assert [request.headers["host"] for request in seen] == ["shop.test"]


def test_dns_rebinding_cannot_swap_in_a_private_address():
    seen = []
    routes = {
        ("rebind.test", "/p"): (302, {"location": "/again"}, b""),
        ("rebind.test", "/again"): (200, {"content-type": "text/html"}, b"secret"),
    }
    resolve = resolver({"rebind.test": [[PUBLIC], ["127.0.0.1"]]})
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolve, host_throttle=no_throttle())
    with pytest.raises(unfurl.Unsafe):
        fetcher.get("https://rebind.test/p", unfurl.PAGE_TYPES)
    assert [request.url.host for request in seen] == [PUBLIC]
    assert resolve.calls == ["rebind.test", "rebind.test"]


def test_relative_redirects_resolve_against_the_current_page():
    seen = []
    routes = {
        ("shop.test", "/collections/mugs/"): (302, {"location": "products/mug"}, b""),
        ("shop.test", "/collections/mugs/products/mug"): (301, {"location": "?variant=2"}, b""),
        ("shop.test", "/collections/mugs/products/mug?variant=2"): (200, {"content-type": "text/html"}, b"<html></html>"),
    }
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    fetched = fetcher.get("https://shop.test/collections/mugs/", unfurl.PAGE_TYPES)
    assert fetched.url == "https://shop.test/collections/mugs/products/mug?variant=2"
    assert len(seen) == 3


def test_a_redirect_to_another_scheme_is_refused():
    seen = []
    routes = {("shop.test", "/p"): (302, {"location": "ftp://shop.test/x"}, b"")}
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    with pytest.raises(unfurl.Unsafe):
        fetcher.get("https://shop.test/p", unfurl.PAGE_TYPES)
    assert len(seen) == 1


def test_a_redirect_httpx_cannot_parse_is_a_failed_fetch():
    seen = []
    routes = {("shop.test", "/p"): (302, {"location": "javascript:alert(1)"}, b"")}
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    with pytest.raises(unfurl.FetchFailed) as failed:
        fetcher.get("https://shop.test/p", unfurl.PAGE_TYPES)
    assert failed.value.reason == "redirect"
    assert len(seen) == 1


def test_redirects_are_capped():
    seen = []
    routes = {("shop.test", f"/{n}"): (302, {"location": f"/{n + 1}"}, b"") for n in range(10)}
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, seen)), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    with pytest.raises(unfurl.FetchFailed) as failed:
        fetcher.get("https://shop.test/0", unfurl.PAGE_TYPES)
    assert failed.value.reason == "redirects"
    assert len(seen) == unfurl.MAX_REDIRECTS + 1


def test_bodies_stop_at_two_megabytes():
    big = b"a" * (unfurl.BODY_LIMIT + 1)

    def streamed(request):
        return httpx.Response(200, headers={"content-type": "text/html"}, stream=httpx.ByteStream(big))

    fetcher = unfurl.SafeFetcher(httpx.MockTransport(streamed), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    with pytest.raises(unfurl.FetchFailed) as failed:
        fetcher.get("https://shop.test/big", unfurl.PAGE_TYPES)
    assert failed.value.reason == "too_large"

    declared = lambda request: httpx.Response(200, headers={"content-type": "text/html", "content-length": str(unfurl.BODY_LIMIT + 1)}, content=b"")  # noqa: E731
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(declared), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
    with pytest.raises(unfurl.FetchFailed) as failed:
        fetcher.get("https://shop.test/big", unfurl.PAGE_TYPES)
    assert failed.value.reason == "too_large"


def test_slow_responses_stop_at_eight_seconds():
    now = [0.0]

    class Slow(httpx.SyncByteStream):
        def __iter__(self):
            for _ in range(5):
                now[0] += 3
                yield b"<p>"

    fetcher = unfurl.SafeFetcher(httpx.MockTransport(lambda request: httpx.Response(200, headers={"content-type": "text/html"}, stream=Slow())),
                                 resolver({"shop.test": [PUBLIC]}), clock=lambda: now[0], host_throttle=no_throttle())
    with pytest.raises(unfurl.FetchFailed) as failed:
        fetcher.get("https://shop.test/slow", unfurl.PAGE_TYPES)
    assert failed.value.reason == "timeout"


def test_only_expected_content_types_and_success_statuses_are_read():
    for status, kind, reason in [(200, "application/octet-stream", "type"), (403, "text/html", "status"), (503, "text/html", "status")]:
        fetcher = unfurl.SafeFetcher(httpx.MockTransport(lambda request, s=status, k=kind: httpx.Response(s, headers={"content-type": k}, content=b"x")),
                                     resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())
        with pytest.raises(unfurl.FetchFailed) as failed:
            fetcher.get("https://shop.test/x", unfurl.PAGE_TYPES)
        assert failed.value.reason == reason


def test_each_host_gets_at_most_one_request_a_second():
    now = [100.0]
    slept = []
    gate = unfurl.HostThrottle(clock=lambda: now[0], sleep=slept.append)
    gate.wait("a.test")
    gate.wait("b.test")
    gate.wait("a.test")
    assert slept == [1.0]


# MARK: Thumbnails and the lookup

def test_thumbnails_are_small_jpegs_or_nothing():
    url = unfurl.thumbnail(png())
    assert url.startswith("data:image/jpeg;base64,")
    data = base64.b64decode(url.split(",", 1)[1])
    assert len(data) <= unfurl.THUMB_BYTES
    with Image.open(io.BytesIO(data)) as image:
        assert max(image.size) <= unfurl.THUMB_EDGE
    assert unfurl.thumbnail(b"<svg onload=alert(1)>") == ""


def test_thumbnails_never_open_other_image_formats():
    out = io.BytesIO()
    Image.new("RGB", (40, 40), (200, 30, 30)).save(out, format="TIFF")
    assert unfurl.thumbnail(out.getvalue()) == ""


def shop_transport(page_status=200, page=None):
    html = page if page is not None else '<meta property="og:price:currency" content="CAD"><meta property="og:site_name" content="Mug Shop">'
    image = png(600, 600)

    def handle(request):
        host, path = request.headers["host"], request.url.raw_path.decode()
        if (host, path) == ("shop.test", "/products/blue-mug.js"):
            return httpx.Response(200, headers={"content-type": "application/json"}, json=FIXTURES["shopify"][0]["json"])
        if (host, path) == ("shop.test", "/products/blue-mug"):
            return httpx.Response(page_status, headers={"content-type": "text/html"}, content=html.encode())
        if (host, path) == ("cdn.shopify.com", "/s/files/mug.jpg"):
            return httpx.Response(200, headers={"content-type": "image/png"}, content=image)
        return httpx.Response(404, headers={"content-type": "text/html"})

    return unfurl.SafeFetcher(httpx.MockTransport(handle), resolver({"shop.test": [PUBLIC], "cdn.shopify.com": ["151.101.1.1"]}), host_throttle=no_throttle())


def test_a_shopify_link_fills_every_field_with_a_stored_thumbnail():
    outcome = unfurl.unfurl("https://shop.test/products/blue-mug", shop_transport())
    assert outcome.state == "ready"
    assert (outcome.product.title, outcome.product.price, outcome.product.currency, outcome.product.availability, outcome.product.store) == ("Blue Mug", "24.00", "CAD", "in_stock", "Mug Shop")
    assert outcome.product.image.startswith("data:image/jpeg;base64,")


def test_blocked_and_captcha_pages_become_manual_entry():
    page = FIXTURES["pages"][5]
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(lambda request: httpx.Response(200, headers={"content-type": "text/html"}, content=page["html"].encode())),
                                 resolver({"blocked.test": [PUBLIC]}), host_throttle=no_throttle())
    outcome = unfurl.unfurl(page["url"], fetcher)
    assert (outcome.state, outcome.reason, outcome.product.store) == ("manual", "blocked", "blocked.test")
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(lambda request: httpx.Response(403, headers={"content-type": "text/html"})),
                                 resolver({"blocked.test": [PUBLIC]}), host_throttle=no_throttle())
    assert unfurl.unfurl("https://blocked.test/item", fetcher).state == "manual"


def test_a_robot_check_with_a_price_is_never_stored_as_the_title():
    page = next(page for page in FIXTURES["pages"] if page["url"] == "https://blocked.test/priced")
    fetcher = unfurl.SafeFetcher(httpx.MockTransport(lambda request: httpx.Response(200, headers={"content-type": "text/html"}, content=page["html"].encode())),
                                 resolver({"blocked.test": [PUBLIC]}), host_throttle=no_throttle())
    outcome = unfurl.unfurl(page["url"], fetcher)
    assert (outcome.state, outcome.reason, outcome.product.title) == ("manual", "blocked", "")
    assert not unfurl.is_ready(product(title="Are you a robot?", price="5.00"), blocked=False)


# MARK: The endpoint

class FakeDatabase:
    def __init__(self, records):
        self.records = records
        self.deleted = []

    def lookup(self, name):
        return self.records.get(name)

    def delete(self, names, missing_ok=True):
        confirmed = [name for name in names if self.records.pop(name, None) is not None or missing_ok]
        self.deleted.extend(names)
        return confirmed


def ticket(note=unfurl.TICKET_NOTE, expires_in=60_000):
    return {"recordName": TICKET, "fields": {"note": {"value": note}, "expires": {"value": int(time.time() * 1000) + expires_in}}}


@pytest.fixture
def configured(monkeypatch):
    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption()).decode("ascii")
    monkeypatch.setenv("CLOUDKIT_CONTAINER", "iCloud.com.example.test")
    monkeypatch.setenv("CLOUDKIT_ENVIRONMENT", "development")
    monkeypatch.setenv("CLOUDKIT_KEY_ID", "key-id")
    monkeypatch.setenv("CLOUDKIT_PRIVATE_KEY", pem.replace("\n", "\\n"))


def client_with(monkeypatch, records, fetcher=None):
    database = FakeDatabase(records)
    monkeypatch.setattr(unfurl, "database_factory", lambda settings: database)
    monkeypatch.setattr(unfurl, "fetcher_factory", fetcher or (lambda: pytest.fail("fetched")))
    return TestClient(unfurl.app), database


@pytest.mark.parametrize("record", [None, ticket(note="inspiration-describe"), ticket(expires_in=-1), ticket(expires_in=60 * 60 * 1000)])
def test_only_a_fresh_gifts_ticket_is_accepted(configured, monkeypatch, record):
    client, _ = client_with(monkeypatch, {TICKET: record} if record else {})
    response = client.post("/api/unfurl", json={"ticket": TICKET, "url": "https://shop.test/products/blue-mug"})
    assert response.status_code == 403 and response.json() == {"state": "denied"}


def test_the_naming_endpoint_refuses_a_gifts_ticket(configured, monkeypatch):
    monkeypatch.setenv("AI_GATEWAY_API_KEY", "gateway")
    database = FakeDatabase({TICKET: ticket()})
    monkeypatch.setattr(unfurl.share, "database_factory", lambda settings: database)
    monkeypatch.setattr(unfurl.share, "gateway", lambda token, payload: pytest.fail("named"))
    response = TestClient(unfurl.share.app).post("/api/inspiration/describe", json={"ticket": TICKET, "image": "data:image/png;base64," + "A" * 40})
    assert response.status_code == 403


@pytest.mark.parametrize("url", ["https://127.0.0.1/admin", "http://169.254.169.254/latest/meta-data/", "file:///etc/passwd", "https://[::1]/", "https://user:pw@shop.test/"])
def test_the_endpoint_rejects_unsafe_links_and_spends_the_ticket(configured, monkeypatch, url):
    client, database = client_with(monkeypatch, {TICKET: ticket()})
    response = client.post("/api/unfurl", json={"ticket": TICKET, "url": url})
    assert response.status_code == 422 and response.json() == {"state": "rejected"}
    assert database.deleted == [TICKET]


def test_amazon_goes_to_manual_entry_without_a_fetch(configured, monkeypatch):
    client, _ = client_with(monkeypatch, {TICKET: ticket()})
    response = client.post("/api/unfurl", json={"ticket": TICKET, "url": "https://www.amazon.com/dp/B000123/ref=sr_1_1?tag=x-20&th=1"})
    assert response.status_code == 200
    assert response.json() == {"state": "manual", "url": "https://www.amazon.com/dp/B000123?th=1", "store": "amazon.com", "reason": "store"}


@pytest.mark.parametrize("url", ["https://www.amazon.com/dp/B0C3L93F2Q?th=1", "https://a.co/d/abc123", "https://amzn.to/3xyz"])
def test_a_pasted_amazon_link_stays_manual_entry_on_the_web(configured, monkeypatch, url):
    client, database = client_with(monkeypatch, {TICKET: ticket()})
    response = client.post("/api/unfurl", json={"ticket": TICKET, "url": url})
    body = response.json()
    assert response.status_code == 200 and database.deleted == [TICKET]
    assert (body["state"], body["reason"], body["url"], "product" in body) == ("manual", "store", url, False)


def test_amazon_product_pages_are_never_fetched_by_the_proxy(configured, monkeypatch):
    amazon = [page for page in FIXTURES["amazon_pages"] if unfurl.is_manual_only_host(unfurl.host_of(page["url"]))]
    assert len(amazon) >= 5
    for page in amazon:
        client, _ = client_with(monkeypatch, {TICKET: ticket()})
        body = client.post("/api/unfurl", json={"ticket": TICKET, "url": page["url"]}).json()
        assert (body["state"], body["reason"], "product" in body) == ("manual", "store", False), page["name"]


def test_a_ready_answer_holds_only_normalized_fields(configured, monkeypatch):
    client, database = client_with(monkeypatch, {TICKET: ticket()}, fetcher=shop_transport)
    response = client.post("/api/unfurl", json={"ticket": TICKET, "url": "https://shop.test/products/blue-mug?utm_source=x"})
    body = response.json()
    assert response.status_code == 200 and response.headers["cache-control"] == "no-store"
    assert set(body) == {"state", "url", "product"} and body["state"] == "ready"
    assert body["url"] == "https://shop.test/products/blue-mug"
    assert set(body["product"]) == {"title", "image", "price", "currency", "availability", "store"}
    assert body["product"]["image"].startswith("data:image/jpeg;base64,")
    assert database.deleted == [TICKET]


def test_a_page_that_redirects_inside_is_rejected(configured, monkeypatch):
    routes = {("shop.test", "/go"): (302, {"location": "https://127.0.0.1/"}, b"")}
    fetcher = lambda: unfurl.SafeFetcher(httpx.MockTransport(handler_for(routes, [])), resolver({"shop.test": [PUBLIC]}), host_throttle=no_throttle())  # noqa: E731
    client, _ = client_with(monkeypatch, {TICKET: ticket()}, fetcher=fetcher)
    response = client.post("/api/unfurl", json={"ticket": TICKET, "url": "https://shop.test/go"})
    assert response.status_code == 422


def test_logs_never_carry_the_path_or_query(configured, monkeypatch, caplog):
    client, _ = client_with(monkeypatch, {TICKET: ticket()}, fetcher=shop_transport)
    unfurl.log.propagate = True
    try:
        with caplog.at_level("INFO", logger=unfurl.log.name):
            client.post("/api/unfurl", json={"ticket": TICKET, "url": "https://shop.test/products/blue-mug?secret=present"})
    finally:
        unfurl.log.propagate = False
    text = caplog.text
    assert "shop.test" in text and "blue-mug" not in text and "secret" not in text and TICKET not in text

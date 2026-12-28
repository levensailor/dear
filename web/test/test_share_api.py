import base64
import hashlib
import importlib.util
import json
import sys
import time
from pathlib import Path

import httpx
import pytest
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

SOURCE = Path(__file__).resolve().parents[1] / "api" / "share.py"
spec = importlib.util.spec_from_file_location("share_api", SOURCE)
share = importlib.util.module_from_spec(spec)
sys.modules["share_api"] = share
spec.loader.exec_module(share)

TOKEN = "0D3F5C2A-6B1E-4C7D-9A8B-1234567890AB"
CONTAINER = "iCloud.com.example.test"


def private_pem() -> tuple[str, ec.EllipticCurvePublicKey]:
    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption())
    return pem.decode("ascii"), key.public_key()


@pytest.fixture
def configured(monkeypatch):
    pem, public = private_pem()
    monkeypatch.setenv("CLOUDKIT_CONTAINER", CONTAINER)
    monkeypatch.setenv("CLOUDKIT_ENVIRONMENT", "development")
    monkeypatch.setenv("CLOUDKIT_KEY_ID", "key-id")
    monkeypatch.setenv("CLOUDKIT_PRIVATE_KEY", pem.replace("\n", "\\n"))
    monkeypatch.setenv("CRON_SECRET", "cron-secret-value")
    return public


class FakeDatabase:
    def __init__(self, records: dict, refuse_delete: bool = False):
        self.records = records
        self.refuse_delete = refuse_delete
        self.deleted: list[str] = []

    def lookup(self, name):
        return self.records.get(name)

    def delete(self, names, missing_ok=True):
        if self.refuse_delete:
            return []
        confirmed = []
        for name in names:
            if self.records.pop(name, None) is not None or missing_ok:
                confirmed.append(name)
        self.deleted.extend(names)
        return confirmed

    def expired(self, now_ms, marker):
        names = [name for name, record in self.records.items() if record["fields"]["expires"]["value"] < now_ms]
        return names, None


def record(expires_ms: int, used: int = 0) -> dict:
    return {
        "recordName": TOKEN,
        "recordType": "DearShare",
        "fields": {
            "title": {"value": "Groceries"},
            "body": {"value": "# Groceries\n\n- Eggs"},
            "expires": {"value": expires_ms, "type": "TIMESTAMP"},
            "used": {"value": used, "type": "INT64"},
        },
    }


def use(monkeypatch, fake: FakeDatabase) -> TestClient:
    monkeypatch.setattr(share, "database_factory", lambda settings: fake)
    return TestClient(share.app)


def later() -> int:
    return int(time.time() * 1000) + 60_000


def test_signing_message_matches_the_cloudkit_format():
    body = b'{"records":[]}'
    digest = base64.b64encode(hashlib.sha256(body).digest()).decode()
    subpath = f"/database/1/{CONTAINER}/development/public/records/lookup"
    assert share.signing_message("2026-12-18T17:00:00Z", body, subpath) == f"2026-12-18T17:00:00Z:{digest}:{subpath}".encode()


def test_signature_verifies_with_the_public_key():
    pem, public = private_pem()
    key = serialization.load_pem_private_key(pem.encode(), password=None)
    body = b"{}"
    subpath = f"/database/1/{CONTAINER}/production/public/records/query"
    signature = base64.b64decode(share.sign(key, "2026-12-18T17:00:00Z", body, subpath))
    public.verify(signature, share.signing_message("2026-12-18T17:00:00Z", body, subpath), ec.ECDSA(hashes.SHA256()))


def test_iso_date_has_no_milliseconds():
    assert share.iso_date(1_766_077_200.987) == "2025-12-18T17:00:00Z"


def test_public_database_signs_each_request(configured):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen["path"] = request.url.path
        seen["headers"] = request.headers
        seen["body"] = request.content
        return httpx.Response(200, json={"records": [{"recordName": TOKEN, "serverErrorCode": "NOT_FOUND"}]})

    settings = share.Settings.from_env()
    client = httpx.Client(base_url=share.CLOUDKIT_HOST, transport=httpx.MockTransport(handler))
    database = share.PublicDatabase(settings, client)
    assert database.lookup(TOKEN) is None
    subpath = f"/database/1/{CONTAINER}/development/public/records/lookup"
    assert seen["path"] == subpath
    assert json.loads(seen["body"]) == {"records": [{"recordName": TOKEN}]}
    assert seen["headers"]["X-Apple-CloudKit-Request-KeyID"] == "key-id"
    date = seen["headers"]["X-Apple-CloudKit-Request-ISO8601Date"]
    signature = base64.b64decode(seen["headers"]["X-Apple-CloudKit-Request-SignatureV1"])
    configured.verify(signature, share.signing_message(date, seen["body"], subpath), ec.ECDSA(hashes.SHA256()))


def test_delete_uses_force_delete_and_reports_refusals(configured):
    def handler(request: httpx.Request) -> httpx.Response:
        payload = json.loads(request.content)
        assert payload["operations"] == [{"operationType": "forceDelete", "record": {"recordName": TOKEN}}]
        return httpx.Response(200, json={"records": [{"recordName": TOKEN, "serverErrorCode": "ACCESS_DENIED"}]})

    client = httpx.Client(base_url=share.CLOUDKIT_HOST, transport=httpx.MockTransport(handler))
    database = share.PublicDatabase(share.Settings.from_env(), client)
    assert database.delete([TOKEN]) == []


def test_delete_counts_an_already_missing_record_only_when_allowed(configured):
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"records": [{"recordName": TOKEN, "serverErrorCode": "NOT_FOUND"}]})

    client = httpx.Client(base_url=share.CLOUDKIT_HOST, transport=httpx.MockTransport(handler))
    database = share.PublicDatabase(share.Settings.from_env(), client)
    assert database.delete([TOKEN]) == [TOKEN]
    assert database.delete([TOKEN], missing_ok=False) == []


class RacedDatabase(FakeDatabase):
    """Another request deletes the record between this request's lookup and its delete."""

    def lookup(self, name):
        found = self.records.get(name)
        self.records.pop(name, None)
        return found


def test_open_does_not_serve_a_link_another_request_already_spent(monkeypatch, configured):
    response = use(monkeypatch, RacedDatabase({TOKEN: record(later())})).post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 503
    assert "body" not in response.json()


def test_describe_does_not_spend_a_ticket_twice(monkeypatch, configured):
    calls = []
    client = describing(monkeypatch, RacedDatabase({TOKEN: ticket(later())}), calls=calls)
    assert client.post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE}).status_code == 503
    assert calls == []


def test_open_serves_once_and_deletes(monkeypatch, configured):
    fake = FakeDatabase({TOKEN: record(later())})
    client = use(monkeypatch, fake)
    first = client.post("/api/share/open", json={"token": TOKEN})
    assert first.status_code == 200
    assert first.json() == {"state": "ready", "title": "Groceries", "body": "# Groceries\n\n- Eggs"}
    assert first.headers["cache-control"] == "no-store"
    assert fake.deleted == [TOKEN]
    second = client.post("/api/share/open", json={"token": TOKEN})
    assert second.status_code == 404
    assert second.json() == {"state": "missing"}


def test_open_refuses_to_serve_when_delete_fails(monkeypatch, configured):
    client = use(monkeypatch, FakeDatabase({TOKEN: record(later())}, refuse_delete=True))
    response = client.post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 503
    assert "body" not in response.json()


def test_open_expired_link_deletes_it(monkeypatch, configured):
    fake = FakeDatabase({TOKEN: record(int(time.time() * 1000) - 1)})
    response = use(monkeypatch, fake).post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 410
    assert response.json() == {"state": "expired"}
    assert fake.deleted == [TOKEN]


def test_open_used_link(monkeypatch, configured):
    response = use(monkeypatch, FakeDatabase({TOKEN: record(later(), used=1)})).post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 410
    assert response.json() == {"state": "used"}


def test_open_rejects_a_malformed_token(monkeypatch, configured):
    client = use(monkeypatch, FakeDatabase({}))
    assert client.post("/api/share/open", json={"token": "x" * 36}).status_code == 404
    assert client.post("/api/share/open", json={"token": "short"}).status_code == 422


def test_open_without_configuration_is_unavailable(monkeypatch):
    for name in ("CLOUDKIT_CONTAINER", "CLOUDKIT_ENVIRONMENT", "CLOUDKIT_KEY_ID", "CLOUDKIT_PRIVATE_KEY"):
        monkeypatch.delenv(name, raising=False)
    response = TestClient(share.app).post("/api/share/open", json={"token": TOKEN})
    assert response.status_code == 503


def test_sweep_needs_the_cron_secret(monkeypatch, configured):
    client = use(monkeypatch, FakeDatabase({}))
    assert client.get("/api/share/sweep").status_code == 401
    assert client.get("/api/share/sweep", headers={"Authorization": "Bearer wrong"}).status_code == 401


def test_sweep_deletes_only_expired_links(monkeypatch, configured):
    other = "11111111-2222-4333-8444-555555555555"
    fake = FakeDatabase({TOKEN: record(int(time.time() * 1000) - 1), other: record(later())})
    response = use(monkeypatch, fake).get("/api/share/sweep", headers={"Authorization": "Bearer cron-secret-value"})
    assert response.status_code == 200
    assert response.json() == {"state": "done", "found": 1, "deleted": 1}
    assert other in fake.records


IMAGE = "data:image/jpeg;base64," + base64.b64encode(b"\xff\xd8\xff\xe0" + b"\x00" * 64).decode()


def ticket(expires_ms: int, note: str = "inspiration-describe") -> dict:
    return {
        "recordName": TOKEN,
        "recordType": "DearShare",
        "fields": {"expires": {"value": expires_ms, "type": "TIMESTAMP"}, "note": {"value": note}},
    }


def describing(monkeypatch, fake: FakeDatabase, reply="Golden Gate", calls=None) -> TestClient:
    monkeypatch.setenv("AI_GATEWAY_API_KEY", "gateway-key")

    def gateway(token, payload):
        if calls is not None:
            calls.append((token, payload))
        if isinstance(reply, Exception):
            raise reply
        return reply

    monkeypatch.setattr(share, "gateway", gateway)
    return use(monkeypatch, fake)


def test_describe_spends_the_ticket_and_names_the_image(monkeypatch, configured):
    calls = []
    fake = FakeDatabase({TOKEN: ticket(later())})
    client = describing(monkeypatch, fake, reply='"Golden Gate Bridge at dusk."', calls=calls)
    response = client.post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE, "hints": {"name": "bridge.jpg", "guess": "Bridge"}})
    assert response.status_code == 200
    assert response.json() == {"state": "named", "title": "Golden Gate"}
    assert fake.deleted == [TOKEN]
    token, payload = calls[0]
    assert token == "gateway-key"
    assert payload["model"] == share.DEFAULT_MODEL
    assert payload["reasoning_effort"] == "none"
    assert payload["providerOptions"] == {"gateway": {"zeroDataRetention": True, "disallowPromptTraining": True}}
    content = payload["messages"][1]["content"]
    assert content[0] == {"type": "text", "text": "Hints that came with the picture (they may be unhelpful):\nname: bridge.jpg"}
    assert content[1] == {"type": "image_url", "image_url": {"url": IMAGE}}
    again = client.post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE})
    assert again.status_code == 403


def test_describe_refuses_tickets_that_are_not_for_naming(monkeypatch, configured):
    calls = []
    share_link = FakeDatabase({TOKEN: record(later())})
    assert describing(monkeypatch, share_link, calls=calls).post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE}).status_code == 403
    assert share_link.deleted == []
    long_lived = FakeDatabase({TOKEN: ticket(int(time.time() * 1000) + 7 * 24 * 60 * 60 * 1000)})
    assert describing(monkeypatch, long_lived, calls=calls).post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE}).status_code == 403
    expired = FakeDatabase({TOKEN: ticket(int(time.time() * 1000) - 1)})
    assert describing(monkeypatch, expired, calls=calls).post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE}).status_code == 403
    assert calls == []


def test_describe_rejects_anything_but_an_image_data_url(monkeypatch, configured):
    client = describing(monkeypatch, FakeDatabase({TOKEN: ticket(later())}))
    assert client.post("/api/inspiration/describe", json={"ticket": TOKEN, "image": "https://example.com/cat.jpg" + "x" * 32}).status_code == 422
    assert client.post("/api/inspiration/describe", json={"ticket": TOKEN, "image": "data:text/html;base64,PGgxPmhpPC9oMT4="}).status_code == 422


def test_describe_uses_the_vercel_oidc_header_without_a_key(monkeypatch, configured):
    calls = []
    client = describing(monkeypatch, FakeDatabase({TOKEN: ticket(later())}), calls=calls)
    monkeypatch.delenv("AI_GATEWAY_API_KEY")
    monkeypatch.delenv("VERCEL_OIDC_TOKEN", raising=False)
    response = client.post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE}, headers={"x-vercel-oidc-token": "oidc-token"})
    assert response.status_code == 200
    assert calls[0][0] == "oidc-token"


def test_describe_reports_a_gateway_failure(monkeypatch, configured):
    client = describing(monkeypatch, FakeDatabase({TOKEN: ticket(later())}), reply=share.GatewayError(429))
    response = client.post("/api/inspiration/describe", json={"ticket": TOKEN, "image": IMAGE})
    assert response.status_code == 503


def test_ask_gateway_sends_an_openai_chat_completion(monkeypatch):
    seen = {}

    class Client:
        def __init__(self, timeout):
            seen["timeout"] = timeout

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def post(self, url, json, headers):
            seen.update(url=url, json=json, headers=headers)
            return httpx.Response(200, json={"choices": [{"message": {"role": "assistant", "content": "Cartoon Deer"}, "finish_reason": "stop"}]})

    monkeypatch.setattr(share.httpx, "Client", Client)
    assert share.ask_gateway("token", {"model": "m"}) == "Cartoon Deer"
    assert seen["url"] == "https://ai-gateway.vercel.sh/v1/chat/completions"
    assert seen["headers"]["Authorization"] == "Bearer token"


@pytest.mark.parametrize("body", [[], {"choices": "x"}, {"choices": [None]}, {"choices": [{"message": "x"}]}])
def test_ask_gateway_reads_an_unexpected_reply_as_no_title(monkeypatch, body):
    class Client:
        def __init__(self, timeout):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def post(self, url, json, headers):
            return httpx.Response(200, json=body)

    monkeypatch.setattr(share.httpx, "Client", Client)
    assert share.ask_gateway("token", {"model": "m"}) == ""


@pytest.mark.parametrize(
    ("raw", "title"),
    [
        ("Cartoon Deer", "Cartoon Deer"),
        ("golden_gate bridge at dusk", "Golden gate"),
        ("Supercalifragilistic", "Supercalifragil"),
        ("ok", ""),
        ("  'Café Noir.' ", "Café Noir"),
    ],
)
def test_bubble_title_keeps_three_to_fifteen_characters(raw, title):
    assert share.bubble_title(raw) == title


def test_log_file_rotates_at_one_megabyte(tmp_path):
    share.log.handlers.clear()
    share.configure_logging(tmp_path)
    handlers = [handler for handler in share.log.handlers if hasattr(handler, "maxBytes")]
    assert handlers and handlers[0].maxBytes == 1_000_000 and handlers[0].backupCount == 3
    share.log.info("checked")
    assert "test_log_file_rotates_at_one_megabyte:" in (tmp_path / share.LOG_FILE).read_text()


@pytest.mark.parametrize("status,body", [
    (200, None),
    (200, []),
    (200, {}),
    (200, {"records": {}}),
    (200, {"records": [None]}),
    (200, {"records": [{"recordName": TOKEN, "fields": []}]}),
    (200, {"records": [{"recordName": TOKEN, "fields": {"expires": "tomorrow"}}]}),
    (200, {"records": [{"recordName": []}]}),
    (200, {"records": [], "continuationMarker": 1}),
    (200, {"serverErrorCode": "THROTTLED"}),
    (429, []),
])
def test_malformed_cloudkit_response_is_unavailable(monkeypatch, configured, status, body):
    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request.url.path)
        if body is None:
            return httpx.Response(status, text="bad gateway")
        return httpx.Response(status, json=body)

    with httpx.Client(base_url=share.CLOUDKIT_HOST, transport=httpx.MockTransport(handler)) as upstream:
        monkeypatch.setattr(share, "database_factory", lambda settings: share.PublicDatabase(settings, upstream))
        client = TestClient(share.app)
        opened = client.post("/api/share/open", json={"token": TOKEN})
        assert opened.status_code == 503
        assert opened.json() == {"state": "unavailable"}
        swept = client.get("/api/share/sweep", headers={"Authorization": "Bearer cron-secret-value"})
        assert swept.status_code == 502
        assert swept.json() == {"state": "error", "found": 0, "deleted": 0}
    assert all(not path.endswith("records/modify") for path in calls)


def test_cloudkit_http_error_preserves_its_code(configured):
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(429, json={"serverErrorCode": "THROTTLED"})

    with httpx.Client(base_url=share.CLOUDKIT_HOST, transport=httpx.MockTransport(handler)) as upstream:
        database = share.PublicDatabase(share.Settings.from_env(), upstream)
        with pytest.raises(share.CloudKitError) as error:
            database.lookup(TOKEN)
    assert error.value.code == "THROTTLED"
    assert error.value.status == 429


def test_sweep_reports_incomplete_deletion_and_can_retry(monkeypatch, configured):
    fake = FakeDatabase({TOKEN: record(int(time.time() * 1000) - 1)}, refuse_delete=True)
    client = use(monkeypatch, fake)
    headers = {"Authorization": "Bearer cron-secret-value"}
    failed = client.get("/api/share/sweep", headers=headers)
    assert failed.status_code == 502
    assert failed.json() == {"state": "error", "found": 1, "deleted": 0}
    assert TOKEN in fake.records
    fake.refuse_delete = False
    retried = client.get("/api/share/sweep", headers=headers)
    assert retried.status_code == 200
    assert retried.json() == {"state": "done", "found": 1, "deleted": 1}

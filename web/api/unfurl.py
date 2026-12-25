"""Product details for a pasted gift link on the web.

Browsers can't read retail pages across origins, so this stateless function fetches the
page for a signed-in user and returns only normalized fields: title, a small JPEG
thumbnail, price, currency, availability, and store. It never returns HTML or headers.

Sign-in is proven the same way as image naming in `share.py`: the browser creates a
short-lived `DearShare` ticket of its own kind, and this function deletes it before
fetching. Every hop is checked before connecting: https only (http is upgraded), ports
443 and 80, no credentials in the URL, and every resolved address public. The request
goes to the address that was checked, so a DNS rebind can't swap in a private one.
Bodies stop at 2 MB and each fetch at 8 seconds. HTML and JSON-LD are read as data only.
Logs carry the host, status, and duration, never the path, query, or ticket.
"""
from __future__ import annotations

import base64
import html as html_lib
import io
import ipaddress
import json
import re
import socket
import sys
import threading
import time
import warnings
from dataclasses import asdict, dataclass
from html.parser import HTMLParser
from pathlib import Path
from typing import Any, Callable, Iterable
from urllib.parse import urljoin

import httpx
from fastapi import FastAPI
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

sys.path.insert(0, str(Path(__file__).resolve().parent))
import share  # noqa: E402

log = share.log

TICKET_NOTE = "gifts-unfurl"
URL_LIMIT = 2000
BODY_LIMIT = 2 * 1024 * 1024
FETCH_SECONDS = 8.0
MAX_REDIRECTS = 3
HOST_INTERVAL = 1.0
LD_BLOCK_LIMIT = 512 * 1024
LD_BLOCKS = 20
LD_DEPTH = 32
TITLE_LIMIT = 200
STORE_LIMIT = 100
THUMB_EDGE = 240
THUMB_BYTES = 40 * 1024
IMAGE_PIXELS = 40_000_000
USER_AGENT = "Mozilla/5.0 (compatible; DearGifts/1.0; +https://dearnotes.app)"
PAGE_TYPES = ("text/html", "application/xhtml+xml", "application/json", "application/ld+json")
JSON_TYPES = ("application/json", "text/javascript", "application/javascript")
IMAGE_TYPES = ("image/jpeg", "image/png", "image/webp", "image/gif")

TRACKING_KEYS = {"gclid", "dclid", "fbclid", "msclkid", "mc_eid", "mc_cid", "igshid", "_ga", "_gl", "ref", "ref_", "tag", "si", "yclid", "twclid", "gbraid", "wbraid"}
AMAZON_HOST = re.compile(r"(^|\.)amazon\.(com|[a-z]{2}|co\.[a-z]{2}|com\.[a-z]{2})$")
AMAZON_SHORT = re.compile(r"(^|\.)(amzn\.to|amzn\.com|amzn\.eu|a\.co)$")
TARGET_HOST = re.compile(r"(^|\.)target\.com$")
SHOPIFY_PATH = re.compile(r"^(/[a-z]{2}(?:-[a-z]{2,4})?)?(?:/collections/[^/]+)?/products/([a-z0-9][a-z0-9._%-]*?)(?:\.js|\.json)?/?$", re.IGNORECASE)
BLOCKED_MARKERS = ("captcha", "robot check", "are you a robot", "not a robot", "access denied", "unusual traffic")
PRODUCT_TYPES = {"product", "productgroup"}
IN_STOCK = {"instock", "instoreonly", "onlineonly", "limitedavailability", "available"}
OUT_OF_STOCK = {"outofstock", "soldout", "discontinued", "oos", "unavailable"}
PREORDER = {"preorder", "presale", "backorder"}
CONTROLS = re.compile(r"[\x00-\x1f\x7f\u2028\u2029]")


# MARK: URLs

def strip_tracking(url: str) -> str:
    """Drops the fragment, tracking and affiliate query keys, and Amazon's `/ref=` path segment. Matches `stripTracking` on the web and natively."""
    base = url.split("#", 1)[0]
    path, _, query = base.partition("?")
    path = re.sub(r"/ref=[^/?#]*", "", path)
    kept = [pair for pair in query.split("&") if pair and not _tracking_key(pair.split("=", 1)[0])]
    return f"{path}?{'&'.join(kept)}" if kept else path


def _tracking_key(key: str) -> bool:
    lowered = key.lower()
    return lowered.startswith("utm_") or lowered in TRACKING_KEYS


def host_of(url: str) -> str:
    match = re.match(r"^https?://([^/?#]+)", url, re.IGNORECASE)
    if not match:
        return ""
    authority = match.group(1).rsplit("@", 1)[-1]
    if authority.startswith("["):
        return authority.split("]", 1)[0][1:].lower()
    return authority.split(":", 1)[0].lower()


def store_name(url: str) -> str:
    host = host_of(url)
    return host[4:] if host.startswith("www.") else host


def is_manual_only_host(host: str) -> bool:
    """Amazon and Target get manual entry: their terms forbid automated fetching, and they answer datacenters with a CAPTCHA."""
    name = host.lower().rstrip(".")
    return bool(AMAZON_HOST.search(name) or AMAZON_SHORT.search(name) or TARGET_HOST.search(name))


def shopify_js_url(url: str) -> str:
    match = re.match(r"^(https?://[^/?#]+)([^?#]*)", url, re.IGNORECASE)
    if not match:
        return ""
    path = SHOPIFY_PATH.match(match.group(2))
    if not path:
        return ""
    return f"{match.group(1)}{path.group(1) or ''}/products/{path.group(2)}.js"


# MARK: Safety

class Unsafe(Exception):
    """The target is not a public http(s) address."""


class FetchFailed(Exception):
    def __init__(self, reason: str, status: int = 0):
        super().__init__(reason)
        self.reason = reason
        self.status = status


@dataclass
class Target:
    url: str
    host: str
    port: int
    path: str


def check_target(url: str) -> Target:
    """https on 443 (http is upgraded), no credentials, a host name that is not a bare number."""
    match = re.match(r"^(https?)://([^/?#]*)([^#]*)", url.strip(), re.IGNORECASE)
    if not match or len(url) > URL_LIMIT:
        raise Unsafe("scheme")
    authority, rest = match.group(2), match.group(3) or "/"
    if "@" in authority:
        raise Unsafe("credentials")
    if authority.startswith("["):
        host, _, after = authority[1:].partition("]")
        port_text = after[1:] if after.startswith(":") else ""
    else:
        host, _, port_text = authority.partition(":")
    host = host.lower().rstrip(".")
    if not host:
        raise Unsafe("host")
    if port_text and port_text not in ("80", "443"):
        raise Unsafe("port")
    if not rest.startswith("/"):
        rest = "/" + rest
    literal = parse_ip(host)
    if literal is None and "." not in host:
        raise Unsafe("host")
    if literal is not None and not is_public(literal):
        raise Unsafe("address")
    return Target(url=f"https://{authority if not port_text else authority.rsplit(':', 1)[0]}{rest}", host=host, port=443, path=rest)


def parse_ip(host: str) -> ipaddress.IPv4Address | ipaddress.IPv6Address | None:
    """An address literal, including the decimal, octal, and hex IPv4 forms `inet_aton` accepts."""
    try:
        return ipaddress.ip_address(host)
    except ValueError:
        pass
    if re.fullmatch(r"[0-9a-fx.]+", host) and re.search(r"\d", host) and not re.search(r"[a-z]{2,}", host.replace("x", "")):
        try:
            return ipaddress.IPv4Address(socket.inet_aton(host))
        except OSError:
            raise Unsafe("address")
    return None


def is_public(address: ipaddress.IPv4Address | ipaddress.IPv6Address) -> bool:
    if isinstance(address, ipaddress.IPv6Address):
        mapped = address.ipv4_mapped or address.sixtofour
        if mapped is not None:
            address = mapped
    return address.is_global and not address.is_multicast


def system_resolve(host: str) -> list[str]:
    return sorted({info[4][0] for info in socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)})


def public_address(host: str, resolve: Callable[[str], list[str]]) -> str:
    """The first address the host resolves to, only when every one of them is public."""
    literal = parse_ip(host)
    if literal is not None:
        if not is_public(literal):
            raise Unsafe("address")
        return str(literal)
    try:
        found = resolve(host)
    except (OSError, UnicodeError):
        raise FetchFailed("dns")
    if not found:
        raise FetchFailed("dns")
    addresses = []
    for raw in found:
        try:
            address = ipaddress.ip_address(raw.split("%", 1)[0])
        except ValueError:
            raise Unsafe("address")
        if not is_public(address):
            raise Unsafe("address")
        addresses.append(address)
    return str(addresses[0])


class HostThrottle:
    """At most one request per second to each host from this instance."""

    def __init__(self, interval: float = HOST_INTERVAL, clock: Callable[[], float] = time.monotonic, sleep: Callable[[float], None] = time.sleep):
        self.interval = interval
        self.clock = clock
        self.sleep = sleep
        self.last: dict[str, float] = {}
        self.lock = threading.Lock()

    def wait(self, host: str) -> None:
        with self.lock:
            now = self.clock()
            ready = self.last.get(host, now - self.interval) + self.interval
            self.last[host] = max(now, ready)
        if ready > now:
            self.sleep(ready - now)


throttle = HostThrottle()


@dataclass
class Fetched:
    url: str
    status: int
    content_type: str
    body: bytes


class SafeFetcher:
    """GET with every hop checked, redirects followed by hand, and the body and time capped."""

    def __init__(self, transport: httpx.BaseTransport | None = None, resolve: Callable[[str], list[str]] = system_resolve,
                 clock: Callable[[], float] = time.monotonic, host_throttle: HostThrottle | None = None):
        self.transport = transport
        self.resolve = resolve
        self.clock = clock
        self.throttle = host_throttle or throttle

    def get(self, url: str, accept: Iterable[str]) -> Fetched:
        allowed = tuple(accept)
        deadline = self.clock() + FETCH_SECONDS
        current = url
        with httpx.Client(transport=self.transport, follow_redirects=False, trust_env=False) as client:
            for _ in range(MAX_REDIRECTS + 1):
                target = check_target(current)
                address = public_address(target.host, self.resolve)
                self.throttle.wait(target.host)
                remaining = deadline - self.clock()
                if remaining <= 0:
                    raise FetchFailed("timeout")
                literal = f"[{address}]" if ":" in address else address
                client.cookies.clear()
                request = client.build_request(
                    "GET", f"https://{literal}{target.path}",
                    headers={"Host": target.host, "User-Agent": USER_AGENT, "Accept": ", ".join(allowed) + ", */*;q=0.1", "Accept-Language": "en-US,en;q=0.8"},
                    extensions={"sni_hostname": target.host},
                    timeout=httpx.Timeout(remaining),
                )
                try:
                    response = client.send(request, stream=True)
                except httpx.TimeoutException:
                    raise FetchFailed("timeout")
                except httpx.HTTPError:
                    raise FetchFailed("network")
                except httpx.InvalidURL:
                    raise FetchFailed("redirect")
                try:
                    if response.status_code in (301, 302, 303, 307, 308):
                        location = response.headers.get("location", "")
                        if not location:
                            raise FetchFailed("redirect", response.status_code)
                        current = absolute(urljoin(target.url, location.strip()), target.url)
                        if not current:
                            raise Unsafe("scheme")
                        continue
                    if response.status_code >= 400 or response.status_code < 200:
                        raise FetchFailed("status", response.status_code)
                    content_type = response.headers.get("content-type", "").split(";", 1)[0].strip().lower()
                    if content_type not in allowed:
                        raise FetchFailed("type", response.status_code)
                    declared = response.headers.get("content-length", "")
                    if declared.isdigit() and int(declared) > BODY_LIMIT:
                        raise FetchFailed("too_large", response.status_code)
                    chunks: list[bytes] = []
                    size = 0
                    try:
                        for chunk in response.iter_bytes():
                            size += len(chunk)
                            if size > BODY_LIMIT:
                                raise FetchFailed("too_large", response.status_code)
                            if self.clock() > deadline:
                                raise FetchFailed("timeout", response.status_code)
                            chunks.append(chunk)
                    except httpx.TimeoutException:
                        raise FetchFailed("timeout", response.status_code)
                    except httpx.HTTPError:
                        raise FetchFailed("network", response.status_code)
                    return Fetched(url=target.url, status=response.status_code, content_type=content_type, body=b"".join(chunks))
                finally:
                    response.close()
        raise FetchFailed("redirects")


def absolute(location: str, base: str) -> str:
    """A redirect or image address made absolute against `base`, or '' when it is not http(s)."""
    location = location.strip()
    if location.startswith("//"):
        location = "https:" + location
    elif location.startswith("/"):
        origin = re.match(r"^https?://[^/?#]+", base, re.IGNORECASE)
        location = (origin.group(0) if origin else "") + location
    if not re.match(r"^https?://[^\s/?#]+", location, re.IGNORECASE) or len(location) > URL_LIMIT or re.search(r"\s", location):
        return ""
    return location


# MARK: Reading product data

@dataclass
class Product:
    title: str = ""
    image: str = ""
    price: str = ""
    currency: str = ""
    availability: str = ""
    store: str = ""


def clean_line(text: str, limit: int) -> str:
    collapsed = re.sub(r"\s+", " ", CONTROLS.sub(" ", text)).strip()
    return collapsed[:limit].strip() if len(collapsed) > limit else collapsed


def parse_price(raw: Any) -> str:
    """Two decimals from a string or number, rounding half up past the cent, or ''."""
    if isinstance(raw, bool) or raw is None:
        return ""
    if isinstance(raw, float):
        text = f"{raw:.6f}"
    elif isinstance(raw, int):
        text = str(raw)
    elif isinstance(raw, str):
        text = raw.strip()
    else:
        return ""
    if "-" in text:
        return ""
    text = re.sub(r"[^0-9.,]", "", text)
    if re.fullmatch(r"[0-9]{1,3}(\.[0-9]{3})+,[0-9]{1,2}", text) or re.fullmatch(r"[0-9]+,[0-9]{1,2}", text):
        text = text.replace(".", "").replace(",", ".")
    else:
        text = text.replace(",", "")
    match = re.fullmatch(r"([0-9]{1,7})(?:\.([0-9]+))?", text)
    if not match:
        return ""
    fraction = match.group(2) or ""
    cents = int(match.group(1)) * 100 + int((fraction + "00")[:2])
    if len(fraction) > 2 and fraction[2] >= "5":
        cents += 1
    if cents <= 0:
        return ""
    return f"{cents // 100}.{cents % 100:02d}"


def parse_availability(raw: Any) -> str:
    if not isinstance(raw, str):
        return ""
    word = re.sub(r"[^a-z]", "", raw.strip().rstrip("/").rsplit("/", 1)[-1].lower())
    if word in IN_STOCK:
        return "in_stock"
    if word in OUT_OF_STOCK:
        return "out_of_stock"
    if word in PREORDER:
        return "preorder"
    return ""


def parse_currency(raw: Any) -> str:
    code = raw.strip().upper() if isinstance(raw, str) else ""
    return code if re.fullmatch(r"[A-Z]{3}", code) else ""


def _text(raw: Any) -> str:
    return raw if isinstance(raw, str) else ""


def _first_image(raw: Any) -> str:
    if isinstance(raw, list):
        raw = raw[0] if raw else None
    if isinstance(raw, dict):
        raw = raw.get("url") or raw.get("contentUrl")
    return raw if isinstance(raw, str) else ""


def _depth(value: Any) -> int:
    deepest = 0
    stack = [(value, 1)]
    while stack:
        node, level = stack.pop()
        deepest = max(deepest, level)
        if deepest > LD_DEPTH:
            return deepest
        children = node.values() if isinstance(node, dict) else node if isinstance(node, list) else ()
        stack.extend((child, level + 1) for child in children if isinstance(child, (dict, list)))
    return deepest


def _types(node: dict[str, Any]) -> set[str]:
    raw = node.get("@type")
    names = raw if isinstance(raw, list) else [raw]
    return {name.rsplit("/", 1)[-1].rsplit(":", 1)[-1].lower() for name in names if isinstance(name, str)}


def _candidates(data: Any) -> list[dict[str, Any]]:
    items = data if isinstance(data, list) else [data]
    out: list[dict[str, Any]] = []
    for item in items:
        if not isinstance(item, dict):
            continue
        graph = item.get("@graph")
        if isinstance(graph, list):
            out.extend(node for node in graph if isinstance(node, dict))
        else:
            out.append(item)
    return out


def _offer_list(raw: Any) -> list[dict[str, Any]]:
    items = raw if isinstance(raw, list) else [raw]
    return [item for item in items if isinstance(item, dict)]


def _offer_fields(offers: list[dict[str, Any]]) -> tuple[str, str, str]:
    chosen: tuple[str, str, str] | None = None
    for offer in offers:
        spec = offer.get("priceSpecification")
        spec = spec[0] if isinstance(spec, list) and spec else spec
        spec = spec if isinstance(spec, dict) else {}
        price = parse_price(offer.get("price")) or parse_price(offer.get("lowPrice")) or parse_price(spec.get("price"))
        currency = parse_currency(offer.get("priceCurrency")) or parse_currency(spec.get("priceCurrency"))
        fields = (price, currency, parse_availability(offer.get("availability")))
        if price:
            return fields
        chosen = chosen or fields
    return chosen or ("", "", "")


def product_from_ld(node: dict[str, Any]) -> Product:
    image = _first_image(node.get("image"))
    offers = _offer_list(node.get("offers"))
    price, currency, availability = _offer_fields(offers)
    variants = node.get("hasVariant")
    if not price and isinstance(variants, list):
        variant = next((item for item in variants if isinstance(item, dict)), None)
        if variant:
            price, currency, availability = _offer_fields(_offer_list(variant.get("offers")))
            image = image or _first_image(variant.get("image"))
    return Product(title=html_lib.unescape(_text(node.get("name"))), image=image, price=price, currency=currency, availability=availability)


class _PageParser(HTMLParser):
    """Collects meta tags and JSON-LD script text. Nothing in the page is run or loaded."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.meta: dict[str, str] = {}
        self.blocks: list[str] = []
        self._script: list[str] | None = None
        self._size = 0

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = {key.lower(): value or "" for key, value in attrs}
        if tag == "meta":
            key = (values.get("property") or values.get("name") or "").strip().lower()
            if key and key not in self.meta:
                self.meta[key] = values.get("content", "")
        elif tag == "script":
            kind = values.get("type", "").strip().lower()
            self._script = [] if kind == "application/ld+json" and len(self.blocks) < LD_BLOCKS else None
            self._size = 0

    def handle_data(self, data: str) -> None:
        if self._script is not None:
            self._size += len(data)
            if self._size <= LD_BLOCK_LIMIT:
                self._script.append(data)

    def handle_endtag(self, tag: str) -> None:
        if tag == "script" and self._script is not None:
            if self._size <= LD_BLOCK_LIMIT:
                self.blocks.append("".join(self._script))
            self._script = None


def looks_blocked(page: str) -> bool:
    lowered = page.lower()
    return any(marker in lowered for marker in BLOCKED_MARKERS)


def extract_page(page: str, url: str) -> Product:
    """JSON-LD `Product` first, then OpenGraph for anything it lacks."""
    parser = _PageParser()
    try:
        parser.feed(page[:BODY_LIMIT])
        parser.close()
    except Exception:  # noqa: BLE001 - a malformed page is just a page without data
        pass
    ld = Product()
    for block in parser.blocks:
        try:
            data = json.loads(block)
        except (ValueError, RecursionError):
            continue
        if _depth(data) > LD_DEPTH:
            continue
        node = next((item for item in _candidates(data) if _types(item) & PRODUCT_TYPES), None)
        if node:
            ld = product_from_ld(node)
            break
    meta = parser.meta
    og = Product(
        title=meta.get("og:title", ""),
        image=meta.get("og:image", ""),
        price=parse_price(meta.get("product:price:amount") or meta.get("og:price:amount")),
        currency=parse_currency(meta.get("product:price:currency") or meta.get("og:price:currency")),
        availability=parse_availability(meta.get("product:availability") or meta.get("og:availability")),
        store=meta.get("og:site_name", ""),
    )
    merged = merge(ld, og)
    return Product(
        title=clean_line(merged.title, TITLE_LIMIT),
        image=absolute(merged.image, url) if merged.image else "",
        price=merged.price,
        currency=merged.currency,
        availability=merged.availability,
        store=clean_line(merged.store, STORE_LIMIT) or store_name(url),
    )


def extract_shopify(data: Any) -> Product:
    """A Shopify `/products/<handle>.js` file. Prices are in minor units; the file names no currency."""
    if not isinstance(data, dict):
        return Product()
    image = _text(data.get("featured_image"))
    images = data.get("images")
    if not image and isinstance(images, list) and images:
        image = _text(images[0])
    raw = data.get("price")
    price = ""
    if isinstance(raw, int) and not isinstance(raw, bool) and 0 < raw < 1_000_000_000:
        price = f"{raw // 100}.{raw % 100:02d}"
    available = data.get("available")
    availability = "in_stock" if available is True else "out_of_stock" if available is False else ""
    return Product(title=clean_line(_text(data.get("title")), TITLE_LIMIT), image=absolute(image, "") if image else "", price=price, availability=availability)


def merge(primary: Product, fallback: Product) -> Product:
    return Product(**{key: value or getattr(fallback, key) for key, value in asdict(primary).items()})


def is_ready(product: Product, blocked: bool) -> bool:
    """A robot check's own title ("Robot Check") is never a product, even when the page also carries a price."""
    return bool(product.title) and not looks_blocked(product.title) and not (blocked and not product.price)


# MARK: Thumbnail

def thumbnail(data: bytes) -> str:
    """A JPEG data URL at most 240 px on a side and 40 KB, or '' when the bytes aren't a usable image."""
    from PIL import Image

    Image.MAX_IMAGE_PIXELS = IMAGE_PIXELS
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(data), formats=("JPEG", "PNG", "WEBP", "GIF")) as source:
                if source.format not in ("JPEG", "PNG", "WEBP", "GIF"):
                    return ""
                source.draft("RGB", (THUMB_EDGE * 2, THUMB_EDGE * 2))
                image = source.convert("RGBA") if source.mode in ("P", "LA", "RGBA") else source.convert("RGB")
    except (OSError, ValueError, Image.DecompressionBombError, Image.DecompressionBombWarning):
        return ""
    if image.mode == "RGBA":
        flat = Image.new("RGB", image.size, (255, 255, 255))
        flat.paste(image, mask=image.split()[-1])
        image = flat
    for edge in (THUMB_EDGE, 180, 120):
        copy = image.copy()
        copy.thumbnail((edge, edge))
        for quality in (82, 70, 58, 46):
            out = io.BytesIO()
            copy.save(out, format="JPEG", quality=quality, optimize=True)
            if out.tell() <= THUMB_BYTES:
                return "data:image/jpeg;base64," + base64.b64encode(out.getvalue()).decode("ascii")
    return ""


# MARK: The lookup

@dataclass
class Outcome:
    state: str
    url: str
    product: Product
    reason: str = ""


def unfurl(url: str, fetcher: SafeFetcher) -> Outcome:
    """Shopify's product file, then the page's JSON-LD, then OpenGraph. Anything short of a product is manual entry."""
    store = store_name(url)
    manual = lambda reason: Outcome("manual", url, Product(store=store), reason)  # noqa: E731
    shopify = Product()
    js_url = shopify_js_url(url)
    if js_url:
        try:
            shopify = extract_shopify(json.loads(fetcher.get(js_url, JSON_TYPES).body))
        except (FetchFailed, ValueError, RecursionError):
            shopify = Product()
    try:
        fetched = fetcher.get(url, PAGE_TYPES)
        page = fetched.body.decode("utf-8", errors="replace")
        from_page = extract_page(page, fetched.url)
        blocked = looks_blocked(page)
    except FetchFailed as error:
        if not shopify.title:
            return manual(error.reason)
        from_page, blocked = Product(store=store), False
    product = merge(shopify, from_page)
    product.store = product.store or store
    if not is_ready(product, blocked):
        return manual("blocked" if blocked else "no_product")
    image = ""
    if product.image:
        try:
            image = thumbnail(fetcher.get(product.image, IMAGE_TYPES).body)
        except (FetchFailed, Unsafe):
            image = ""
    product.image = image
    return Outcome("ready", url, product)


# MARK: The endpoint

class UnfurlRequest(BaseModel):
    ticket: str = Field(min_length=36, max_length=36)
    url: str = Field(min_length=8, max_length=URL_LIMIT)


app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
database_factory = share.PublicDatabase
fetcher_factory: Callable[[], SafeFetcher] = SafeFetcher


def ticket_state(record: dict[str, Any], now_ms: int) -> str:
    """A gifts ticket that has not expired and was not made to outlive the window. The naming endpoint refuses this kind, and this one refuses its."""
    if share.field(record, "note") != TICKET_NOTE:
        return "denied"
    expires = share.field(record, "expires")
    if not isinstance(expires, (int, float)) or expires <= now_ms:
        return "expired"
    if expires > now_ms + share.TICKET_WINDOW_MS:
        return "denied"
    return "ok"


def respond(body: dict[str, Any], status: int = 200) -> JSONResponse:
    return JSONResponse(body, status_code=status, headers={"Cache-Control": "no-store"})


@app.post("/api/unfurl")
def unfurl_endpoint(request: UnfurlRequest) -> JSONResponse:
    if not share.TOKEN_PATTERN.match(request.ticket):
        return respond({"state": "denied"}, 403)
    settings = share.Settings.from_env()
    if not settings:
        log.error("unfurl: not configured")
        return respond({"state": "unavailable"}, 503)
    try:
        database = database_factory(settings)
        record = database.lookup(request.ticket)
        if record is None or share.field(record, "note") != TICKET_NOTE:
            log.info("unfurl: no ticket")
            return respond({"state": "denied"}, 403)
        state = ticket_state(record, int(time.time() * 1000))
        removed = request.ticket in database.delete([request.ticket], missing_ok=False)
        if state != "ok":
            log.info("unfurl: ticket %s", state)
            return respond({"state": "denied"}, 403)
        if not removed:
            log.error("unfurl: could not delete the ticket")
            return respond({"state": "unavailable"}, 503)
    except share.CloudKitError as error:
        log.error("unfurl: CloudKit %s (%s)", error.code, error.status)
        return respond({"state": "unavailable"}, 503)
    except (httpx.HTTPError, ValueError) as error:
        log.error("unfurl: %s", type(error).__name__)
        return respond({"state": "unavailable"}, 503)

    url = strip_tracking(request.url.strip())
    try:
        check_target(url)
    except Unsafe as error:
        log.info("unfurl: rejected (%s)", error)
        return respond({"state": "rejected"}, 422)
    host = host_of(url)
    if is_manual_only_host(host):
        log.info("unfurl: %s is manual entry", host)
        return respond({"state": "manual", "url": url, "store": store_name(url), "reason": "store"})
    started = time.monotonic()
    try:
        outcome = unfurl(url, fetcher_factory())
    except Unsafe as error:
        log.info("unfurl: %s rejected (%s)", host, error)
        return respond({"state": "rejected"}, 422)
    log.info("unfurl: %s %s (%s) in %.1fs", host, outcome.state, outcome.reason or "ok", time.monotonic() - started)
    if outcome.state != "ready":
        return respond({"state": "manual", "url": url, "store": outcome.product.store, "reason": outcome.reason})
    return respond({"state": "ready", "url": url, "product": asdict(outcome.product)})

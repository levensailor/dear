"""Anonymous Rank-Off challenge fetch, response submission, results fetch, OG image, OG HTML, and expiry sweep.

A challenge is a `DearTopTenChallenge` record in the container's public CloudKit database,
created by the owner's device. Friends play on the web with no iCloud account:
- `GET /api/topten/challenge` returns only the topic title and slot limits (never the owner's items).
- `POST /api/topten/respond` validates the friend's own 3-10 item list, scores Taste Match (RBO_ext, p=0.9),
  writes a `DearTopTenResponse` record with the hash of a fresh viewer key, and returns the owner's list,
  all submitted friends' lists, and that viewer key (shown once).
- `GET /api/topten/results` returns the owner's list and all submitted friends' lists only for a `responseId`
  of that challenge presented with its viewer key (and never if the challenge was revoked or expired).
- `GET /api/topten/owner` returns a challenge's responses only to the owner key whose SHA-256 the owner's
  device saved on the challenge as `ownerKeyHash`. Nobody else can read `DearTopTenResponse` records.
A `group` mode challenge is a group list: the owner's items may be empty, and clients compute the Borda consensus
from the owner's list and every response.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import html
import io
import json
import logging
import os
import random
import re
import secrets
import time
import unicodedata
import uuid
from collections import defaultdict, deque
from datetime import datetime, timezone
from logging.handlers import RotatingFileHandler
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import httpx
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from dotenv import load_dotenv
from fastapi import FastAPI, Header, Query, Request
from fastapi.responses import HTMLResponse, JSONResponse, Response
from PIL import Image, ImageDraw, ImageFont
from pydantic import BaseModel, Field

load_dotenv()

CLOUDKIT_HOST = "https://api.apple-cloudkit.com"
CHALLENGE_TYPE = "DearTopTenChallenge"
RESPONSE_TYPE = "DearTopTenResponse"
BATCH = 200
SWEEP_PAGES = 10
TOKEN_PATTERN = re.compile(r"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
KEY_PATTERN = re.compile(r"^[0-9a-f]{64}$")
KEY_BYTES = 32
RANK_MODE = "rank_yours"
GUESS_MODE = "guess_mine"
GROUP_MODE = "group"
DEFAULT_MAX_RESPONSES = 20
MAX_NAME_LEN = 40
MAX_ENTRY_LEN = 120
MIN_ITEMS = 3
MAX_ITEMS = 10
RATE_WINDOW_SEC = 60.0
RATE_LIMIT_PER_IP = 20
READ_RATE_LIMIT_PER_IP = 60
CONTROLS = re.compile(r"[\x00-\x1f\x7f\u2028\u2029]")

LOG_NAME = "dear.topten"
LOG_FILE = "dear-topten.log"
EASTERN = ZoneInfo("America/New_York")

APP_ORIGIN = os.environ.get("DEAR_APP_ORIGIN", "https://my.dearnotes.app").rstrip("/")

log = logging.getLogger(LOG_NAME)


class _Eastern(logging.Formatter):
    def formatTime(self, record: logging.LogRecord, datefmt: str | None = None) -> str:
        return datetime.fromtimestamp(record.created, EASTERN).strftime("%Y-%m-%d %H:%M:%S %Z")


def configure_logging(directory: Path | None = None) -> None:
    """Console plus a 1 MB file kept as 3 rotations. Never log tokens, names, or item text."""
    if log.handlers:
        return
    log.setLevel(logging.INFO)
    log.propagate = False
    formatter = _Eastern("%(asctime)s %(levelname)s %(funcName)s:%(lineno)d %(message)s")
    stream = logging.StreamHandler()
    stream.setFormatter(formatter)
    log.addHandler(stream)
    folder = directory or Path(os.environ.get("DEAR_TOPTEN_LOG_DIR", "/tmp"))
    try:
        folder.mkdir(parents=True, exist_ok=True)
        file = RotatingFileHandler(folder / LOG_FILE, maxBytes=1_000_000, backupCount=3, encoding="utf-8")
    except OSError:
        return
    file.setFormatter(formatter)
    log.addHandler(file)


configure_logging()


class Settings(BaseModel):
    container: str
    environment: str
    key_id: str
    private_key_pem: str
    cron_secret: str = ""

    @classmethod
    def from_env(cls) -> "Settings | None":
        values = {
            "container": os.environ.get("CLOUDKIT_CONTAINER", "").strip(),
            "environment": os.environ.get("CLOUDKIT_ENVIRONMENT", "").strip(),
            "key_id": os.environ.get("CLOUDKIT_KEY_ID", "").strip(),
            "private_key_pem": os.environ.get("CLOUDKIT_PRIVATE_KEY", "").replace("\\n", "\n").strip(),
            "cron_secret": os.environ.get("CRON_SECRET", "").strip(),
        }
        if not all(values[key] for key in ("container", "environment", "key_id", "private_key_pem")):
            return None
        if values["environment"] not in ("development", "production"):
            return None
        return cls(**values)


def iso_date(now: float | None = None) -> str:
    moment = datetime.fromtimestamp(time.time() if now is None else now, timezone.utc)
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def signing_message(date: str, body: bytes, subpath: str) -> bytes:
    digest = base64.b64encode(hashlib.sha256(body).digest()).decode("ascii")
    return f"{date}:{digest}:{subpath}".encode("utf-8")


def sign(private_key: ec.EllipticCurvePrivateKey, date: str, body: bytes, subpath: str) -> str:
    signature = private_key.sign(signing_message(date, body, subpath), ec.ECDSA(hashes.SHA256()))
    return base64.b64encode(signature).decode("ascii")


class CloudKitError(Exception):
    def __init__(self, code: str, status: int = 0):
        super().__init__(code)
        self.code = code
        self.status = status


class PublicDatabase:
    """Signed server-to-server calls to the container's CloudKit public database."""

    def __init__(self, settings: Settings, client: httpx.Client | None = None):
        self.settings = settings
        self.key = serialization.load_pem_private_key(settings.private_key_pem.encode("utf-8"), password=None)
        if not isinstance(self.key, ec.EllipticCurvePrivateKey):
            raise ValueError("CLOUDKIT_PRIVATE_KEY must be an EC private key")
        self.client = client or httpx.Client(base_url=CLOUDKIT_HOST, timeout=15)

    def post(self, operation: str, payload: dict[str, Any]) -> dict[str, Any]:
        subpath = f"/database/1/{self.settings.container}/{self.settings.environment}/public/{operation}"
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        date = iso_date()
        headers = {
            "Content-Type": "application/json",
            "X-Apple-CloudKit-Request-KeyID": self.settings.key_id,
            "X-Apple-CloudKit-Request-ISO8601Date": date,
            "X-Apple-CloudKit-Request-SignatureV1": sign(self.key, date, body, subpath),
        }
        response = self.client.post(subpath, content=body, headers=headers)
        try:
            data = response.json()
        except ValueError:
            data = None
        if response.status_code >= 400:
            code = data.get("serverErrorCode") if isinstance(data, dict) else None
            raise CloudKitError(str(code or "HTTP_ERROR"), response.status_code)
        if not isinstance(data, dict):
            raise CloudKitError("INVALID_RESPONSE", response.status_code)
        if data.get("serverErrorCode"):
            raise CloudKitError(str(data["serverErrorCode"]), response.status_code)
        records = data.get("records")
        marker = data.get("continuationMarker")
        if not isinstance(records, list) or (marker is not None and not isinstance(marker, str)):
            raise CloudKitError("INVALID_RESPONSE", response.status_code)
        for record in records:
            if not isinstance(record, dict):
                raise CloudKitError("INVALID_RESPONSE", response.status_code)
            for name in ("recordName", "serverErrorCode"):
                if record.get(name) is not None and not isinstance(record[name], str):
                    raise CloudKitError("INVALID_RESPONSE", response.status_code)
            fields = record.get("fields")
            if fields is not None and (
                not isinstance(fields, dict)
                or any(value is not None and not isinstance(value, dict) for value in fields.values())
            ):
                raise CloudKitError("INVALID_RESPONSE", response.status_code)
        return data

    def lookup(self, record_name: str) -> dict[str, Any] | None:
        data = self.post("records/lookup", {"records": [{"recordName": record_name}]})
        record = (data.get("records") or [None])[0]
        if not record:
            return None
        code = record.get("serverErrorCode")
        if code == "NOT_FOUND":
            return None
        if code:
            raise CloudKitError(code)
        return record

    def count_responses(self, token: str, limit: int = DEFAULT_MAX_RESPONSES) -> int:
        payload = {
            "query": {
                "recordType": RESPONSE_TYPE,
                "filterBy": [{"comparator": "EQUALS", "fieldName": "challenge", "fieldValue": {"value": token, "type": "STRING"}}],
            },
            "resultsLimit": limit + 1,
            "desiredKeys": ["challenge"],
        }
        data = self.post("records/query", payload)
        records = [r for r in (data.get("records") or []) if r.get("recordName") and not r.get("serverErrorCode")]
        return len(records)

    def create_response(
        self, token: str, display_name: str, order: list[str], score: int, created_ms: int, viewer_key_hash: str
    ) -> str:
        record_name = str(uuid.uuid4())
        payload = {
            "operations": [
                {
                    "operationType": "create",
                    "record": {
                        "recordType": RESPONSE_TYPE,
                        "recordName": record_name,
                        "fields": {
                            "challenge": {"value": token, "type": "STRING"},
                            "displayName": {"value": display_name, "type": "STRING"},
                            "order": {"value": order, "type": "STRING_LIST"},
                            "score": {"value": score, "type": "INT64"},
                            "created": {"value": created_ms, "type": "TIMESTAMP"},
                            "viewerKeyHash": {"value": viewer_key_hash, "type": "STRING"},
                        },
                    },
                }
            ],
            "atomic": True,
        }
        data = self.post("records/modify", payload)
        records = data.get("records") or []
        if not records:
            raise CloudKitError("INVALID_RESPONSE")
        result = records[0]
        code = result.get("serverErrorCode")
        if code:
            raise CloudKitError(code)
        if not result.get("recordName"):
            raise CloudKitError("INVALID_RESPONSE")
        return str(result["recordName"])

    def response_names_for(self, token: str) -> list[str]:
        payload: dict[str, Any] = {
            "query": {
                "recordType": RESPONSE_TYPE,
                "filterBy": [{"comparator": "EQUALS", "fieldName": "challenge", "fieldValue": {"value": token, "type": "STRING"}}],
            },
            "resultsLimit": BATCH,
            "desiredKeys": ["challenge"],
        }
        names: list[str] = []
        markers: set[str] = set()
        for _ in range(SWEEP_PAGES):
            data = self.post("records/query", payload)
            for r in data.get("records") or []:
                code = r.get("serverErrorCode")
                if code == "NOT_FOUND":
                    continue
                if code:
                    raise CloudKitError(code)
                if not r.get("recordName"):
                    raise CloudKitError("INVALID_RESPONSE")
                names.append(r["recordName"])
            marker = data.get("continuationMarker")
            if not marker:
                return names
            if marker in markers:
                raise CloudKitError("INVALID_RESPONSE")
            markers.add(marker)
            payload["continuationMarker"] = marker
        raise CloudKitError("TOO_MANY_RESPONSES")

    def list_responses(self, token: str, limit: int = DEFAULT_MAX_RESPONSES) -> list[dict[str, Any]]:
        payload = {
            "query": {
                "recordType": RESPONSE_TYPE,
                "filterBy": [{"comparator": "EQUALS", "fieldName": "challenge", "fieldValue": {"value": token, "type": "STRING"}}],
            },
            "resultsLimit": max(1, min(BATCH, limit)),
            "desiredKeys": ["challenge", "displayName", "order", "score", "created"],
        }
        data = self.post("records/query", payload)
        items: list[dict[str, Any]] = []
        for rec in data.get("records") or []:
            if not rec.get("recordName") or rec.get("serverErrorCode"):
                continue
            order = field(rec, "order")
            if not isinstance(order, list) or not order:
                continue
            items.append(
                {
                    "id": str(rec["recordName"]),
                    "displayName": str(field(rec, "displayName") or "Friend"),
                    "order": [str(x) for x in order],
                    "score": int(field(rec, "score") or 0),
                    "created": int(field(rec, "created") or 0),
                }
            )
        items.sort(key=lambda r: r["created"], reverse=True)
        return items

    def expired_challenges(self, now_ms: int, marker: str | None) -> tuple[list[str], str | None]:
        payload: dict[str, Any] = {
            "query": {
                "recordType": CHALLENGE_TYPE,
                "filterBy": [{"comparator": "LESS_THAN", "fieldName": "expires", "fieldValue": {"value": now_ms, "type": "TIMESTAMP"}}],
            },
            "resultsLimit": BATCH,
            "desiredKeys": ["expires"],
        }
        if marker:
            payload["continuationMarker"] = marker
        data = self.post("records/query", payload)
        names = [r["recordName"] for r in (data.get("records") or []) if r.get("recordName") and not r.get("serverErrorCode")]
        return names, data.get("continuationMarker")

    def delete(self, record_names: list[str]) -> list[str]:
        if not record_names:
            return []
        operations = [{"operationType": "forceDelete", "record": {"recordName": name}} for name in record_names]
        data = self.post("records/modify", {"operations": operations, "atomic": False})
        deleted = []
        for result in data.get("records") or []:
            code = result.get("serverErrorCode")
            if code and code != "NOT_FOUND":
                log.warning("delete refused: %s", code)
                continue
            if result.get("recordName"):
                deleted.append(result["recordName"])
        return deleted


def field(record: dict[str, Any], name: str) -> Any:
    return ((record.get("fields") or {}).get(name) or {}).get("value")


def key_hash(key: str) -> str:
    """Lowercase hex SHA-256 of the key's UTF-8 bytes; Swift and TypeScript hash owner keys the same way."""
    return hashlib.sha256(key.encode("utf-8")).hexdigest()


def key_matches(key: str | None, stored: Any) -> bool:
    if not key or not KEY_PATTERN.match(key) or not isinstance(stored, str) or not stored:
        return False
    return hmac.compare_digest(key_hash(key), stored.lower())


def normalize_item(text: str) -> str:
    s = unicodedata.normalize("NFKC", text).casefold()
    s = "".join(ch if (ch.isalnum() or ch.isspace()) else " " for ch in s)
    s = re.sub(r"\s+", " ", s).strip()
    s = re.sub(r"^(?:the|a|an)\s+", "", s).strip()
    return s


def compute_rank_off_score(owner_items: list[str], friend_order: list[str]) -> int:
    n = len(owner_items)
    max_diff = (n * n) // 2
    if max_diff == 0:
        return 100
    friend_pos = {normalize_item(item): i for i, item in enumerate(friend_order)}
    total_diff = sum(abs(friend_pos[normalize_item(item)] - i) for i, item in enumerate(owner_items))
    return max(0, min(100, round(100 * (1 - total_diff / max_diff))))


def compute_rbo_ext(list_a: list[str], list_b: list[str], p: float = 0.9) -> float:
    """Extrapolated Rank-Biased Overlap (Webber et al. 2010, Eq. 32) matching Swift and TypeScript."""
    a = [k for k in (normalize_item(x) for x in list_a) if k]
    b = [k for k in (normalize_item(x) for x in list_b) if k]
    if not a or not b:
        return 0.0
    if len(a) < len(b):
        a, b = b, a
    l_len, s_len = len(a), len(b)
    seen_a: set[str] = set()
    seen_b: set[str] = set()
    overlap = 0
    sum1 = 0.0
    sum2 = 0.0
    xs = 0
    xl = 0
    for d in range(1, l_len + 1):
        item_a = a[d - 1]
        if item_a not in seen_a:
            seen_a.add(item_a)
            if item_a in seen_b:
                overlap += 1
        if d <= s_len:
            item_b = b[d - 1]
            if item_b not in seen_b:
                seen_b.add(item_b)
                if item_b in seen_a:
                    overlap += 1
        if d == s_len:
            xs = overlap
        if d == l_len:
            xl = overlap
        pd = p**d
        sum1 += (overlap / d) * pd
        if d > s_len:
            sum2 += ((xs * (d - s_len)) / (s_len * d)) * pd
    return ((1.0 - p) / p) * (sum1 + sum2) + ((xl - xs) / l_len + xs / s_len) * (p**l_len)


def compute_taste_match_percent(owner_items: list[str], friend_items: list[str], p: float = 0.9) -> int:
    raw = compute_rbo_ext(owner_items, friend_items, p=p) * 100.0
    return max(0, min(100, int(raw + 0.5)))


def clean_entry(raw: str) -> str:
    return re.sub(r"\s+", " ", CONTROLS.sub(" ", raw or "")).strip()


def validate_friend_order(raw_order: list[str]) -> list[str] | None:
    """Validate a friend's free-text 3-10 item list: non-empty, <= MAX_ENTRY_LEN, no normalized duplicates."""
    if len(raw_order) < MIN_ITEMS or len(raw_order) > MAX_ITEMS:
        return None
    cleaned: list[str] = []
    seen: set[str] = set()
    for item in raw_order:
        entry = clean_entry(item)
        if not entry or len(entry) > MAX_ENTRY_LEN:
            return None
        key = normalize_item(entry)
        if not key or key in seen:
            return None
        seen.add(key)
        cleaned.append(entry)
    return cleaned


def shuffle_not_original_or_reverse(items: list[str]) -> list[str]:
    if len(items) < 3:
        return list(items)
    out = list(items)
    rev = list(reversed(items))
    for _ in range(12):
        random.shuffle(out)
        if out != items and out != rev:
            return out
    return [items[1], items[0], *items[2:]]


def challenge_mode(record: dict[str, Any]) -> str:
    mode = field(record, "mode")
    return mode if mode in (GROUP_MODE, GUESS_MODE) else RANK_MODE


def owner_items(record: dict[str, Any]) -> list[str]:
    items = field(record, "items")
    return [str(item) for item in items] if isinstance(items, list) else []


def challenge_state(record: dict[str, Any], now_ms: int) -> str:
    if record.get("recordType") and record.get("recordType") != CHALLENGE_TYPE:
        return "missing"
    revoked = field(record, "revoked")
    if revoked in (1, "1", True):
        return "revoked"
    expires = field(record, "expires")
    if not isinstance(expires, (int, float)) or expires <= now_ms:
        return "expired"
    count = len(owner_items(record))
    if challenge_mode(record) == GROUP_MODE and count == 0:
        return "ok"
    if count < MIN_ITEMS or count > MAX_ITEMS:
        return "missing"
    return "ok"


def clean_display_name(raw: str) -> str:
    return re.sub(r"\s+", " ", CONTROLS.sub(" ", raw or "")).strip()


class RateLimiter:
    """In-memory sliding-window rate limiter per client IP."""

    def __init__(self, limit: int = RATE_LIMIT_PER_IP, window: float = RATE_WINDOW_SEC):
        self.limit = limit
        self.window = window
        self.buckets: dict[str, deque[float]] = defaultdict(deque)

    def allow(self, key: str, now: float | None = None) -> bool:
        ts = time.monotonic() if now is None else now
        q = self.buckets[key]
        cutoff = ts - self.window
        while q and q[0] <= cutoff:
            q.popleft()
        if len(q) >= self.limit:
            return False
        q.append(ts)
        return True


def client_ip(request: Request) -> str:
    for header in ("x-vercel-forwarded-for", "x-real-ip", "x-forwarded-for"):
        raw = request.headers.get(header, "")
        if raw:
            return raw.split(",")[0].strip() or "unknown"
    return request.client.host if request.client else "unknown"


def unavailable() -> JSONResponse:
    return JSONResponse({"state": "unavailable"}, status_code=503)


class RespondRequest(BaseModel):
    token: str = Field(min_length=36, max_length=36)
    displayName: str = Field(min_length=1, max_length=80)
    order: list[str] = Field(min_length=MIN_ITEMS, max_length=MAX_ITEMS)


app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
database_factory = PublicDatabase
rate_limiter = RateLimiter()
read_rate_limiter = RateLimiter(limit=READ_RATE_LIMIT_PER_IP, window=RATE_WINDOW_SEC)


@app.get("/api/topten/challenge")
def get_challenge(request: Request, t: str = Query(default="")) -> JSONResponse:
    if not read_rate_limiter.allow(client_ip(request)):
        log.warning("challenge: rate_limited")
        return JSONResponse({"state": "rate_limited"}, status_code=429)
    if not TOKEN_PATTERN.match(t):
        return JSONResponse({"state": "missing"}, status_code=404)
    settings = Settings.from_env()
    if not settings:
        log.error("challenge: not configured")
        return unavailable()
    try:
        db = database_factory(settings)
        record = db.lookup(t)
        if record is None:
            log.info("challenge: missing")
            return JSONResponse({"state": "missing"}, status_code=404)
        state = challenge_state(record, int(time.time() * 1000))
        if state != "ok":
            log.info("challenge: %s", state)
            status = 404 if state == "missing" else 410
            return JSONResponse({"state": state}, status_code=status)
        max_resp = int(field(record, "maxResponses") or DEFAULT_MAX_RESPONSES)
        if db.count_responses(t, limit=max_resp) >= max_resp:
            log.info("challenge: full")
            return JSONResponse({"state": "full"}, status_code=410)
    except CloudKitError as error:
        log.error("challenge: CloudKit %s (%s)", error.code, error.status)
        return unavailable()
    except (httpx.HTTPError, ValueError) as error:
        log.error("challenge: %s", type(error).__name__)
        return unavailable()

    raw_items = owner_items(record)
    title = str(field(record, "title") or "Top 10")
    owner_name = str(field(record, "ownerName") or "")
    mode = challenge_mode(record)
    log.info("challenge: ready (mode=%s, %d owner items, hidden)", mode, len(raw_items))
    return JSONResponse(
        {
            "state": "ready",
            "title": title,
            "ownerName": owner_name,
            "mode": mode,
            "itemCount": len(raw_items),
            "minItems": MIN_ITEMS,
            "maxItems": MAX_ITEMS,
        },
        headers={"Cache-Control": "no-store"},
    )


@app.post("/api/topten/respond")
def post_respond(body: RespondRequest, request: Request) -> JSONResponse:
    if not rate_limiter.allow(client_ip(request)):
        log.warning("respond: rate_limited")
        return JSONResponse({"state": "rate_limited"}, status_code=429)
    if not TOKEN_PATTERN.match(body.token):
        return JSONResponse({"state": "missing"}, status_code=404)
    display_name = clean_display_name(body.displayName)
    if not display_name or len(display_name) > MAX_NAME_LEN:
        return JSONResponse({"state": "invalid"}, status_code=422)
    cleaned_order = validate_friend_order(body.order)
    if cleaned_order is None:
        log.info("respond: invalid order")
        return JSONResponse({"state": "invalid"}, status_code=422)
    settings = Settings.from_env()
    if not settings:
        log.error("respond: not configured")
        return unavailable()
    now_ms = int(time.time() * 1000)
    try:
        db = database_factory(settings)
        record = db.lookup(body.token)
        if record is None:
            log.info("respond: missing")
            return JSONResponse({"state": "missing"}, status_code=404)
        state = challenge_state(record, now_ms)
        if state != "ok":
            log.info("respond: %s", state)
            status = 404 if state == "missing" else 410
            return JSONResponse({"state": state}, status_code=status)
        items = owner_items(record)
        max_resp = int(field(record, "maxResponses") or DEFAULT_MAX_RESPONSES)
        if db.count_responses(body.token, limit=max_resp) >= max_resp:
            log.info("respond: full")
            return JSONResponse({"state": "full"}, status_code=410)
        score = compute_taste_match_percent(items, cleaned_order) if items else 0
        viewer_key = secrets.token_hex(KEY_BYTES)
        response_id = db.create_response(body.token, display_name, cleaned_order, score, now_ms, key_hash(viewer_key))
        responses = db.list_responses(body.token, limit=max_resp)
        if not any(r["id"] == response_id for r in responses):
            responses.insert(
                0,
                {
                    "id": response_id,
                    "displayName": display_name,
                    "order": cleaned_order,
                    "score": score,
                    "created": now_ms,
                },
            )
    except CloudKitError as error:
        log.error("respond: CloudKit %s (%s)", error.code, error.status)
        return unavailable()
    except (httpx.HTTPError, ValueError) as error:
        log.error("respond: %s", type(error).__name__)
        return unavailable()

    title = str(field(record, "title") or "Top 10")
    owner_name = str(field(record, "ownerName") or "")
    mode = challenge_mode(record)
    log.info("respond: saved (mode=%s, %d items, score=%d, total_responses=%d)", mode, len(cleaned_order), score, len(responses))
    return JSONResponse(
        {
            "state": "ready",
            "responseId": response_id,
            "viewerKey": viewer_key,
            "score": score,
            "ownerItems": items,
            "order": cleaned_order,
            "title": title,
            "ownerName": owner_name,
            "mode": mode,
            "responses": responses,
        },
        headers={"Cache-Control": "no-store"},
    )


@app.get("/api/topten/results")
def get_results(
    request: Request,
    t: str = Query(default=""),
    r: str = Query(default=""),
    x_dear_viewer_key: str | None = Header(default=None),
) -> JSONResponse:
    if not read_rate_limiter.allow(client_ip(request)):
        log.warning("results: rate_limited")
        return JSONResponse({"state": "rate_limited"}, status_code=429)
    if not TOKEN_PATTERN.match(t):
        return JSONResponse({"state": "missing"}, status_code=404)
    if not TOKEN_PATTERN.match(r) or not x_dear_viewer_key or not KEY_PATTERN.match(x_dear_viewer_key):
        return JSONResponse({"state": "unauthorized"}, status_code=403)
    settings = Settings.from_env()
    if not settings:
        log.error("results: not configured")
        return unavailable()
    now_ms = int(time.time() * 1000)
    try:
        db = database_factory(settings)
        record = db.lookup(t)
        if record is None or (record.get("recordType") and record.get("recordType") != CHALLENGE_TYPE):
            log.info("results: missing")
            return JSONResponse({"state": "missing"}, status_code=404)
        revoked = field(record, "revoked")
        if revoked in (1, "1", True):
            log.info("results: revoked")
            return JSONResponse({"state": "revoked"}, status_code=410)
        expires = field(record, "expires")
        if not isinstance(expires, (int, float)) or expires <= now_ms:
            log.info("results: expired")
            return JSONResponse({"state": "expired"}, status_code=410)
        resp_record = db.lookup(r)
        if (
            resp_record is None
            or (resp_record.get("recordType") and resp_record.get("recordType") != RESPONSE_TYPE)
            or str(field(resp_record, "challenge") or "") != t
            or not key_matches(x_dear_viewer_key, field(resp_record, "viewerKeyHash"))
        ):
            log.info("results: unauthorized")
            return JSONResponse({"state": "unauthorized"}, status_code=403)
        max_resp = int(field(record, "maxResponses") or DEFAULT_MAX_RESPONSES)
        responses = db.list_responses(t, limit=max_resp)
    except CloudKitError as error:
        log.error("results: CloudKit %s (%s)", error.code, error.status)
        return unavailable()
    except (httpx.HTTPError, ValueError) as error:
        log.error("results: %s", type(error).__name__)
        return unavailable()

    title = str(field(record, "title") or "Top 10")
    owner_name = str(field(record, "ownerName") or "")
    mode = challenge_mode(record)
    log.info("results: ready (mode=%s, %d responses)", mode, len(responses))
    return JSONResponse(
        {
            "state": "ready",
            "responseId": r,
            "title": title,
            "ownerName": owner_name,
            "mode": mode,
            "ownerItems": owner_items(record),
            "responses": responses,
        },
        headers={"Cache-Control": "no-store"},
    )


@app.get("/api/topten/owner")
def get_owner_responses(
    request: Request,
    t: str = Query(default=""),
    x_dear_owner_key: str | None = Header(default=None),
) -> JSONResponse:
    """The owner's view of every response, including after the Rank-Off is revoked or has expired."""
    if not read_rate_limiter.allow(client_ip(request)):
        log.warning("owner: rate_limited")
        return JSONResponse({"state": "rate_limited"}, status_code=429)
    if not TOKEN_PATTERN.match(t):
        return JSONResponse({"state": "missing"}, status_code=404)
    if not x_dear_owner_key or not KEY_PATTERN.match(x_dear_owner_key):
        return JSONResponse({"state": "unauthorized"}, status_code=403)
    settings = Settings.from_env()
    if not settings:
        log.error("owner: not configured")
        return unavailable()
    try:
        db = database_factory(settings)
        record = db.lookup(t)
        if record is None or (record.get("recordType") and record.get("recordType") != CHALLENGE_TYPE):
            log.info("owner: missing")
            return JSONResponse({"state": "missing"}, status_code=404)
        if not key_matches(x_dear_owner_key, field(record, "ownerKeyHash")):
            log.info("owner: unauthorized")
            return JSONResponse({"state": "unauthorized"}, status_code=403)
        max_resp = int(field(record, "maxResponses") or DEFAULT_MAX_RESPONSES)
        responses = db.list_responses(t, limit=max_resp)
    except CloudKitError as error:
        log.error("owner: CloudKit %s (%s)", error.code, error.status)
        return unavailable()
    except (httpx.HTTPError, ValueError) as error:
        log.error("owner: %s", type(error).__name__)
        return unavailable()

    log.info("owner: ready (%d responses)", len(responses))
    return JSONResponse({"state": "ready", "responses": responses}, headers={"Cache-Control": "no-store"})


def _wrap_two_lines(text: str, max_chars: int = 22) -> list[str]:
    words = text.upper().split()
    lines: list[str] = []
    cur = ""
    for word in words:
        candidate = f"{cur} {word}".strip()
        if len(candidate) <= max_chars:
            cur = candidate
        else:
            if cur:
                lines.append(cur)
                if len(lines) == 2:
                    lines[-1] = lines[-1][: max(1, max_chars - 1)].rstrip() + "…"
                    return lines
            cur = word[:max_chars]
    if cur:
        lines.append(cur)
    return lines[:2] or ["TOP 10"]


def render_og_png(topic: str | None, item_count: int = 5, mode: str = RANK_MODE) -> bytes:
    """Renders a 1200x630 PNG preview card. Never includes item names, owner name, or scores."""
    width, height = 1200, 630
    img = Image.new("RGB", (width, height), color=(251, 250, 247))  # #FBFAF7 paper
    draw = ImageDraw.Draw(img)

    # Subtle border
    draw.rectangle([(24, 24), (width - 25, height - 25)], outline=(226, 222, 214), width=2)

    font_small = ImageFont.load_default(size=28)
    font_title = ImageFont.load_default(size=68)
    font_sub = ImageFont.load_default(size=32)
    font_brand = ImageFont.load_default(size=30)

    # Eyebrow
    group = mode == GROUP_MODE
    draw.text((80, 76), "GROUP LIST" if group else "RANK-OFF", fill=(200, 90, 50), font=font_small)

    # Topic (max 2 lines) or generic
    display_topic = topic.strip() if topic and topic.strip() else "Dear Rank-Off"
    lines = _wrap_two_lines(display_topic, max_chars=24)
    y = 140
    for line in lines:
        draw.text((80, y), line, fill=(28, 25, 23), font=font_title)
        y += 84

    # Row of n blank outline squares
    sq_count = max(3, min(10, item_count))
    sq_size = 56
    sq_gap = 16
    sq_y = y + 36
    for i in range(sq_count):
        x0 = 80 + i * (sq_size + sq_gap)
        draw.rounded_rectangle([(x0, sq_y), (x0 + sq_size, sq_y + sq_size)], radius=10, outline=(180, 173, 162), width=3)

    # Subtitle
    if topic and topic.strip() and group:
        subtitle = "Add your Top 10. See what the group agrees on."
    elif topic and topic.strip():
        subtitle = "Rank your own Top 10. See how your taste matches."
    else:
        subtitle = "Play in your browser. No account needed."
    draw.text((80, sq_y + sq_size + 40), subtitle, fill=(108, 102, 94), font=font_sub)

    # Wordmark bottom right
    draw.text((width - 160, height - 88), "Dear", fill=(108, 102, 94), font=font_brand)

    buf = io.BytesIO()
    img.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


@app.get("/api/topten/og")
def get_og_image(t: str = Query(default="")) -> Response:
    topic: str | None = None
    count = 5
    mode = RANK_MODE
    if TOKEN_PATTERN.match(t):
        settings = Settings.from_env()
        if settings:
            try:
                db = database_factory(settings)
                record = db.lookup(t)
                if record and challenge_state(record, int(time.time() * 1000)) == "ok":
                    topic = str(field(record, "title") or "Top 10")
                    count = len(owner_items(record)) or MAX_ITEMS
                    mode = challenge_mode(record)
            except (CloudKitError, httpx.HTTPError, ValueError):
                topic = None
    png = render_og_png(topic, item_count=count, mode=mode)
    return Response(content=png, media_type="image/png", headers={"Cache-Control": "public, max-age=300"})


def _load_index_html() -> str:
    for candidate in (Path(__file__).resolve().parent.parent / "dist" / "index.html", Path(__file__).resolve().parent.parent / "index.html"):
        if candidate.is_file():
            return candidate.read_text(encoding="utf-8")
    return "<!doctype html><html><head><title>Dear</title></head><body><div id=\"root\"></div></body></html>"


@app.get("/api/topten/page")
def get_og_page(topten: str = Query(default="")) -> HTMLResponse:
    topic = "Dear Rank-Off"
    if TOKEN_PATTERN.match(topten):
        settings = Settings.from_env()
        if settings:
            try:
                db = database_factory(settings)
                record = db.lookup(topten)
                if record and challenge_state(record, int(time.time() * 1000)) == "ok":
                    raw_title = str(field(record, "title") or "").strip()
                    if raw_title:
                        label = "Group list" if challenge_mode(record) == GROUP_MODE else "Rank-Off"
                        topic = f"{label}: {raw_title}"
            except (CloudKitError, httpx.HTTPError, ValueError):
                pass
    safe_title = html.escape(topic, quote=True)
    safe_desc = html.escape("Play in your browser. No account needed.", quote=True)
    safe_token = html.escape(topten, quote=True) if TOKEN_PATTERN.match(topten) else ""
    og_image = f"{APP_ORIGIN}/api/topten/og?t={safe_token}" if safe_token else f"{APP_ORIGIN}/api/topten/og"
    meta = (
        f'<meta property="og:title" content="{safe_title}" />'
        f'<meta property="og:description" content="{safe_desc}" />'
        f'<meta property="og:image" content="{og_image}" />'
        f'<meta property="og:image:width" content="1200" />'
        f'<meta property="og:image:height" content="630" />'
        f'<meta name="twitter:card" content="summary_large_image" />'
    )
    page = _load_index_html()
    if "</head>" in page:
        page = page.replace("</head>", f"{meta}</head>", 1)
    else:
        page = meta + page
    return HTMLResponse(content=page, headers={"Cache-Control": "no-store"})


def authorized(header: str | None, secret: str) -> bool:
    if not secret or not header or not header.startswith("Bearer "):
        return False
    return hmac.compare_digest(header.removeprefix("Bearer ").encode("utf-8"), secret.encode("utf-8"))


@app.get("/api/topten/sweep")
def sweep(authorization: str | None = Header(default=None)) -> JSONResponse:
    settings = Settings.from_env()
    if not settings:
        log.error("sweep: not configured")
        return unavailable()
    if not authorized(authorization, settings.cron_secret):
        return JSONResponse({"state": "unauthorized"}, status_code=401)
    now_ms = int(time.time() * 1000)
    found = deleted = 0
    incomplete = False
    marker: str | None = None
    try:
        db = database_factory(settings)
        for _ in range(SWEEP_PAGES):
            names, next_marker = db.expired_challenges(now_ms, marker)
            found += len(names)
            ready: list[str] = []
            for challenge_token in names:
                resp_names = db.response_names_for(challenge_token)
                removed: set[str] = set()
                for start in range(0, len(resp_names), BATCH):
                    batch = db.delete(resp_names[start:start + BATCH])
                    deleted += len(batch)
                    removed.update(batch)
                # Keep the parent so the next daily sweep can retry remaining responses.
                if set(resp_names).issubset(removed):
                    ready.append(challenge_token)
                else:
                    incomplete = True
                    log.warning("sweep: retained challenge because some responses remain")
            if ready:
                deleted += len(db.delete(ready))
            if not next_marker or next_marker == marker:
                break
            marker = next_marker
    except CloudKitError as error:
        log.error("sweep: CloudKit %s (%s) after %d deleted", error.code, error.status, deleted)
        return JSONResponse({"state": "error", "found": found, "deleted": deleted}, status_code=502)
    except (httpx.HTTPError, ValueError) as error:
        log.error("sweep: %s after %d deleted", type(error).__name__, deleted)
        return JSONResponse({"state": "error", "found": found, "deleted": deleted}, status_code=502)
    if incomplete:
        return JSONResponse({"state": "error", "found": found, "deleted": deleted}, status_code=502)
    log.info("sweep: found %d expired challenges, deleted %d records", found, deleted)
    return JSONResponse({"state": "done", "found": found, "deleted": deleted})

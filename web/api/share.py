"""One-time shared notes, and names for images pasted on the web Inspiration board.

A shared note is a `DearShare` record in the container's public CloudKit database,
created by the sharing device. Only its creator may write it, so the viewer cannot
mark it used. This function reads it with a server-to-server key, deletes it, and
only then returns it, so a link opens once. A daily cron deletes links past `expires`.

Naming an image needs a signed-in iCloud user. CloudKit web tokens last one request,
so the browser proves sign-in by creating a short-lived `DearShare` ticket, which only
an iCloud user may create. This function deletes the ticket, sends the image to a
vision model through Vercel AI Gateway, and keeps nothing.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import os
import re
import time
from datetime import datetime, timezone
from logging.handlers import RotatingFileHandler
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import httpx
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from dotenv import load_dotenv
from fastapi import FastAPI, Header
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field

load_dotenv()

CLOUDKIT_HOST = "https://api.apple-cloudkit.com"
RECORD_TYPE = "DearShare"
# CloudKit accepts at most 200 operations per records/modify request.
BATCH = 200
SWEEP_PAGES = 10
TOKEN_PATTERN = re.compile(r"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
LOG_NAME = "dear.share"
LOG_FILE = "dear-share.log"
EASTERN = ZoneInfo("America/New_York")

TICKET_NOTE = "inspiration-describe"
TICKET_WINDOW_MS = 10 * 60 * 1000
GATEWAY_URL = "https://ai-gateway.vercel.sh/v1/chat/completions"
DEFAULT_MODEL = "google/gemini-2.5-flash"
GATEWAY_TIMEOUT = 20
IMAGE_LIMIT = 1_500_000
IMAGE_PATTERN = re.compile(r"^data:image/(?:jpeg|png|webp|gif);base64,[A-Za-z0-9+/]+={0,2}$")
TITLE_MIN = 3
TITLE_MAX = 15
DESCRIBE_PROMPT = (
    "You name pictures on a personal mood board. Reply with only a title of 3 to 15 characters: "
    "one word or a short phrase naming the picture's topic. No quotes, no punctuation, no explanation."
)

log = logging.getLogger(LOG_NAME)


class _Eastern(logging.Formatter):
    def formatTime(self, record: logging.LogRecord, datefmt: str | None = None) -> str:
        return datetime.fromtimestamp(record.created, EASTERN).strftime("%Y-%m-%d %H:%M:%S %Z")


def configure_logging(directory: Path | None = None) -> None:
    """Console plus a 1 MB file kept as 3 rotations. Lines carry counts and states, never tokens or note text."""
    if log.handlers:
        return
    log.setLevel(logging.INFO)
    log.propagate = False
    formatter = _Eastern("%(asctime)s %(levelname)s %(funcName)s:%(lineno)d %(message)s")
    stream = logging.StreamHandler()
    stream.setFormatter(formatter)
    log.addHandler(stream)
    folder = directory or Path(os.environ.get("DEAR_SHARE_LOG_DIR", "/tmp"))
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
    """ISO 8601 in UTC without milliseconds, the form CloudKit signs."""
    moment = datetime.fromtimestamp(time.time() if now is None else now, timezone.utc)
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def signing_message(date: str, body: bytes, subpath: str) -> bytes:
    """`[date]:[base64 SHA-256 of the body]:[subpath]`, per CloudKit Web Services."""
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


class GatewayError(Exception):
    def __init__(self, status: int):
        super().__init__(status)
        self.status = status


class PublicDatabase:
    """Signed calls to the container's public database."""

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

    def delete(self, record_names: list[str], missing_ok: bool = True) -> list[str]:
        """Deletes the records and returns the names CloudKit confirmed.

        With `missing_ok=False`, a record that was already gone is not confirmed, so two
        requests racing for the same one-time record cannot both claim it.
        """
        operations = [{"operationType": "forceDelete", "record": {"recordName": name}} for name in record_names]
        data = self.post("records/modify", {"operations": operations, "atomic": False})
        deleted = []
        for result in data.get("records") or []:
            code = result.get("serverErrorCode")
            if code == "NOT_FOUND" and not missing_ok:
                continue
            if code and code != "NOT_FOUND":
                log.warning("delete refused: %s", code)
                continue
            if result.get("recordName"):
                deleted.append(result["recordName"])
        return deleted

    def expired(self, now_ms: int, marker: str | None) -> tuple[list[str], str | None]:
        payload: dict[str, Any] = {
            "query": {
                "recordType": RECORD_TYPE,
                "filterBy": [{"comparator": "LESS_THAN", "fieldName": "expires", "fieldValue": {"value": now_ms, "type": "TIMESTAMP"}}],
            },
            "resultsLimit": BATCH,
            "desiredKeys": ["expires"],
        }
        if marker:
            payload["continuationMarker"] = marker
        data = self.post("records/query", payload)
        names = [record["recordName"] for record in data.get("records") or [] if record.get("recordName") and not record.get("serverErrorCode")]
        return names, data.get("continuationMarker")


def field(record: dict[str, Any], name: str) -> Any:
    return ((record.get("fields") or {}).get(name) or {}).get("value")


def share_state(record: dict[str, Any], now_ms: int) -> str:
    used = field(record, "used")
    if used in (1, "1", True):
        return "used"
    expires = field(record, "expires")
    if not isinstance(expires, (int, float)) or expires <= now_ms:
        return "expired"
    return "ok"


class OpenRequest(BaseModel):
    token: str = Field(min_length=36, max_length=36)


def unavailable() -> JSONResponse:
    return JSONResponse({"state": "unavailable"}, status_code=503)


app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
database_factory = PublicDatabase


@app.post("/api/share/open")
def open_share(request: OpenRequest) -> JSONResponse:
    if not TOKEN_PATTERN.match(request.token):
        return JSONResponse({"state": "missing"}, status_code=404)
    settings = Settings.from_env()
    if not settings:
        log.error("share endpoint is not configured")
        return unavailable()
    try:
        database = database_factory(settings)
        record = database.lookup(request.token)
        if record is None:
            log.info("open: missing")
            return JSONResponse({"state": "missing"}, status_code=404)
        state = share_state(record, int(time.time() * 1000))
        if state != "ok":
            database.delete([request.token])
            log.info("open: %s", state)
            return JSONResponse({"state": state}, status_code=410)
        if request.token not in database.delete([request.token], missing_ok=False):
            log.error("open: could not delete before serving")
            return unavailable()
    except CloudKitError as error:
        log.error("open: CloudKit %s (%s)", error.code, error.status)
        return unavailable()
    except (httpx.HTTPError, ValueError) as error:
        log.error("open: %s", type(error).__name__)
        return unavailable()
    title = str(field(record, "title") or "Shared note")
    body = str(field(record, "body") or "")
    log.info("open: served")
    return JSONResponse({"state": "ready", "title": title, "body": body}, headers={"Cache-Control": "no-store"})


def bubble_title(raw: str) -> str:
    """Up to 15 characters of whole words, or '' when fewer than 3 are left. Matches `bubbleTitle` in globe.js."""
    cleaned = re.sub(r"[^\w'&\- ]+", " ", (raw or "").replace("_", " "))
    words = re.sub(r"\s+", " ", cleaned).strip().split(" ")
    words = [word for word in words if word]
    out = ""
    for word in words:
        joined = f"{out} {word}" if out else word
        if len(joined) > TITLE_MAX:
            break
        out = joined
    if not out and words:
        out = words[0][:TITLE_MAX]
    out = re.sub(r"^[-'&\s]+|[-'&\s]+$", "", out)
    if len(out) < TITLE_MIN:
        return ""
    return out[0].upper() + out[1:]


def ticket_state(record: dict[str, Any], now_ms: int, note: str = TICKET_NOTE) -> str:
    if field(record, "note") != note:
        return "denied"
    expires = field(record, "expires")
    if not isinstance(expires, (int, float)) or expires <= now_ms:
        return "expired"
    if expires > now_ms + TICKET_WINDOW_MS:
        return "denied"
    return "ok"


class Hints(BaseModel):
    model_config = ConfigDict(extra="ignore")

    name: str = Field(default="", max_length=500)
    alt: str = Field(default="", max_length=500)
    title: str = Field(default="", max_length=500)
    url: str = Field(default="", max_length=500)
    text: str = Field(default="", max_length=500)


class DescribeRequest(BaseModel):
    ticket: str = Field(min_length=36, max_length=36)
    image: str = Field(min_length=32, max_length=IMAGE_LIMIT)
    hints: Hints = Field(default_factory=Hints)


def describe_messages(image: str, hints: Hints) -> list[dict[str, Any]]:
    lines = [f"{key}: {value}" for key, value in hints.model_dump().items() if value.strip()]
    context = "Hints that came with the picture (they may be unhelpful):\n" + "\n".join(lines) if lines else "No hints came with the picture."
    return [
        {"role": "system", "content": DESCRIBE_PROMPT},
        {"role": "user", "content": [{"type": "text", "text": context}, {"type": "image_url", "image_url": {"url": image}}]},
    ]


def gateway_token(oidc_header: str | None) -> str:
    """An AI Gateway key when set, otherwise the OIDC token Vercel adds to each request to a deployed function."""
    return (os.environ.get("AI_GATEWAY_API_KEY") or oidc_header or os.environ.get("VERCEL_OIDC_TOKEN") or "").strip()


def ask_gateway(token: str, payload: dict[str, Any]) -> str:
    """The reply text of an OpenAI-compatible chat completion through AI Gateway."""
    headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
    with httpx.Client(timeout=GATEWAY_TIMEOUT) as client:
        response = client.post(GATEWAY_URL, json=payload, headers=headers)
    if response.status_code >= 400:
        raise GatewayError(response.status_code)
    data = response.json()
    choices = data.get("choices") if isinstance(data, dict) else None
    choice = choices[0] if isinstance(choices, list) and choices and isinstance(choices[0], dict) else {}
    message = choice.get("message")
    content = message.get("content") if isinstance(message, dict) else None
    return content if isinstance(content, str) else ""


gateway = ask_gateway


@app.post("/api/inspiration/describe")
def describe_image(request: DescribeRequest, x_vercel_oidc_token: str | None = Header(default=None)) -> JSONResponse:
    if not TOKEN_PATTERN.match(request.ticket):
        return JSONResponse({"state": "denied"}, status_code=403)
    if not IMAGE_PATTERN.match(request.image):
        return JSONResponse({"state": "invalid"}, status_code=422)
    settings = Settings.from_env()
    token = gateway_token(x_vercel_oidc_token)
    if not settings or not token:
        log.error("describe: not configured (cloudkit %s, gateway %s)", bool(settings), bool(token))
        return unavailable()
    try:
        database = database_factory(settings)
        record = database.lookup(request.ticket)
        if record is None:
            log.info("describe: no ticket")
            return JSONResponse({"state": "denied"}, status_code=403)
        state = ticket_state(record, int(time.time() * 1000))
        if state == "denied":
            log.info("describe: not a naming ticket")
            return JSONResponse({"state": "denied"}, status_code=403)
        removed = request.ticket in database.delete([request.ticket], missing_ok=False)
        if state != "ok":
            log.info("describe: ticket %s", state)
            return JSONResponse({"state": "denied"}, status_code=403)
        if not removed:
            log.error("describe: could not delete the ticket")
            return unavailable()
    except CloudKitError as error:
        log.error("describe: CloudKit %s (%s)", error.code, error.status)
        return unavailable()
    except (httpx.HTTPError, ValueError) as error:
        log.error("describe: %s", type(error).__name__)
        return unavailable()
    model = os.environ.get("INSPIRATION_MODEL", DEFAULT_MODEL).strip() or DEFAULT_MODEL
    payload = {
        "model": model,
        "max_tokens": 24,
        # Without this, reasoning models spend the whole budget thinking and return no text.
        "reasoning_effort": "none",
        # Route only to providers that keep nothing and do not train on the image; the privacy policy depends on it.
        "providerOptions": {"gateway": {"zeroDataRetention": True, "disallowPromptTraining": True}},
        "messages": describe_messages(request.image, request.hints),
    }
    started = time.monotonic()
    try:
        reply = gateway(token, payload)
    except GatewayError as error:
        log.error("describe: gateway HTTP %s from %s", error.status, model)
        return unavailable()
    except (httpx.HTTPError, ValueError) as error:
        log.error("describe: gateway %s from %s", type(error).__name__, model)
        return unavailable()
    title = bubble_title(reply)
    log.info("describe: %s from %s in %.1fs, image %d chars", "named" if title else "unnamed", model, time.monotonic() - started, len(request.image))
    return JSONResponse({"state": "named" if title else "unnamed", "title": title}, headers={"Cache-Control": "no-store"})


def authorized(header: str | None, secret: str) -> bool:
    if not secret or not header or not header.startswith("Bearer "):
        return False
    return hmac.compare_digest(header.removeprefix("Bearer ").encode("utf-8"), secret.encode("utf-8"))


@app.get("/api/share/sweep")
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
        database = database_factory(settings)
        for _ in range(SWEEP_PAGES):
            names, next_marker = database.expired(now_ms, marker)
            found += len(names)
            if names:
                removed = database.delete(names)
                deleted += len(removed)
                if not set(names).issubset(removed):
                    incomplete = True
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
        log.error("sweep: incomplete after %d of %d deleted", deleted, found)
        return JSONResponse({"state": "error", "found": found, "deleted": deleted}, status_code=502)
    log.info("sweep: found %d, deleted %d", found, deleted)
    return JSONResponse({"state": "done", "found": found, "deleted": deleted})


OPTIMIZE_NOTE = "prompt-optimize"
MODELS_NOTE = "prompt-models"
PROVIDERS = {"anthropic", "openai", "google", "xai", "cursor"}
KEY_PATTERN = re.compile(r"^[\x21-\x7E]{1,4096}$")
MODEL_PATTERN = re.compile(r"^[A-Za-z0-9._:/-]{1,120}$")


class OptimizeRequest(BaseModel):
    model_config = ConfigDict(extra="ignore")

    ticket: str = Field(min_length=36, max_length=36)
    provider: str = Field(min_length=2, max_length=20)
    model: str = Field(min_length=1, max_length=120)
    key: str = Field(min_length=1, max_length=4096)
    message: str = Field(min_length=1, max_length=200_000)


class ModelsRequest(BaseModel):
    model_config = ConfigDict(extra="ignore")

    ticket: str = Field(min_length=36, max_length=36)
    provider: str = Field(min_length=2, max_length=20)
    key: str = Field(min_length=1, max_length=4096)


def spend_ticket(ticket: str, note: str) -> JSONResponse | None:
    if not TOKEN_PATTERN.match(ticket):
        return JSONResponse({"error": "denied"}, status_code=403)
    settings = Settings.from_env()
    if not settings:
        log.error("optimize: CloudKit is not configured")
        return JSONResponse({"error": "unavailable"}, status_code=503)
    try:
        database = database_factory(settings)
        record = database.lookup(ticket)
        if record is None:
            return JSONResponse({"error": "denied"}, status_code=403)
        state = ticket_state(record, int(time.time() * 1000), note)
        if state == "denied":
            return JSONResponse({"error": "denied"}, status_code=403)
        removed = ticket in database.delete([ticket], missing_ok=False)
        if state != "ok" or not removed:
            return JSONResponse({"error": "denied"}, status_code=403)
    except (CloudKitError, httpx.HTTPError, ValueError):
        log.error("optimize: ticket lookup failed")
        return JSONResponse({"error": "unavailable"}, status_code=503)
    return None


def provider_text(provider: str, payload: dict[str, Any]) -> str:
    if provider == "anthropic":
        blocks = payload.get("content") if isinstance(payload.get("content"), list) else []
        return "".join(block.get("text", "") for block in blocks if isinstance(block, dict) and block.get("type") == "text")
    if provider == "google":
        candidates = payload.get("candidates") if isinstance(payload.get("candidates"), list) else []
        first = candidates[0] if candidates and isinstance(candidates[0], dict) else {}
        content = first.get("content") if isinstance(first.get("content"), dict) else {}
        parts = content.get("parts") if isinstance(content.get("parts"), list) else []
        return "".join(part.get("text", "") for part in parts if isinstance(part, dict))
    if provider == "cursor":
        result = payload.get("result")
        return result if isinstance(result, str) else ""
    output = payload.get("output") if isinstance(payload.get("output"), list) else []
    text = "".join(
        item.get("text", "")
        for block in output if isinstance(block, dict)
        for item in (block.get("content") if isinstance(block.get("content"), list) else [])
        if isinstance(item, dict)
    )
    return text or (payload.get("output_text") if isinstance(payload.get("output_text"), str) else "")


def call_provider(provider: str, model: str, key: str, message: str) -> str:
    headers = {"Content-Type": "application/json"}
    timeout = 120
    if provider == "anthropic":
        url = "https://api.anthropic.com/v1/messages"
        headers.update({"x-api-key": key, "anthropic-version": "2023-06-01"})
        body: dict[str, Any] = {"model": model, "max_tokens": 8192, "messages": [{"role": "user", "content": message}]}
    elif provider == "openai":
        url = "https://api.openai.com/v1/responses"
        headers["Authorization"] = f"Bearer {key}"
        body = {"model": model, "input": message}
    elif provider == "google":
        name = model[7:] if model.startswith("models/") else model
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{name}:generateContent"
        headers["x-goog-api-key"] = key
        body = {"contents": [{"parts": [{"text": message}]}]}
    elif provider == "xai":
        url = "https://api.grok.com/v1/responses"
        headers["Authorization"] = f"Bearer {key}"
        body = {"model": model, "input": message}
    elif provider == "cursor":
        url = "https://api.cursor.com/v1/agents"
        headers["Authorization"] = f"Bearer {key}"
        body = {"prompt": {"text": message}, "mode": "plan", "name": "Dear Optimize"}
        if model != "default":
            body["model"] = {"id": model}
    else:
        raise ValueError("unknown provider")
    with httpx.Client(timeout=timeout) as client:
        response = client.post(url, headers=headers, json=body)
        if response.status_code >= 400:
            raise httpx.HTTPStatusError("provider", request=response.request, response=response)
        payload = response.json()
        if provider != "cursor":
            return provider_text(provider, payload if isinstance(payload, dict) else {})
        agent = payload.get("agent") if isinstance(payload, dict) else None
        run = payload.get("run") if isinstance(payload, dict) else None
        agent_id = agent.get("id") if isinstance(agent, dict) else None
        run_id = (run.get("id") if isinstance(run, dict) else None) or (agent.get("latestRunId") if isinstance(agent, dict) else None)
        if not isinstance(agent_id, str) or not isinstance(run_id, str):
            return ""
        deadline = time.time() + 180
        while time.time() < deadline:
            poll = client.get(f"https://api.cursor.com/v1/agents/{agent_id}/runs/{run_id}", headers={"Authorization": f"Bearer {key}"})
            data = poll.json() if poll.status_code < 400 else {}
            text = provider_text("cursor", data if isinstance(data, dict) else {})
            state = str(data.get("status") or "").upper() if isinstance(data, dict) else ""
            if text and state in {"", "FINISHED", "COMPLETED", "DONE"}:
                return text
            if state in {"FAILED", "CANCELLED", "ERROR"}:
                return ""
            time.sleep(2)
    return ""


def list_provider_models(provider: str, key: str) -> list[str]:
    headers: dict[str, str] = {}
    if provider == "anthropic":
        url = "https://api.anthropic.com/v1/models?limit=50"
        headers = {"x-api-key": key, "anthropic-version": "2023-06-01"}
    elif provider == "openai":
        url = "https://api.openai.com/v1/models"
        headers = {"Authorization": f"Bearer {key}"}
    elif provider == "google":
        url = "https://generativelanguage.googleapis.com/v1beta/models?pageSize=50"
        headers = {"x-goog-api-key": key}
    elif provider == "xai":
        url = "https://api.grok.com/v1/models"
        headers = {"Authorization": f"Bearer {key}"}
    elif provider == "cursor":
        url = "https://api.cursor.com/v1/models"
        token = base64.b64encode(f"{key}:".encode("ascii")).decode("ascii")
        headers = {"Authorization": f"Basic {token}", "Accept": "application/json"}
    else:
        return []
    with httpx.Client(timeout=20) as client:
        response = client.get(url, headers=headers)
        if provider == "cursor" and response.status_code >= 400:
            response = client.get(url, headers={"Authorization": f"Bearer {key}", "Accept": "application/json"})
        if response.status_code >= 400:
            return []
        payload = response.json()
    if not isinstance(payload, dict):
        return []
    if provider == "google":
        rows = payload.get("models") if isinstance(payload.get("models"), list) else []
        ids = []
        for row in rows:
            if not isinstance(row, dict):
                continue
            methods = row.get("supportedGenerationMethods") if isinstance(row.get("supportedGenerationMethods"), list) else []
            name = row.get("name")
            if "generateContent" in methods and isinstance(name, str):
                ids.append(name[7:] if name.startswith("models/") else name)
        return [item for item in ids if "gemini" in item]
    if provider == "cursor":
        rows = payload.get("items") if isinstance(payload.get("items"), list) else []
        return [row.get("id") for row in rows if isinstance(row, dict) and isinstance(row.get("id"), str)]
    rows = payload.get("data") if isinstance(payload.get("data"), list) else []
    ids = [row.get("id") for row in rows if isinstance(row, dict) and isinstance(row.get("id"), str)]
    if provider == "openai":
        ids = [item for item in ids if item.startswith("gpt-")]
    if provider == "xai":
        ids = [item for item in ids if "imagine" not in item]
    return ids


@app.post("/api/prompts/optimize")
def optimize_prompt(request: OptimizeRequest) -> JSONResponse:
    if request.provider not in PROVIDERS or not KEY_PATTERN.match(request.key) or not MODEL_PATTERN.match(request.model):
        return JSONResponse({"error": "invalid"}, status_code=422)
    denied = spend_ticket(request.ticket, OPTIMIZE_NOTE)
    if denied:
        return denied
    try:
        text = call_provider(request.provider, request.model, request.key, request.message).strip()
    except (httpx.HTTPError, ValueError):
        log.error("optimize: provider %s failed", request.provider)
        return JSONResponse({"error": "The model request failed."}, status_code=502)
    if not text:
        return JSONResponse({"error": "The model returned an empty reply."}, status_code=502)
    log.info("optimize: %s replied with %d chars", request.provider, len(text))
    return JSONResponse({"text": text}, headers={"Cache-Control": "no-store"})


@app.post("/api/prompts/models")
def prompt_models(request: ModelsRequest) -> JSONResponse:
    if request.provider not in PROVIDERS or not KEY_PATTERN.match(request.key):
        return JSONResponse({"error": "invalid"}, status_code=422)
    denied = spend_ticket(request.ticket, MODELS_NOTE)
    if denied:
        return denied
    try:
        models = list_provider_models(request.provider, request.key)
    except (httpx.HTTPError, ValueError):
        models = []
    log.info("optimize: listed %d models for %s", len(models), request.provider)
    return JSONResponse({"models": models}, headers={"Cache-Control": "no-store"})

"""One-time shared notes.

A shared note is a `DearShare` record in the container's public CloudKit database,
created by the sharing device. Only its creator may write it, so the viewer cannot
mark it used. This function reads it with a server-to-server key, deletes it, and
only then returns it, so a link opens once. A daily cron deletes links past `expires`.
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
from pydantic import BaseModel, Field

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
            data = {}
        if response.status_code >= 400:
            raise CloudKitError(str(data.get("serverErrorCode") or "HTTP_ERROR"), response.status_code)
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

    def delete(self, record_names: list[str]) -> list[str]:
        """Deletes the records and returns the names CloudKit confirmed."""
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
        if request.token not in database.delete([request.token]):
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
    marker: str | None = None
    try:
        database = database_factory(settings)
        for _ in range(SWEEP_PAGES):
            names, next_marker = database.expired(now_ms, marker)
            found += len(names)
            if names:
                deleted += len(database.delete(names))
            if not next_marker or next_marker == marker:
                break
            marker = next_marker
    except CloudKitError as error:
        log.error("sweep: CloudKit %s (%s) after %d deleted", error.code, error.status, deleted)
        return JSONResponse({"state": "error", "found": found, "deleted": deleted}, status_code=502)
    except (httpx.HTTPError, ValueError) as error:
        log.error("sweep: %s after %d deleted", type(error).__name__, deleted)
        return JSONResponse({"state": "error", "found": found, "deleted": deleted}, status_code=502)
    log.info("sweep: found %d, deleted %d", found, deleted)
    return JSONResponse({"state": "done", "found": found, "deleted": deleted})

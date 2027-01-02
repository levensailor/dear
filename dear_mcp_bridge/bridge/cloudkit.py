"""Spend a short-lived DearShare ticket and return the iCloud user who created it."""
from __future__ import annotations

import base64
import hashlib
import json
import os
import re
import time
from datetime import datetime, timezone
from typing import Any

import httpx
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec

CLOUDKIT_HOST = "https://api.apple-cloudkit.com"
TICKET_NOTE = "plaid-bank"
TICKET_WINDOW_MS = 10 * 60 * 1000
TOKEN_PATTERN = re.compile(r"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
USER_ID = re.compile(r"^[_A-Za-z0-9-]{1,128}$")

# Tests replace this with a function that maps a ticket to a user id.
spend_ticket_override = None


class CloudKitError(Exception):
    def __init__(self, code: str, status: int = 0):
        super().__init__(code)
        self.code = code
        self.status = status


def configured() -> bool:
    return all(os.environ.get(name, "").strip() for name in (
        "CLOUDKIT_CONTAINER", "CLOUDKIT_ENVIRONMENT", "CLOUDKIT_KEY_ID", "CLOUDKIT_PRIVATE_KEY",
    )) and os.environ.get("CLOUDKIT_ENVIRONMENT", "").strip() in ("development", "production")


def iso_date(now: float | None = None) -> str:
    moment = datetime.fromtimestamp(time.time() if now is None else now, timezone.utc)
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def signing_message(date: str, body: bytes, subpath: str) -> bytes:
    digest = base64.b64encode(hashlib.sha256(body).digest()).decode("ascii")
    return f"{date}:{digest}:{subpath}".encode("utf-8")


def sign(private_key: ec.EllipticCurvePrivateKey, date: str, body: bytes, subpath: str) -> str:
    signature = private_key.sign(signing_message(date, body, subpath), ec.ECDSA(hashes.SHA256()))
    return base64.b64encode(signature).decode("ascii")


class PublicDatabase:
    def __init__(self, client: httpx.Client | None = None):
        pem = os.environ.get("CLOUDKIT_PRIVATE_KEY", "").replace("\\n", "\n").strip()
        self.container = os.environ.get("CLOUDKIT_CONTAINER", "").strip()
        self.environment = os.environ.get("CLOUDKIT_ENVIRONMENT", "").strip()
        self.key_id = os.environ.get("CLOUDKIT_KEY_ID", "").strip()
        self.key = serialization.load_pem_private_key(pem.encode("utf-8"), password=None)
        if not isinstance(self.key, ec.EllipticCurvePrivateKey):
            raise ValueError("CLOUDKIT_PRIVATE_KEY must be an EC private key")
        self.client = client or httpx.Client(base_url=CLOUDKIT_HOST, timeout=15)

    def post(self, operation: str, payload: dict[str, Any]) -> dict[str, Any]:
        subpath = f"/database/1/{self.container}/{self.environment}/public/{operation}"
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        date = iso_date()
        headers = {
            "Content-Type": "application/json",
            "X-Apple-CloudKit-Request-KeyID": self.key_id,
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
            raise CloudKitError(str(code))
        return record

    def delete(self, record_name: str) -> bool:
        data = self.post("records/modify", {
            "operations": [{"operationType": "forceDelete", "record": {"recordName": record_name}}],
            "atomic": False,
        })
        for result in data.get("records") or []:
            if result.get("recordName") == record_name and not result.get("serverErrorCode"):
                return True
        return False


def field(record: dict[str, Any], name: str) -> Any:
    return ((record.get("fields") or {}).get(name) or {}).get("value")


def ticket_state(record: dict[str, Any], now_ms: int) -> str:
    if field(record, "note") != TICKET_NOTE:
        return "denied"
    expires = field(record, "expires")
    if not isinstance(expires, (int, float)) or expires <= now_ms:
        return "expired"
    if expires > now_ms + TICKET_WINDOW_MS:
        return "denied"
    return "ok"


def creator(record: dict[str, Any]) -> str:
    created = record.get("created") if isinstance(record.get("created"), dict) else {}
    user = str(created.get("userRecordName") or "")
    return user if USER_ID.fullmatch(user) else ""


def spend_ticket(ticket: str) -> str:
    """Deletes a valid ticket and returns the CloudKit user who created it."""
    if spend_ticket_override is not None:
        return spend_ticket_override(ticket)
    if not TOKEN_PATTERN.fullmatch(ticket) or not configured():
        return ""
    database = PublicDatabase()
    record = database.lookup(ticket)
    if record is None:
        return ""
    state = ticket_state(record, int(time.time() * 1000))
    user = creator(record)
    removed = database.delete(ticket)
    if state != "ok" or not user or not removed:
        return ""
    return user

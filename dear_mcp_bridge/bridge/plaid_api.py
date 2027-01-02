"""Plaid HTTP. Secrets stay in the process environment and are never logged."""
from __future__ import annotations

import os
from typing import Any

import httpx

TIMEOUT = 30


class PlaidError(Exception):
    def __init__(self, code: str, status: int = 0):
        super().__init__(code)
        self.code = code
        self.status = status


def configured() -> bool:
    return len(os.environ.get("PLAID_CLIENT_ID", "").strip()) >= 8 and len(os.environ.get("PLAID_SECRET", "").strip()) >= 8


def host() -> str:
    env = os.environ.get("PLAID_ENV", "sandbox").strip().lower()
    if env == "production":
        return "https://production.plaid.com"
    return "https://sandbox.plaid.com"


def webhook_url() -> str:
    return os.environ.get("PLAID_WEBHOOK_URL", "").strip()


# Tests replace this.
call_override = None


def call(path: str, payload: dict[str, Any]) -> dict[str, Any]:
    if call_override is not None:
        return call_override(path, payload)
    if not configured():
        raise PlaidError("not_configured")
    body = {
        "client_id": os.environ["PLAID_CLIENT_ID"].strip(),
        "secret": os.environ["PLAID_SECRET"].strip(),
        **payload,
    }
    try:
        response = httpx.post(host() + path, json=body, timeout=TIMEOUT)
    except httpx.HTTPError as error:
        raise PlaidError("network") from error
    try:
        data = response.json()
    except ValueError as error:
        raise PlaidError("invalid_response", response.status_code) from error
    if response.status_code >= 400 or not isinstance(data, dict):
        code = str(data.get("error_code") or "plaid_error") if isinstance(data, dict) else "plaid_error"
        raise PlaidError(code, response.status_code)
    return data

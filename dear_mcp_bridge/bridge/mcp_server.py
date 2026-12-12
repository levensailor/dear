"""ChatGPT-facing MCP endpoint. OAuth is required in production.

A separate optional bearer, MCP_BEARER_TOKEN, is for Cursor or Claude on a machine
you control. Leave it unset on Vercel.
"""
from __future__ import annotations

import contextvars
import hmac
import os
from urllib.parse import urlsplit

from mcp.server.fastmcp import FastMCP
from mcp.server.transport_security import TransportSecuritySettings

from . import oauth, store


def _security() -> TransportSecuritySettings:
    parts = urlsplit(oauth.issuer())
    host = parts.hostname or "127.0.0.1"
    origin = f"{parts.scheme}://{host}"
    return TransportSecuritySettings(
        enable_dns_rebinding_protection=True,
        allowed_hosts=["127.0.0.1:*", "localhost:*", "[::1]:*", host, f"{host}:*"],
        allowed_origins=[
            "http://127.0.0.1:*", "http://localhost:*", "http://[::1]:*",
            origin, f"{origin}:*", "https://chatgpt.com",
        ],
    )


# host 0.0.0.0 avoids FastMCP's localhost-only default, which would reject the Vercel hostname.
mcp = FastMCP("Dear Bills Bridge", stateless_http=True, json_response=True,
              host="0.0.0.0", transport_security=_security())
current: contextvars.ContextVar[oauth.Principal | None] = contextvars.ContextVar("dear_principal", default=None)


def dev_bearer() -> str:
    return os.environ.get("MCP_BEARER_TOKEN", "")


def principal_from_header(authorization: str) -> oauth.Principal | None:
    scheme, _, token = authorization.partition(" ")
    if scheme.lower() != "bearer" or not token:
        return None
    configured = dev_bearer()
    if len(configured) >= 32 and hmac.compare_digest(token, configured):
        return oauth.Principal(store.OWNER, {"bills:read", "bills:write"}, oauth.issuer())
    return oauth.principal_for_access_token(token)


def _require(scope: str) -> oauth.Principal | None:
    principal = current.get()
    if principal is None or scope not in principal.scopes:
        return None
    return principal


@mcp.tool()
def upsert_monthly_bill(period: str, category: str, amount: str,
                        provider: str, quality: str = "observed",
                        source: str = "bank_transaction") -> dict:
    """Save ONE category's total payment for a completed calendar month.
    Call only after the user has authorized saving to Dear. Use only source
    transactions actually observed; set quality=estimate for approximations.
    This writes the Dear bridge, not CloudKit.
    Do not include account numbers or transaction-level private details.
    """
    principal = _require("bills:write")
    if principal is None:
        return {"ok": False, "error": "insufficient_scope"}
    try:
        return {"ok": True, "bill": store.save_bill(
            period=period, category=category, amount=amount, provider=provider,
            quality=quality, source=source, user_id=principal.user_id)}
    except ValueError as error:
        return {"ok": False, "error": str(error)}


@mcp.tool()
def get_monthly_bills(period: str | None = None) -> dict:
    """Read previous bill snapshots for the authenticated owner. Omit period for the latest by category."""
    principal = _require("bills:read")
    if principal is None:
        return {"ok": False, "error": "insufficient_scope"}
    try:
        return store.get_bills(period, user_id=principal.user_id)
    except ValueError as error:
        return {"ok": False, "error": str(error)}

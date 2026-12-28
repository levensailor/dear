"""OAuth 2.1 authorization server for the single Dear owner.

PKCE S256, token generation, and code-challenge checks come from Authlib.
ChatGPT is the intended client. A separate read token, not these tokens, feeds Dear.
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
from datetime import datetime, timedelta, timezone
from typing import Any
from urllib.parse import urlsplit

from authlib.common.security import generate_token
from authlib.oauth2.rfc7636.challenge import create_s256_code_challenge

from . import store

SCOPES = ("bills:read", "bills:write")
EXACT_REDIRECT = "https://chatgpt.com/connector_platform_oauth_redirect"
REDIRECT_PREFIX = "https://chatgpt.com/connector/oauth/"
CODE_TTL = timedelta(minutes=10)
ACCESS_TTL = timedelta(hours=1)
REFRESH_TTL = timedelta(days=30)


def issuer() -> str:
    return os.environ.get("PUBLIC_ISSUER_URL", "http://127.0.0.1:8000").rstrip("/")


def owner_secret() -> str:
    return os.environ.get("BRIDGE_OWNER_SECRET", "")


def resource_metadata() -> dict[str, Any]:
    base = issuer()
    return {
        "resource": base,
        "authorization_servers": [base],
        "scopes_supported": list(SCOPES),
        "resource_documentation": f"{base}/",
        "bearer_methods_supported": ["header"],
    }


def authorization_server_metadata() -> dict[str, Any]:
    base = issuer()
    return {
        "issuer": base,
        "authorization_endpoint": f"{base}/oauth/authorize",
        "token_endpoint": f"{base}/oauth/token",
        "registration_endpoint": f"{base}/oauth/register",
        "response_types_supported": ["code"],
        "grant_types_supported": ["authorization_code", "refresh_token"],
        "code_challenge_methods_supported": ["S256"],
        "token_endpoint_auth_methods_supported": ["none", "client_secret_post", "client_secret_basic"],
        "scopes_supported": list(SCOPES),
        "authorization_response_iss_parameter_supported": True,
    }


def www_authenticate() -> str:
    metadata = f'{issuer()}/.well-known/oauth-protected-resource'
    return f'Bearer resource_metadata="{metadata}", scope="{" ".join(SCOPES)}"'


def redirect_allowed(uri: str) -> bool:
    if not uri or any(char in uri for char in ("\n", "\r", " ")):
        return False
    if uri == EXACT_REDIRECT:
        return True
    parts = urlsplit(uri)
    if parts.scheme != "https" or parts.hostname != "chatgpt.com" or parts.username or parts.password:
        return False
    return uri.startswith(REDIRECT_PREFIX)


def parse_scopes(value: str | None, *, default: str = "bills:read bills:write") -> str:
    raw = (value or default).split()
    if not raw or any(item not in SCOPES for item in raw):
        raise ValueError("unknown scope")
    return " ".join(dict.fromkeys(raw))


def _hash(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _stamp(moment: datetime) -> str:
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def _expired(stamp: str) -> bool:
    try:
        moment = datetime.strptime(stamp, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError:
        return True
    return moment <= _now()


def register_client(*, redirect_uris: list[str], auth_method: str, client_name: str, scope: str) -> dict[str, Any]:
    if auth_method not in {"none", "client_secret_post", "client_secret_basic"}:
        raise ValueError("unsupported token endpoint auth method")
    if not redirect_uris or any(not redirect_allowed(uri) for uri in redirect_uris):
        raise ValueError("redirect_uri is not allowed")
    allowed = parse_scopes(scope)
    try:
        for value in [*redirect_uris, client_name]:
            value.encode("utf-8")
    except UnicodeEncodeError as error:
        raise ValueError("invalid client metadata") from error
    client_id = generate_token(24)
    secret = generate_token(48) if auth_method != "none" else None
    with store.open_db() as db:
        db.execute("""INSERT INTO oauth_clients
            (client_id, secret_hash, redirect_uris, auth_method, client_name, scope, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)""",
                   (client_id, _hash(secret) if secret else None, json.dumps(redirect_uris),
                    auth_method, client_name[:100] or "ChatGPT", allowed, _stamp(_now())))
    body: dict[str, Any] = {
        "client_id": client_id,
        "redirect_uris": redirect_uris,
        "grant_types": ["authorization_code", "refresh_token"],
        "response_types": ["code"],
        "token_endpoint_auth_method": auth_method,
        "scope": allowed,
        "client_name": client_name[:100] or "ChatGPT",
    }
    if secret:
        body["client_secret"] = secret
    return body


def client_row(client_id: str) -> dict[str, Any] | None:
    with store.open_db() as db:
        return db.fetchone("SELECT * FROM oauth_clients WHERE client_id=?", (client_id,))


def client_redirects(row: dict[str, Any]) -> list[str]:
    value = json.loads(row["redirect_uris"])
    return value if isinstance(value, list) else []


def authenticate_client(client_id: str, secret: str | None) -> dict[str, Any]:
    row = client_row(client_id)
    if row is None:
        raise ValueError("unknown client")
    if row["auth_method"] == "none":
        return row
    if not secret or not row["secret_hash"] or not hmac.compare_digest(_hash(secret), row["secret_hash"]):
        raise ValueError("invalid client")
    return row


def same_secret(presented: str, expected: str) -> bool:
    """Constant-time compare. `compare_digest` raises on non-ASCII `str`, so compare UTF-8 bytes."""
    return hmac.compare_digest(presented.encode("utf-8"), expected.encode("utf-8"))


def password_matches(presented: str) -> bool:
    expected = owner_secret()
    if len(expected) < 16 or not presented:
        return False
    return same_secret(presented, expected)


def issue_code(*, client_id: str, redirect_uri: str, scope: str, resource: str, challenge: str) -> str:
    if resource != issuer():
        raise ValueError("resource does not match this server")
    code = generate_token(48)
    with store.open_db() as db:
        db.execute("""INSERT INTO oauth_codes
            (code_hash, client_id, user_id, redirect_uri, scope, resource, code_challenge, expires_at, used)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)""",
                   (_hash(code), client_id, store.OWNER, redirect_uri, scope, resource, challenge,
                    _stamp(_now() + CODE_TTL)))
    return code


def _issue_pair(client_id: str, scope: str, resource: str, family: str | None = None) -> dict[str, Any]:
    access = generate_token(48)
    refresh = generate_token(48)
    family_id = family or generate_token(16)
    now = _now()
    with store.open_db() as db:
        db.execute("""INSERT INTO oauth_tokens
            (token_hash, kind, client_id, user_id, scope, resource, expires_at, family, rotated)
            VALUES (?, 'access', ?, ?, ?, ?, ?, ?, 0)""",
                   (_hash(access), client_id, store.OWNER, scope, resource, _stamp(now + ACCESS_TTL), family_id))
        db.execute("""INSERT INTO oauth_tokens
            (token_hash, kind, client_id, user_id, scope, resource, expires_at, family, rotated)
            VALUES (?, 'refresh', ?, ?, ?, ?, ?, ?, 0)""",
                   (_hash(refresh), client_id, store.OWNER, scope, resource, _stamp(now + REFRESH_TTL), family_id))
    return {
        "access_token": access,
        "token_type": "Bearer",
        "expires_in": int(ACCESS_TTL.total_seconds()),
        "refresh_token": refresh,
        "scope": scope,
    }


def exchange_code(*, client_id: str, code: str, redirect_uri: str, verifier: str, resource: str) -> dict[str, Any]:
    if not verifier or len(verifier) < 43 or len(verifier) > 128:
        raise ValueError("invalid code_verifier")
    with store.open_db() as db:
        row = db.fetchone("SELECT * FROM oauth_codes WHERE code_hash=?", (_hash(code),))
        if row is None or row["used"] or _expired(row["expires_at"]):
            raise ValueError("invalid code")
        if row["client_id"] != client_id or row["redirect_uri"] != redirect_uri or row["resource"] != resource:
            raise ValueError("invalid code")
        if create_s256_code_challenge(verifier) != row["code_challenge"]:
            raise ValueError("invalid code_verifier")
        claimed = db.execute("UPDATE oauth_codes SET used=1 WHERE code_hash=? AND used=0", (_hash(code),))
        if claimed.rowcount != 1:
            raise ValueError("invalid code")
        scope = row["scope"]
    return _issue_pair(client_id, scope, resource)


def exchange_refresh(*, client_id: str, refresh_token: str, resource: str) -> dict[str, Any]:
    digest = _hash(refresh_token)
    revoked = False
    with store.open_db() as db:
        row = db.fetchone("SELECT * FROM oauth_tokens WHERE token_hash=? AND kind='refresh'", (digest,))
        if row is None or row["client_id"] != client_id or row["resource"] != resource:
            raise ValueError("invalid refresh token")
        if row["rotated"] or _expired(row["expires_at"]):
            # A raise inside this block rolls back, so the family revocation must commit first.
            db.execute("UPDATE oauth_tokens SET rotated=1 WHERE family=?", (row["family"],))
            revoked = True
        else:
            claimed = db.execute("UPDATE oauth_tokens SET rotated=1 WHERE token_hash=? AND rotated=0", (digest,))
            if claimed.rowcount != 1:
                raise ValueError("invalid refresh token")
        scope = row["scope"]
        family = row["family"]
    if revoked:
        raise ValueError("invalid refresh token")
    return _issue_pair(client_id, scope, resource, family)


class Principal:
    def __init__(self, user_id: str, scopes: set[str], resource: str) -> None:
        self.user_id = user_id
        self.scopes = scopes
        self.resource = resource


def principal_for_access_token(token: str) -> Principal | None:
    if not token:
        return None
    with store.open_db() as db:
        row = db.fetchone("SELECT * FROM oauth_tokens WHERE token_hash=? AND kind='access'", (_hash(token),))
    if row is None or row["rotated"] or _expired(row["expires_at"]):
        return None
    if row["resource"] != issuer():
        return None
    return Principal(row["user_id"], set(row["scope"].split()), row["resource"])

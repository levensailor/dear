"""One ASGI app for Vercel: OAuth, the MCP endpoint, and Dear's read feed."""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
import time
from contextlib import asynccontextmanager
from html import escape
from urllib.parse import urlencode

from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse, RedirectResponse, Response
from starlette.routing import Mount, Route

from . import cloudkit, gmail_api, log as bill_log, mailstore, oauth, plaid_api, plaid_sync, plaid_webhook, plaidstore, scan, store
from .mcp_server import current, mcp, principal_from_header

store.configure_from_env()
bill_log.configure()

DEFAULT_ALLOWED_ORIGINS = "https://my.dearnotes.app,https://dearnotes.app,http://localhost:5173,http://127.0.0.1:5173"
ALLOWED_ORIGINS = {
    origin.strip().rstrip("/")
    for origin in os.environ.get("ALLOWED_ORIGINS", DEFAULT_ALLOWED_ORIGINS).split(",")
    if origin.strip()
}

def read_token() -> str:
    return os.environ.get("DEAR_READ_TOKEN", "")


def _cors(origin: str) -> dict[str, str]:
    if origin not in ALLOWED_ORIGINS:
        return {}
    return {
        "Access-Control-Allow-Origin": origin,
        "Access-Control-Allow-Headers": "Authorization, Content-Type",
        "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
        "Vary": "Origin",
    }


def _json(status: int, body: dict, extra_headers: dict[str, str] | None = None) -> JSONResponse:
    headers = {"Cache-Control": "no-store"}
    if extra_headers:
        headers.update(extra_headers)
    return JSONResponse(body, status_code=status, headers=headers)


def _bearer_ok(presented: str, token: str) -> bool:
    if len(token) < 16:
        return False
    expected = "Bearer " + token
    if len(presented) != len(expected):
        return False
    return oauth.same_secret(presented, expected)


def _read_ok(request: Request) -> bool:
    presented = request.headers.get("authorization", "")
    if _bearer_ok(presented, read_token()):
        return True
    return _bearer_ok(presented, os.environ.get("CRON_SECRET", ""))


async def protected_resource(_: Request) -> JSONResponse:
    return _json(200, oauth.resource_metadata())


async def authorization_metadata(_: Request) -> JSONResponse:
    return _json(200, oauth.authorization_server_metadata())


def _oauth_params(values: dict[str, str]) -> dict[str, str]:
    keys = ("response_type", "client_id", "redirect_uri", "scope", "state",
            "code_challenge", "code_challenge_method", "resource")
    return {key: values.get(key, "") for key in keys}


def _check_authorize(params: dict[str, str]) -> tuple[dict | None, str | None]:
    row = oauth.client_row(params["client_id"]) if params["client_id"] else None
    if row is None:
        return None, "unknown client"
    if params["response_type"] != "code":
        return row, "unsupported response_type"
    if params["redirect_uri"] not in oauth.client_redirects(row):
        return None, "redirect_uri is not registered"
    if not oauth.redirect_allowed(params["redirect_uri"]):
        return None, "redirect_uri is not allowed"
    if params["code_challenge_method"] != "S256" or not params["code_challenge"]:
        return row, "PKCE S256 is required"
    if params["resource"] != oauth.issuer():
        return row, "resource does not match this server"
    try:
        oauth.parse_scopes(params["scope"] or row["scope"])
    except ValueError as error:
        return row, str(error)
    requested = set((params["scope"] or row["scope"]).split())
    if not requested <= set(row["scope"].split()):
        return row, "unknown scope"
    return row, None


def _redirect_error(params: dict[str, str], message: str) -> RedirectResponse:
    query = {"error": "invalid_request", "error_description": message, "iss": oauth.issuer()}
    if params.get("state"):
        query["state"] = params["state"]
    return RedirectResponse(f"{params['redirect_uri']}?{urlencode(query)}", status_code=302)


def _consent_page(params: dict[str, str], message: str = "") -> HTMLResponse:
    hidden = "".join(
        f'<input type="hidden" name="{escape(key)}" value="{escape(value)}" />'
        for key, value in params.items()
    )
    notice = f"<p>{escape(message)}</p>" if message else ""
    html = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Dear bills</title></head>
<body>
<h1>Allow Dear bills</h1>
<p>This lets ChatGPT save monthly bill totals for the Dear owner. It does not receive bank logins or iCloud credentials.</p>
{notice}
<form method="post" action="/oauth/authorize">
{hidden}
<label>Owner password <input type="password" name="password" autocomplete="current-password" required /></label>
<button type="submit">Allow</button>
</form>
</body></html>"""
    return HTMLResponse(html, headers={"Cache-Control": "no-store"})


async def authorize(request: Request) -> Response:
    if len(oauth.owner_secret()) < 16:
        return _json(503, {"error": "owner sign-in is not configured"})
    if request.method == "GET":
        values = dict(request.query_params)
        password = ""
    else:
        form = await request.form()
        values = {key: str(form.get(key) or "") for key in (
            "response_type", "client_id", "redirect_uri", "scope", "state",
            "code_challenge", "code_challenge_method", "resource", "password")}
        password = values.pop("password", "")
    params = _oauth_params(values)
    row, problem = _check_authorize(params)
    if row is None:
        return _json(400, {"error": problem or "invalid_request"})
    if problem:
        return _redirect_error(params, problem)
    if request.method == "GET" or not oauth.password_matches(password):
        notice = "" if request.method == "GET" else "That password is not right."
        return _consent_page(params, notice)
    scope = params["scope"] or row["scope"]
    try:
        code = oauth.issue_code(
            client_id=params["client_id"], redirect_uri=params["redirect_uri"],
            scope=scope, resource=params["resource"], challenge=params["code_challenge"])
    except ValueError as error:
        return _redirect_error(params, str(error))
    query = {"code": code, "iss": oauth.issuer()}
    if params["state"]:
        query["state"] = params["state"]
    return RedirectResponse(f"{params['redirect_uri']}?{urlencode(query)}", status_code=302)


def _basic_client(header: str) -> tuple[str, str] | None:
    scheme, _, encoded = header.partition(" ")
    if scheme.lower() != "basic" or not encoded:
        return None
    try:
        decoded = base64.b64decode(encoded).decode("utf-8")
    except (ValueError, UnicodeError):
        return None
    client_id, sep, secret = decoded.partition(":")
    if not sep:
        return None
    return client_id, secret


async def token(request: Request) -> JSONResponse:
    form = await request.form()
    values = {key: str(form.get(key) or "") for key in form.keys()}
    client_id = values.get("client_id", "")
    secret = values.get("client_secret") or None
    basic = _basic_client(request.headers.get("authorization", ""))
    if basic:
        client_id = client_id or basic[0]
        secret = secret or basic[1]
    try:
        row = oauth.authenticate_client(client_id, secret)
        resource = values.get("resource") or oauth.issuer()
        if resource != oauth.issuer():
            raise ValueError("resource does not match this server")
        if values.get("grant_type") == "authorization_code":
            body = oauth.exchange_code(
                client_id=row["client_id"], code=values.get("code", ""),
                redirect_uri=values.get("redirect_uri", ""), verifier=values.get("code_verifier", ""),
                resource=resource)
        elif values.get("grant_type") == "refresh_token":
            body = oauth.exchange_refresh(
                client_id=row["client_id"], refresh_token=values.get("refresh_token", ""), resource=resource)
        else:
            raise ValueError("unsupported grant_type")
    except ValueError as error:
        return _json(400, {"error": "invalid_grant", "error_description": str(error)})
    return _json(200, body)


async def register(request: Request) -> JSONResponse:
    try:
        payload = await request.json()
    except (ValueError, RecursionError):
        return _json(400, {"error": "invalid_client_metadata"})
    if not isinstance(payload, dict):
        return _json(400, {"error": "invalid_client_metadata"})
    redirects = payload.get("redirect_uris")
    if not isinstance(redirects, list) or not all(isinstance(item, str) for item in redirects):
        return _json(400, {"error": "invalid_client_metadata"})
    try:
        body = oauth.register_client(
            redirect_uris=redirects,
            auth_method=str(payload.get("token_endpoint_auth_method") or "none"),
            client_name=str(payload.get("client_name") or "ChatGPT"),
            scope=str(payload.get("scope") or "bills:read bills:write"))
    except ValueError as error:
        return _json(400, {"error": "invalid_client_metadata", "error_description": str(error)})
    return _json(201, body)


async def bills(request: Request) -> JSONResponse:
    token = read_token()
    origin = request.headers.get("origin", "")
    if len(token) < 32:
        return _json(503, {"error": "read feed is not configured"}, _cors(origin))
    presented = request.headers.get("authorization", "")
    if not oauth.same_secret(presented, "Bearer " + token):
        return _json(401, {"error": "unauthorized"}, _cors(origin))
    period = request.query_params.get("period")
    try:
        return _json(200, store.get_bills(period, user_id=store.OWNER), _cors(origin))
    except ValueError as error:
        return _json(400, {"error": str(error)}, _cors(origin))


def _start_signature(exp: str) -> str:
    return hmac.new(read_token().encode("utf-8"), exp.encode("utf-8"), hashlib.sha256).hexdigest()


def _start_ok(exp: str, sig: str) -> bool:
    if len(read_token()) < 32 or not exp.isdigit() or len(sig) != 64:
        return False
    try:
        when = int(exp)
    except ValueError:
        return False
    now = int(time.time())
    if when < now - 30 or when > now + 660:
        return False
    return oauth.same_secret(_start_signature(exp), sig)


def _page(title: str, message: str, status: int = 200) -> HTMLResponse:
    html = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>{escape(title)}</title></head>
<body><h1>{escape(title)}</h1><p>{escape(message)}</p></body></html>"""
    return HTMLResponse(html, status_code=status, headers={"Cache-Control": "no-store"})


async def gmail_start(request: Request) -> Response:
    exp = request.query_params.get("exp", "")
    sig = request.query_params.get("sig", "")
    if not _start_ok(exp, sig):
        return _page("Connect Gmail", "Open Connect Gmail from Dear settings.", 401)
    if not gmail_api.client_id() or not gmail_api.client_secret():
        return _page("Connect Gmail", "Gmail is not configured on the bill service.", 503)
    state = secrets.token_urlsafe(32)
    mailstore.put_state(state)
    query = urlencode({
        "client_id": gmail_api.client_id(),
        "redirect_uri": gmail_api.redirect_uri(oauth.issuer()),
        "response_type": "code",
        "scope": gmail_api.SCOPE,
        "access_type": "offline",
        "prompt": "consent",
        "state": state,
    })
    return RedirectResponse(f"{gmail_api.AUTH_URL}?{query}", status_code=302)


async def gmail_callback(request: Request) -> HTMLResponse:
    if request.query_params.get("error") or not mailstore.take_state(request.query_params.get("state", "")):
        return _page("Gmail", "Gmail did not connect.", 400)
    try:
        refresh, email = gmail_api.exchange(request.query_params.get("code", ""), oauth.issuer())
        mailstore.save_connection(refresh, email)
    except (gmail_api.ScanError, ValueError, RuntimeError):
        bill_log.log.info("gmail connect failed")
        return _page("Gmail", "Gmail did not connect.", 400)
    return _page("Gmail", "Gmail is connected. You can close this window.")


async def gmail_status(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    if len(read_token()) < 32:
        return _json(503, {"error": "read feed is not configured"}, _cors(origin))
    if not _read_ok(request):
        return _json(401, {"error": "unauthorized"}, _cors(origin))
    return _json(200, mailstore.status(), _cors(origin))


async def register_accounts(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    if len(read_token()) < 32:
        return _json(503, {"error": "read feed is not configured"}, _cors(origin))
    if not _read_ok(request):
        return _json(401, {"error": "unauthorized"}, _cors(origin))
    raw = await request.body()
    if len(raw) > 64_000:
        return _json(400, {"error": "invalid accounts"}, _cors(origin))
    try:
        payload = json.loads(raw)
        rows = payload.get("accounts") if isinstance(payload, dict) else None
        if not isinstance(rows, list):
            raise ValueError("invalid accounts")
        count = mailstore.replace_accounts(rows)
    except (ValueError, RecursionError):
        bill_log.log.info("accounts rejected")
        return _json(400, {"error": "invalid accounts"}, _cors(origin))
    return _json(200, {"ok": True, "accounts": count}, _cors(origin))


async def scan_flag(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    if len(read_token()) < 32:
        return _json(503, {"error": "read feed is not configured"}, _cors(origin))
    if not _read_ok(request):
        return _json(401, {"error": "unauthorized"}, _cors(origin))
    try:
        payload = await request.json()
        if not isinstance(payload, dict) or not isinstance(payload.get("enabled"), bool):
            raise ValueError("invalid scan")
        mailstore.set_enabled(payload["enabled"])
    except (ValueError, RecursionError):
        return _json(400, {"error": "invalid scan"}, _cors(origin))
    return _json(200, mailstore.status(), _cors(origin))


async def bill_history(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    if len(read_token()) < 32:
        return _json(503, {"error": "read feed is not configured"}, _cors(origin))
    if not _read_ok(request):
        return _json(401, {"error": "unauthorized"}, _cors(origin))
    return _json(200, mailstore.history(), _cors(origin))


async def _plaid_user(request: Request) -> tuple[str, dict, JSONResponse | None]:
    origin = request.headers.get("origin", "")
    cors = _cors(origin)
    if len(read_token()) < 32:
        return "", {}, _json(503, {"error": "read feed is not configured"}, cors)
    if not _read_ok(request):
        return "", {}, _json(401, {"error": "unauthorized"}, cors)
    if not plaid_api.configured():
        return "", {}, _json(503, {"error": "plaid is not configured"}, cors)
    raw = await request.body()
    if len(raw) > 64_000:
        return "", {}, _json(400, {"error": "invalid request"}, cors)
    try:
        payload = json.loads(raw) if raw else {}
    except ValueError:
        return "", {}, _json(400, {"error": "invalid request"}, cors)
    if not isinstance(payload, dict):
        return "", {}, _json(400, {"error": "invalid request"}, cors)
    ticket = str(payload.get("ticket") or "")
    user_id = cloudkit.spend_ticket(ticket)
    if not user_id:
        return "", {}, _json(403, {"error": "denied"}, cors)
    return user_id, payload, None


async def plaid_link_token(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    user_id, payload, denied = await _plaid_user(request)
    if denied:
        return denied
    platform = str(payload.get("platform") or "web")
    if platform not in {"web", "native"}:
        return _json(400, {"error": "invalid request"}, _cors(origin))
    try:
        created = plaid_sync.create_link_token(user_id, platform, str(payload.get("item_id") or ""))
    except (ValueError, plaid_api.PlaidError):
        bill_log.log.info("plaid link token failed")
        return _json(502, {"error": "link_failed"}, _cors(origin))
    return _json(200, created, _cors(origin))


async def plaid_exchange(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    user_id, payload, denied = await _plaid_user(request)
    if denied:
        return denied
    public = str(payload.get("public_token") or "")
    if len(public) < 8:
        return _json(400, {"error": "invalid request"}, _cors(origin))
    try:
        item_id = plaid_sync.exchange(
            user_id, public,
            str(payload.get("institution_id") or ""),
            str(payload.get("institution_name") or ""),
        )
    except plaid_api.PlaidError:
        bill_log.log.info("plaid exchange failed")
        return _json(502, {"error": "exchange_failed"}, _cors(origin))
    return _json(200, {"ok": True, "item_id": item_id}, _cors(origin))


async def plaid_complete(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    user_id, payload, denied = await _plaid_user(request)
    if denied:
        return denied
    link_token = str(payload.get("link_token") or "")
    if len(link_token) < 8:
        return _json(400, {"error": "invalid request"}, _cors(origin))
    try:
        item_id = plaid_sync.complete_link(user_id, link_token)
    except (ValueError, plaid_api.PlaidError):
        bill_log.log.info("plaid complete failed")
        return _json(502, {"error": "complete_failed"}, _cors(origin))
    return _json(200, {"ok": True, "item_id": item_id}, _cors(origin))


async def plaid_snapshot(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    user_id, payload, denied = await _plaid_user(request)
    if denied:
        return denied
    try:
        tiles = plaidstore.clean_tiles(payload.get("accounts") or [])
    except ValueError:
        return _json(400, {"error": "invalid accounts"}, _cors(origin))
    if payload.get("sync"):
        plaid_sync.sync_user(user_id)
    return _json(200, plaidstore.snapshot(user_id, tiles), _cors(origin))


async def plaid_hide_account(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    user_id, payload, denied = await _plaid_user(request)
    if denied:
        return denied
    account_id = str(payload.get("account_id") or "")
    try:
        plaid_sync.hide_account(user_id, account_id)
    except ValueError:
        return _json(400, {"error": "unknown account"}, _cors(origin))
    return _json(200, {"ok": True}, _cors(origin))


async def plaid_unlink(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    user_id, payload, denied = await _plaid_user(request)
    if denied:
        return denied
    item_id = str(payload.get("item_id") or "")
    try:
        plaid_sync.unlink(user_id, item_id)
    except ValueError:
        return _json(400, {"error": "unknown item"}, _cors(origin))
    return _json(200, {"ok": True}, _cors(origin))


async def plaid_webhook_route(request: Request) -> JSONResponse:
    raw = await request.body()
    header = request.headers.get("plaid-verification", "")
    if not plaid_webhook.verify(raw, header):
        return _json(401, {"error": "unauthorized"})
    try:
        payload = json.loads(raw)
    except ValueError:
        return _json(400, {"error": "invalid request"})
    if not isinstance(payload, dict):
        return _json(400, {"error": "invalid request"})
    try:
        plaid_sync.handle_webhook(payload)
    except (ValueError, plaid_api.PlaidError):
        bill_log.log.info("plaid webhook failed")
    return _json(200, {"ok": True})


async def plaid_cron(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    if len(os.environ.get("CRON_SECRET", "")) < 16 and len(read_token()) < 32:
        return _json(503, {"error": "read feed is not configured"}, _cors(origin))
    if not _read_ok(request):
        return _json(401, {"error": "unauthorized"}, _cors(origin))
    if not plaid_api.configured():
        return _json(200, {"synced": 0}, _cors(origin))
    return _json(200, {"synced": plaid_sync.sync_all()}, _cors(origin))


async def gmail_scan(request: Request) -> JSONResponse:
    origin = request.headers.get("origin", "")
    if len(read_token()) < 32 and len(os.environ.get("CRON_SECRET", "")) < 16:
        return _json(503, {"error": "read feed is not configured"}, _cors(origin))
    if not _read_ok(request):
        return _json(401, {"error": "unauthorized"}, _cors(origin))
    try:
        return _json(200, scan.execute(force=request.query_params.get("now") == "1"), _cors(origin))
    except gmail_api.ScanError:
        bill_log.log.info("scan failed")
        return _json(502, {"error": "scan_failed"}, _cors(origin))


class CORSGuard:
    """Answers browser preflight and echoes a known Dear origin. Native apps send no origin."""

    def __init__(self, app) -> None:
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        if scope.get("method") == "OPTIONS":
            origin = ""
            for key, value in scope.get("headers") or []:
                if key == b"origin":
                    origin = value.decode("latin-1")
            headers = [(b"cache-control", b"no-store")]
            extra = _cors(origin)
            for name, header in extra.items():
                headers.append((name.lower().encode(), header.encode()))
            await send({"type": "http.response.start", "status": 204, "headers": headers})
            await send({"type": "http.response.body", "body": b""})
            return
        await self.app(scope, receive, send)


class MCPGuard:
    """Require an OAuth access token, or the optional dev bearer, before MCP."""

    def __init__(self, app) -> None:
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        path = scope.get("path", "")
        if not path.startswith("/mcp"):
            await self.app(scope, receive, send)
            return
        headers = {key.lower(): value for key, value in scope.get("headers", [])}
        authorization = headers.get(b"authorization", b"").decode("utf-8", errors="replace")
        principal = principal_from_header(authorization)
        if principal is None:
            body = b'{"error":"unauthorized"}'
            await send({"type": "http.response.start", "status": 401, "headers": [
                (b"content-type", b"application/json"),
                (b"cache-control", b"no-store"),
                (b"www-authenticate", oauth.www_authenticate().encode()),
                (b"content-length", str(len(body)).encode()),
            ]})
            await send({"type": "http.response.body", "body": body})
            return
        token = current.set(principal)
        try:
            await self.app(scope, receive, send)
        finally:
            current.reset(token)


mcp_starlette = mcp.streamable_http_app()


@asynccontextmanager
async def lifespan(_app):
    # FastMCP's session manager starts in its own app lifespan. A mounted app does not.
    async with mcp_starlette.router.lifespan_context(mcp_starlette):
        yield


mcp_app = MCPGuard(mcp_starlette)

app = CORSGuard(Starlette(lifespan=lifespan, routes=[
    Route("/.well-known/oauth-protected-resource", protected_resource),
    Route("/.well-known/oauth-authorization-server", authorization_metadata),
    Route("/oauth/authorize", authorize, methods=["GET", "POST"]),
    Route("/oauth/token", token, methods=["POST"]),
    Route("/oauth/register", register, methods=["POST"]),
    Route("/v1/bills", bills, methods=["GET", "OPTIONS"]),
    Route("/v1/bills/history", bill_history, methods=["GET", "OPTIONS"]),
    Route("/v1/accounts", register_accounts, methods=["POST", "OPTIONS"]),
    Route("/v1/scan", scan_flag, methods=["POST", "OPTIONS"]),
    Route("/v1/gmail", gmail_status, methods=["GET", "OPTIONS"]),
    Route("/v1/gmail/scan", gmail_scan, methods=["GET", "POST", "OPTIONS"]),
    Route("/gmail/start", gmail_start),
    Route("/gmail/callback", gmail_callback),
    Route("/v1/plaid/link-token", plaid_link_token, methods=["POST", "OPTIONS"]),
    Route("/v1/plaid/exchange", plaid_exchange, methods=["POST", "OPTIONS"]),
    Route("/v1/plaid/complete", plaid_complete, methods=["POST", "OPTIONS"]),
    Route("/v1/plaid/snapshot", plaid_snapshot, methods=["POST", "OPTIONS"]),
    Route("/v1/plaid/unlink", plaid_unlink, methods=["POST", "OPTIONS"]),
    Route("/v1/plaid/hide-account", plaid_hide_account, methods=["POST", "OPTIONS"]),
    Route("/v1/plaid/webhook", plaid_webhook_route, methods=["POST"]),
    Route("/v1/plaid/cron", plaid_cron, methods=["GET", "POST", "OPTIONS"]),
    Mount("/", app=mcp_app),
]))


def main() -> None:
    import uvicorn
    uvicorn.run(app, host=os.environ.get("DEAR_READ_HOST", "127.0.0.1"),
                port=int(os.environ.get("PORT", os.environ.get("DEAR_READ_PORT", "8000"))),
                access_log=False, log_config=None)


if __name__ == "__main__":
    main()

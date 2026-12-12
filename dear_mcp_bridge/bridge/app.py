"""One ASGI app for Vercel: OAuth, the MCP endpoint, and Dear's read feed."""
from __future__ import annotations

import base64
import hmac
import json
import os
from contextlib import asynccontextmanager
from html import escape
from urllib.parse import urlencode

from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse, RedirectResponse, Response
from starlette.routing import Mount, Route

from . import oauth, store
from .mcp_server import current, mcp, principal_from_header

store.configure_from_env()

def read_token() -> str:
    return os.environ.get("DEAR_READ_TOKEN", "")


def _json(status: int, body: dict, extra_headers: dict[str, str] | None = None) -> JSONResponse:
    headers = {"Cache-Control": "no-store"}
    if extra_headers:
        headers.update(extra_headers)
    return JSONResponse(body, status_code=status, headers=headers)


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
    except json.JSONDecodeError:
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
    if len(token) < 32:
        return _json(503, {"error": "read feed is not configured"})
    presented = request.headers.get("authorization", "")
    if not hmac.compare_digest(presented, "Bearer " + token):
        return _json(401, {"error": "unauthorized"})
    period = request.query_params.get("period")
    try:
        return _json(200, store.get_bills(period, user_id=store.OWNER))
    except ValueError as error:
        return _json(400, {"error": str(error)})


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

app = Starlette(lifespan=lifespan, routes=[
    Route("/.well-known/oauth-protected-resource", protected_resource),
    Route("/.well-known/oauth-authorization-server", authorization_metadata),
    Route("/oauth/authorize", authorize, methods=["GET", "POST"]),
    Route("/oauth/token", token, methods=["POST"]),
    Route("/oauth/register", register, methods=["POST"]),
    Route("/v1/bills", bills),
    Mount("/", app=mcp_app),
])


def main() -> None:
    import uvicorn
    uvicorn.run(app, host=os.environ.get("DEAR_READ_HOST", "127.0.0.1"),
                port=int(os.environ.get("PORT", os.environ.get("DEAR_READ_PORT", "8000"))),
                access_log=False, log_config=None)


if __name__ == "__main__":
    main()

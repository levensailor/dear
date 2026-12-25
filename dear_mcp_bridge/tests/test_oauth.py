"""In-process OAuth, scope, and feed checks. No network and no Postgres."""
import logging
import os
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

os.environ["BILLS_FORCE_SQLITE"] = "1"
os.environ["PUBLIC_ISSUER_URL"] = "https://bills.example.com"
os.environ["BRIDGE_OWNER_SECRET"] = "owner-password-at-least-16"
os.environ["DEAR_READ_TOKEN"] = "r" * 40
os.environ.pop("MCP_BEARER_TOKEN", None)
os.environ.pop("DATABASE_URL", None)

from authlib.oauth2.rfc7636.challenge import create_s256_code_challenge

from bridge import oauth, store
from bridge.mcp_server import current, upsert_monthly_bill
from tests.app_client import client

REDIRECT = "https://chatgpt.com/connector_platform_oauth_redirect"
VERIFIER = "a" * 50


def completed_month() -> str:
    now = datetime.now(timezone.utc)
    year = now.year if now.month > 1 else now.year - 1
    month = now.month - 1 if now.month > 1 else 12
    return f"{year:04d}-{month:02d}"


class OAuthTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.original = store.DB_PATH
        store.use_sqlite(Path(self.temp.name) / "oauth.sqlite")
        self.client = client
        self.period = completed_month()

    def tearDown(self):
        store.DB_PATH = self.original
        store.use_sqlite(self.original)
        self.temp.cleanup()

    def register(self, scope="bills:read bills:write"):
        response = self.client.post("/oauth/register", json={
            "client_name": "ChatGPT",
            "redirect_uris": [REDIRECT],
            "token_endpoint_auth_method": "none",
            "scope": scope,
        })
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()["client_id"]

    def authorize(self, client_id, scope="bills:read bills:write"):
        challenge = create_s256_code_challenge(VERIFIER)
        query = {
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": REDIRECT,
            "scope": scope,
            "state": "xyz",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "resource": "https://bills.example.com",
        }
        page = self.client.get("/oauth/authorize", params=query)
        self.assertEqual(page.status_code, 200)
        self.assertNotIn(os.environ["BRIDGE_OWNER_SECRET"], page.text)
        granted = self.client.post("/oauth/authorize", data={**query, "password": os.environ["BRIDGE_OWNER_SECRET"]})
        self.assertEqual(granted.status_code, 302, granted.text)
        location = urlsplit(granted.headers["location"])
        self.assertEqual(f"{location.scheme}://{location.netloc}{location.path}", REDIRECT)
        params = parse_qs(location.query)
        self.assertEqual(params["iss"], ["https://bills.example.com"])
        self.assertEqual(params["state"], ["xyz"])
        return params["code"][0]

    def token(self, client_id, code):
        response = self.client.post("/oauth/token", data={
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": REDIRECT,
            "client_id": client_id,
            "code_verifier": VERIFIER,
            "resource": "https://bills.example.com",
        })
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertEqual(body["token_type"], "Bearer")
        self.assertIn("bills:write", body["scope"])
        return body

    def test_discovery_requires_s256_and_registration(self):
        resource = self.client.get("/.well-known/oauth-protected-resource")
        metadata = self.client.get("/.well-known/oauth-authorization-server")
        self.assertEqual(resource.status_code, 200)
        self.assertEqual(resource.json()["resource"], "https://bills.example.com")
        body = metadata.json()
        self.assertEqual(body["code_challenge_methods_supported"], ["S256"])
        self.assertTrue(body["registration_endpoint"].endswith("/oauth/register"))
        self.assertIn("bills:write", body["scopes_supported"])

    def test_pkce_token_is_bound_to_the_owner_and_refresh_rotates(self):
        client_id = self.register()
        code = self.authorize(client_id)
        first = self.token(client_id, code)
        principal = oauth.principal_for_access_token(first["access_token"])
        self.assertIsNotNone(principal)
        self.assertEqual(principal.user_id, "owner")
        self.assertIn("bills:write", principal.scopes)
        refreshed = self.client.post("/oauth/token", data={
            "grant_type": "refresh_token",
            "refresh_token": first["refresh_token"],
            "client_id": client_id,
            "resource": "https://bills.example.com",
        })
        self.assertEqual(refreshed.status_code, 200, refreshed.text)
        replay = self.client.post("/oauth/token", data={
            "grant_type": "refresh_token",
            "refresh_token": first["refresh_token"],
            "client_id": client_id,
            "resource": "https://bills.example.com",
        })
        self.assertEqual(replay.status_code, 400)

    def test_refresh_replay_revokes_the_whole_family(self):
        client_id = self.register()
        first = self.token(client_id, self.authorize(client_id))
        refresh = {"grant_type": "refresh_token", "client_id": client_id, "resource": "https://bills.example.com"}
        second = self.client.post("/oauth/token", data={**refresh, "refresh_token": first["refresh_token"]})
        self.assertEqual(second.status_code, 200, second.text)
        rotated = second.json()
        self.assertIsNotNone(oauth.principal_for_access_token(rotated["access_token"]))
        replay = self.client.post("/oauth/token", data={**refresh, "refresh_token": first["refresh_token"]})
        self.assertEqual(replay.status_code, 400)
        self.assertIsNone(oauth.principal_for_access_token(rotated["access_token"]))
        after = self.client.post("/oauth/token", data={**refresh, "refresh_token": rotated["refresh_token"]})
        self.assertEqual(after.status_code, 400)

    def test_an_authorization_code_redeems_once(self):
        client_id = self.register()
        code = self.authorize(client_id)
        self.token(client_id, code)
        again = self.client.post("/oauth/token", data={
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": REDIRECT,
            "client_id": client_id,
            "code_verifier": VERIFIER,
            "resource": "https://bills.example.com",
        })
        self.assertEqual(again.status_code, 400)

    def test_read_scope_cannot_write_and_upsert_is_idempotent(self):
        client_id = self.register(scope="bills:read")
        code = self.authorize(client_id, scope="bills:read")
        issued = self.client.post("/oauth/token", data={
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": REDIRECT,
            "client_id": client_id,
            "code_verifier": VERIFIER,
            "resource": "https://bills.example.com",
        })
        access = issued.json()["access_token"]
        principal = oauth.principal_for_access_token(access)
        handle = current.set(principal)
        try:
            denied = upsert_monthly_bill(period=self.period, category="power", amount="10.00", provider="Progress Energy")
        finally:
            current.reset(handle)
        self.assertEqual(denied["error"], "insufficient_scope")
        writer = oauth.Principal("owner", {"bills:read", "bills:write"}, "https://bills.example.com")
        handle = current.set(writer)
        try:
            upsert_monthly_bill(period=self.period, category="power", amount="88.10", provider="Progress Energy")
            second = upsert_monthly_bill(period=self.period, category="power", amount="91.40", provider="Progress Energy")
        finally:
            current.reset(handle)
        self.assertTrue(second["ok"])
        self.assertEqual(second["bill"]["amount"], "91.40")
        self.assertEqual(store.count_bills(category="power", period=self.period), 1)

    def test_feed_ignores_oauth_and_requires_the_read_token(self):
        client_id = self.register()
        access = self.token(client_id, self.authorize(client_id))["access_token"]
        rejected = self.client.get("/v1/bills", headers={"Authorization": f"Bearer {access}"})
        self.assertEqual(rejected.status_code, 401)
        writer = oauth.Principal("owner", {"bills:write"}, "https://bills.example.com")
        handle = current.set(writer)
        try:
            upsert_monthly_bill(period=self.period, category="water", amount="40.00", provider="City Water")
        finally:
            current.reset(handle)
        allowed = self.client.get("/v1/bills", headers={"Authorization": "Bearer " + ("r" * 40)})
        self.assertEqual(allowed.status_code, 200)
        self.assertEqual(allowed.json()["bills"][0]["category"], "water")

    def test_non_ascii_secrets_are_refused_not_crashed(self):
        # Starlette decodes headers as Latin-1, so each "é" arrives as two characters: the same length as the read token.
        mangled = ("Bearer " + "é" * 20).encode("utf-8")
        for path in ("/v1/bills", "/v1/gmail", "/v1/bills/history"):
            response = self.client.get(path, headers={"Authorization": mangled, "Origin": "https://my.dearnotes.app"})
            self.assertEqual(response.status_code, 401, path)
            self.assertEqual(response.headers["access-control-allow-origin"], "https://my.dearnotes.app", path)
        self.assertEqual(self.client.post("/mcp", headers={"Authorization": mangled}).status_code, 401)
        self.assertFalse(oauth.password_matches("pässword-at-least-16"))
        self.assertTrue(oauth.same_secret("pässword", "pässword"))

    def test_dev_bearer_is_optional(self):
        missing = self.client.post("/mcp", json={"jsonrpc": "2.0", "id": 1, "method": "ping"})
        self.assertEqual(missing.status_code, 401)
        self.assertIn("resource_metadata", missing.headers["www-authenticate"])
        os.environ["MCP_BEARER_TOKEN"] = "b" * 40
        try:
            accepted = self.client.post("/mcp", headers={"Authorization": "Bearer " + ("b" * 40),
                                                         "Accept": "application/json, text/event-stream"},
                                        json={"jsonrpc": "2.0", "id": 1, "method": "ping"})
            self.assertNotEqual(accepted.status_code, 401)
        finally:
            os.environ.pop("MCP_BEARER_TOKEN", None)
        again = self.client.post("/mcp", headers={"Authorization": "Bearer " + ("b" * 40)},
                                 json={"jsonrpc": "2.0", "id": 1, "method": "ping"})
        self.assertEqual(again.status_code, 401)

    def test_rejected_redirect_and_logs_omit_secrets(self):
        response = self.client.post("/oauth/register", json={
            "redirect_uris": ["https://evil.example/callback"],
            "token_endpoint_auth_method": "none",
        })
        self.assertEqual(response.status_code, 400)
        stream = logging.StreamHandler()
        buffer: list[str] = []
        stream.emit = lambda record: buffer.append(record.getMessage())  # type: ignore[method-assign]
        logging.getLogger().addHandler(stream)
        try:
            self.client.post("/oauth/token", data={
                "grant_type": "authorization_code",
                "code": "secret-code",
                "code_verifier": VERIFIER,
                "client_id": "missing",
                "redirect_uri": REDIRECT,
            })
            self.client.post("/mcp", headers={"Authorization": "Bearer secret-access-token"},
                             json={"amount": "321.45"})
        finally:
            logging.getLogger().removeHandler(stream)
        logged = "\n".join(buffer)
        self.assertNotIn("secret-access-token", logged)
        self.assertNotIn("321.45", logged)
        self.assertNotIn("owner-password-at-least-16", logged)


if __name__ == "__main__":
    unittest.main()

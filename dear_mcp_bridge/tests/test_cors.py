"""CORS for the Dear web app: the new address, the old one during the move, and nothing else."""
import os
import unittest

os.environ["BILLS_FORCE_SQLITE"] = "1"
os.environ["PUBLIC_ISSUER_URL"] = "https://bills.example.com"
os.environ["BRIDGE_OWNER_SECRET"] = "owner-password-at-least-16"
os.environ["DEAR_READ_TOKEN"] = "r" * 40
os.environ["TOKEN_ENCRYPTION_KEY"] = "e" * 32
os.environ.pop("ALLOWED_ORIGINS", None)

from bridge import app as bridge_app


class CorsTests(unittest.TestCase):
    def test_the_web_app_origins_are_allowed(self):
        for origin in ("https://my.dearnotes.app", "https://dearnotes.app"):
            headers = bridge_app._cors(origin)
            self.assertEqual(headers["Access-Control-Allow-Origin"], origin)
            self.assertEqual(headers["Vary"], "Origin")

    def test_other_origins_get_no_cors_headers(self):
        self.assertEqual(bridge_app._cors("https://marketplace.dearnotes.app"), {})
        self.assertEqual(bridge_app._cors("https://evil.example"), {})

    def test_gmail_scan_includes_cors_headers_for_allowed_origin(self):
        from tests.app_client import client
        response = client.get("/v1/gmail/scan?now=1", headers={"Origin": "https://my.dearnotes.app"})
        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.headers.get("access-control-allow-origin"), "https://my.dearnotes.app")
        self.assertEqual(response.headers.get("vary"), "Origin")

    def test_an_unconfigured_feed_is_readable_from_the_web_app(self):
        from tests.app_client import client
        saved = os.environ["DEAR_READ_TOKEN"]
        os.environ["DEAR_READ_TOKEN"] = "short"
        try:
            for path in ("/v1/bills", "/v1/bills/history", "/v1/gmail"):
                response = client.get(path, headers={"Origin": "https://my.dearnotes.app"})
                self.assertEqual(response.status_code, 503, path)
                self.assertEqual(response.headers.get("access-control-allow-origin"), "https://my.dearnotes.app", path)
        finally:
            os.environ["DEAR_READ_TOKEN"] = saved


if __name__ == "__main__":
    unittest.main()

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


if __name__ == "__main__":
    unittest.main()

"""Plaid routes, matching, isolation, and unlink. No network."""
import os
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

os.environ["BILLS_FORCE_SQLITE"] = "1"
os.environ["PUBLIC_ISSUER_URL"] = "https://bills.example.com"
os.environ["BRIDGE_OWNER_SECRET"] = "owner-password-at-least-16"
os.environ["DEAR_READ_TOKEN"] = "r" * 40
os.environ["TOKEN_ENCRYPTION_KEY"] = "e" * 32
os.environ["PLAID_CLIENT_ID"] = "client-id"
os.environ["PLAID_SECRET"] = "secret-value"
os.environ["PLAID_ENV"] = "sandbox"
os.environ.pop("MCP_BEARER_TOKEN", None)
os.environ.pop("DATABASE_URL", None)

from bridge import cloudkit, plaid_api, plaid_sync, plaid_webhook, plaidstore, store
from tests.app_client import client

READ = {"Authorization": "Bearer " + ("r" * 40)}
NOTE = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
TICKETS = {
    "11111111-1111-1111-1111-111111111111": "user-a",
    "22222222-2222-2222-2222-222222222222": "user-b",
    "33333333-3333-3333-3333-333333333333": "user-a",
    "44444444-4444-4444-4444-444444444444": "user-a",
    "55555555-5555-5555-5555-555555555555": "user-a",
    "66666666-6666-6666-6666-666666666666": "user-a",
    "77777777-7777-7777-7777-777777777777": "user-b",
    "88888888-8888-8888-8888-888888888888": "user-a",
    "99999999-9999-9999-9999-999999999999": "user-a",
    "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa": "user-a",
    "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb": "user-a",
    "cccccccc-cccc-cccc-cccc-cccccccccccc": "user-b",
    "dddddddd-dddd-dddd-dddd-dddddddddddd": "user-a",
    "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee": "user-a",
}


class PlaidTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.original = store.DB_PATH
        store.use_sqlite(Path(self.temp.name) / "plaid.sqlite")
        self.tickets = dict(TICKETS)
        cloudkit.spend_ticket_override = lambda ticket: self.tickets.pop(ticket, "")
        plaid_webhook.verify_override = lambda body, header: header == "ok"
        self.calls = []
        self.payloads = []

        def fake(path, payload):
            self.calls.append(path)
            self.payloads.append(payload)
            if path == "/link/token/create":
                return {"link_token": "link-sandbox-1", "hosted_link_url": "https://hosted.example/link", "expiration": "soon"}
            if path == "/item/public_token/exchange":
                return {"access_token": "access-sandbox-user-a", "item_id": "item-a"}
            if path == "/item/get":
                return {"item": {"institution_id": "ins_1"}}
            if path == "/institutions/get_by_id":
                return {"institution": {"name": "First Platypus Bank"}}
            if path == "/accounts/get":
                return {"accounts": [{
                    "account_id": "acc-1", "name": "Checking", "official_name": "Plaid Checking",
                    "mask": "3456", "type": "depository", "subtype": "checking",
                    "balances": {"current": 120.5, "available": 100.25, "iso_currency_code": "USD"},
                }]}
            if path == "/transactions/sync":
                return {
                    "added": [{
                        "transaction_id": "tx-1", "account_id": "acc-1",
                        "date": datetime.now(timezone.utc).strftime("%Y-%m-04"),
                        "amount": 40.00, "merchant_name": "Duke Energy", "name": "DUKE ENERGY",
                        "pending": False, "personal_finance_category": {"primary": "RENT_AND_UTILITIES"},
                    }],
                    "modified": [], "removed": [], "next_cursor": "c1", "has_more": False,
                }
            if path == "/transactions/recurring/get":
                return {"outflow_streams": [{
                    "stream_id": "st-1", "merchant_name": "Netflix", "description": "Netflix",
                    "frequency": "MONTHLY", "last_amount": {"amount": 15.49},
                    "last_date": "2026-12-02", "predicted_next_date": "2027-01-02",
                    "is_active": True, "personal_finance_category": {"primary": "ENTERTAINMENT"},
                }]}
            if path == "/link/token/get":
                return {"link_sessions": [{"results": {"item_add_results": [{
                    "public_token": "public-sandbox-1",
                    "institution": {"institution_id": "ins_1", "name": "First Platypus Bank"},
                }]}}]}
            if path == "/item/remove":
                return {"request_id": "r1"}
            raise AssertionError(path)

        plaid_api.call_override = fake
        self.client = client
        self.account = {"id": NOTE, "title": "Power", "provider": "Duke Energy", "account_last4": "3456"}

    def tearDown(self):
        cloudkit.spend_ticket_override = None
        plaid_api.call_override = None
        plaid_webhook.verify_override = None
        store.DB_PATH = self.original
        store.use_sqlite(self.original)
        self.temp.cleanup()

    def post(self, path, body, ticket="11111111-1111-1111-1111-111111111111"):
        payload = {"ticket": ticket, **body}
        return self.client.post(path, headers=READ, json=payload)

    def test_missing_ticket_is_denied(self):
        response = self.client.post("/v1/plaid/snapshot", headers=READ, json={"ticket": "nope", "accounts": []})
        self.assertEqual(response.status_code, 403)

    def test_native_link_token_returns_to_the_dear_scheme(self):
        linked = self.post("/v1/plaid/link-token", {"platform": "native"})
        self.assertEqual(linked.status_code, 200)
        created = next(payload for path, payload in zip(self.calls, self.payloads) if path == "/link/token/create")
        self.assertEqual(created["hosted_link"]["completion_redirect_uri"], "dear://plaid/done")
        self.assertTrue(created["hosted_link"]["is_mobile_app"])
        self.assertEqual(created["redirect_uri"], "https://my.dearnotes.app/plaid/done")

    def test_link_exchange_snapshot_and_isolation(self):
        linked = self.post("/v1/plaid/link-token", {"platform": "web"})
        self.assertEqual(linked.status_code, 200)
        self.assertEqual(linked.json()["link_token"], "link-sandbox-1")
        exchanged = self.post("/v1/plaid/exchange", {
            "public_token": "public-sandbox-1",
            "institution_id": "ins_1",
            "institution_name": "First Platypus Bank",
        }, ticket="33333333-3333-3333-3333-333333333333")
        self.assertEqual(exchanged.status_code, 200)
        snap = self.post("/v1/plaid/snapshot", {"accounts": [self.account]}, ticket="44444444-4444-4444-4444-444444444444")
        self.assertEqual(snap.status_code, 200)
        body = snap.json()
        self.assertEqual(body["items"][0]["institution"], "First Platypus Bank")
        self.assertEqual(body["accounts"][0]["mask"], "3456")
        self.assertEqual(body["accounts"][0]["current"], "120.50")
        self.assertEqual(body["accounts"][0]["available"], "100.25")
        self.assertEqual(body["accounts"][0]["limit"], "")
        month = datetime.now(timezone.utc).strftime("%Y-%m")
        self.assertEqual(body["months"][0]["months"], [{"period": month, "amount": "40.00"}])
        self.assertEqual(body["subscriptions"][0]["merchant"], "Netflix")
        self.assertEqual(body["upcoming"][0]["predicted_next_date"], "2027-01-02")
        self.assertTrue(body["spending"])
        other = self.post("/v1/plaid/snapshot", {"accounts": [self.account]}, ticket="22222222-2222-2222-2222-222222222222")
        self.assertEqual(other.status_code, 200)
        self.assertEqual(other.json()["items"], [])
        self.assertEqual(other.json()["months"][0]["months"], [])

    def test_hide_one_account_keeps_the_item_and_the_other_account(self):
        original = plaid_api.call_override

        def two_accounts(path, payload):
            if path == "/accounts/get":
                return {"accounts": [
                    {
                        "account_id": "acc-1", "name": "Checking", "official_name": "Plaid Checking",
                        "mask": "3456", "type": "depository", "subtype": "checking",
                        "balances": {"current": 120.5, "available": 100.25, "iso_currency_code": "USD"},
                    },
                    {
                        "account_id": "acc-broker", "name": "Brokerage Cash", "official_name": "Brokerage Cash",
                        "mask": "5021", "type": "investment", "subtype": "brokerage",
                        "balances": {"current": 0.02, "available": 0.02, "iso_currency_code": "USD"},
                    },
                ]}
            return original(path, payload)

        plaid_api.call_override = two_accounts
        self.post("/v1/plaid/exchange", {"public_token": "public-sandbox-1"}, ticket="88888888-8888-8888-8888-888888888888")
        hidden = self.post("/v1/plaid/hide-account", {"account_id": "acc-broker"}, ticket="99999999-9999-9999-9999-999999999999")
        self.assertEqual(hidden.status_code, 200)
        snap = self.post("/v1/plaid/snapshot", {"accounts": [self.account], "sync": True}, ticket="aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
        self.assertEqual(snap.status_code, 200)
        body = snap.json()
        self.assertEqual([row["item_id"] for row in body["items"]], ["item-a"])
        self.assertEqual([row["account_id"] for row in body["accounts"]], ["acc-1"])
        other = self.post("/v1/plaid/hide-account", {"account_id": "acc-1"}, ticket="cccccccc-cccc-cccc-cccc-cccccccccccc")
        self.assertEqual(other.status_code, 400)
        last = self.post("/v1/plaid/hide-account", {"account_id": "acc-1"}, ticket="dddddddd-dddd-dddd-dddd-dddddddddddd")
        self.assertEqual(last.status_code, 200)
        gone = self.post("/v1/plaid/snapshot", {"accounts": [self.account]}, ticket="eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")
        self.assertEqual(gone.json()["items"], [])
        self.assertEqual(gone.json()["accounts"], [])

    def test_unlink_removes_only_that_user_item(self):
        self.post("/v1/plaid/exchange", {"public_token": "public-sandbox-1"}, ticket="33333333-3333-3333-3333-333333333333")
        gone = self.post("/v1/plaid/unlink", {"item_id": "item-a"}, ticket="55555555-5555-5555-5555-555555555555")
        self.assertEqual(gone.status_code, 200)
        snap = self.post("/v1/plaid/snapshot", {"accounts": [self.account]}, ticket="66666666-6666-6666-6666-666666666666")
        self.assertEqual(snap.json()["items"], [])

    def test_webhook_rejects_a_bad_signature(self):
        response = self.client.post("/v1/plaid/webhook", content=b"{}", headers={"Plaid-Verification": "no"})
        self.assertEqual(response.status_code, 401)

    def test_webhook_session_finished_exchanges(self):
        plaidstore.save_link("link-sandbox-1", "user-a")
        response = self.client.post(
            "/v1/plaid/webhook",
            content=b'{"webhook_type":"LINK","webhook_code":"SESSION_FINISHED","link_token":"link-sandbox-1","public_tokens":["public-sandbox-1"]}',
            headers={"Plaid-Verification": "ok", "Content-Type": "application/json"},
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(plaidstore.items("user-a")[0]["item_id"], "item-a")

    def test_last_four_must_match_the_mask(self):
        self.post("/v1/plaid/exchange", {"public_token": "public-sandbox-1"}, ticket="33333333-3333-3333-3333-333333333333")
        snap = self.post("/v1/plaid/snapshot", {"accounts": [{
            "id": NOTE, "title": "Power", "provider": "Duke Energy", "account_last4": "9999",
        }]}, ticket="44444444-4444-4444-4444-444444444444")
        self.assertEqual(snap.json()["months"][0]["months"], [])

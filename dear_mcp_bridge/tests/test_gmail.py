"""Gmail matching, history, and the scan switch. No network and no Postgres."""
import hashlib
import hmac
import logging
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
os.environ.pop("MCP_BEARER_TOKEN", None)
os.environ.pop("DATABASE_URL", None)
os.environ.pop("GOOGLE_CLIENT_ID", None)
os.environ.pop("GOOGLE_CLIENT_SECRET", None)

from bridge import mailstore, scan
from bridge.match import Mail, consider, search_query
from bridge.pdftext import text_from_pdf
from tests.app_client import client

READ = {"Authorization": "Bearer " + ("r" * 40)}
NOTE = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"


def this_month() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m")


def pdf_with(text: str) -> bytes:
    safe = text.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
    stream = f"BT /F1 12 Tf 72 100 Td ({safe}) Tj ET\n".encode("latin-1")
    parts = [b"%PDF-1.4\n"]
    offsets = []

    def add(body: bytes) -> None:
        offsets.append(sum(len(part) for part in parts))
        parts.append(body)

    add(b"1 0 obj<< /Type /Catalog /Pages 2 0 R >>endobj\n")
    add(b"2 0 obj<< /Type /Pages /Kids [3 0 R] /Count 1 >>endobj\n")
    add(b"3 0 obj<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 200] /Contents 4 0 R /Resources<< /Font<< /F1 5 0 R >> >> >>endobj\n")
    add(f"4 0 obj<< /Length {len(stream)} >>stream\n".encode("ascii") + stream + b"endstream\nendobj\n")
    add(b"5 0 obj<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>endobj\n")
    xref_at = sum(len(part) for part in parts)
    xref = [b"xref\n0 6\n", b"0000000000 65535 f \n"]
    for offset in offsets:
        xref.append(f"{offset:010d} 00000 n \n".encode("ascii"))
    parts.append(b"".join(xref))
    parts.append(f"trailer<< /Size 6 /Root 1 0 R >>\nstartxref\n{xref_at}\n%%EOF\n".encode("ascii"))
    return b"".join(parts)


class GmailTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.original = mailstore.store.DB_PATH
        mailstore.store.use_sqlite(Path(self.temp.name) / "gmail.sqlite")
        self.client = client
        self.account = {
            "id": NOTE, "title": "Power", "provider": "Duke Energy", "account_last4": "3456",
        }

    def tearDown(self):
        mailstore.store.DB_PATH = self.original
        mailstore.store.use_sqlite(self.original)
        self.temp.cleanup()

    def mail(self, body: str, month: str | None = None, pdf_text: str = "", pdf_count: int = 0) -> Mail:
        return Mail("bills@duke-energy.example", "Your bill", body, month or this_month(), pdf_text, pdf_count)

    def test_provider_match_and_last_four_miss(self):
        month = this_month()
        hit = consider(self.account, self.mail("Duke Energy account 3456 amount due $40.00"))
        self.assertEqual(hit, (month, "40.00"))
        missed = consider(self.account, self.mail("Duke Energy amount due $40.00"))
        self.assertIsNone(missed)
        other = consider({**self.account, "provider": "City Water"}, self.mail("Duke Energy account 3456 amount due $40.00"))
        self.assertIsNone(other)

    def test_cfpua_matches_its_ebill_sender(self):
        month = this_month()
        account = {"id": NOTE, "title": "Water", "provider": "CFPUA", "account_last4": ""}
        message = Mail(
            "DoNotReply@cfpua-ebill.org", "Your bill is ready",
            "Amount due $40.00", month)
        self.assertEqual(consider(account, message), (month, "40.00"))
        self.assertEqual(search_query("CFPUA"), "(from:cfpua-ebill.org) newer_than:90d")
        self.assertIsNone(consider(
            {**account, "account_last4": "3456"}, message))
        duke = search_query("Duke Energy")
        self.assertIn("from:dukeenergy.com", duke)
        self.assertIn("from:paperless.dukeenergy.com", duke)
        plain = Mail(
            "DoNotReply@cfpua-ebill.org", "Your CFPUA statement is ready",
            "Account Number 3456\nCurrent Charges 40.00\nAmount Due 40.00", month)
        self.assertEqual(consider({**account, "account_last4": "3456"}, plain), (month, "40.00"))

    def test_starred_examples_pick_the_labeled_amount(self):
        month = this_month()
        gas = Mail(
            "notice@info.piedmontng.com", "Your Piedmont Natural Gas bill is ready",
            "account 3456 Prior Balance: $0.00 Amount Due: $64.95", month)
        self.assertEqual(consider(
            {"id": NOTE, "title": "Gas", "provider": "Piedmont Natural Gas", "account_last4": "3456"},
            gas), (month, "64.95"))
        loan = Mail(
            "Cornerstone <noreply-servicing@myloanservicer.com>", "Your mortgage payment is complete.",
            "account 3456 See the attachment. Principal and Interest $10.00 Amount Paid $30.00", month)
        self.assertIn("from:noreply-servicing@myloanservicer.com", search_query("Cornerstone"))
        security = Mail(
            "security@myloanservicer.com", "Your Password Has Been Changed",
            "account 3456 Amount Paid $30.00", month)
        self.assertIsNone(consider(
            {"id": NOTE, "title": "Mortgage", "provider": "Cornerstone", "account_last4": "3456"},
            security))
        self.assertIsNone(consider(
            {"id": NOTE, "title": "Internet", "provider": "ATT", "account_last4": "3456"}, loan))
        self.assertEqual(consider(
            {"id": NOTE, "title": "Mortgage", "provider": "Cornerstone", "account_last4": "3456"},
            loan), (month, "30.00"))
        phone = search_query("TMobile")
        self.assertIn("t-mobile", phone)
        self.assertIn("tmobile", phone)

    def test_ambiguous_amount_is_left_blank_and_pdf_is_only_a_fallback(self):
        month = this_month()
        ambiguous = consider(self.account, self.mail(
            "Duke Energy account 3456 amount due $40.00 and amount due $12.00",
            pdf_text="Amount due $40.00", pdf_count=1))
        self.assertIsNone(ambiguous)
        labeled = consider(self.account, self.mail(
            "Duke Energy account 3456 Amount Due: $40.00 Prior Balance: $12.00"))
        self.assertEqual(labeled, (month, "40.00"))
        body = consider(self.account, self.mail(
            "Duke Energy account 3456 amount due $40.00", pdf_text="Amount due $99.00", pdf_count=1))
        self.assertEqual(body, (month, "40.00"))
        pdf = consider(self.account, self.mail("Duke Energy account 3456", pdf_text="Amount due $42.50", pdf_count=1))
        self.assertEqual(pdf, (month, "42.50"))
        many = consider(self.account, self.mail("Duke Energy account 3456", pdf_text="Amount due $42.50", pdf_count=2))
        self.assertIsNone(many)
        extracted = text_from_pdf(pdf_with("Amount due $42.50"))
        self.assertIn("42.50", extracted)

    def test_disagreement_does_not_save_and_the_log_omits_the_amount(self):
        saved = self.client.post("/v1/accounts", headers=READ, json={"accounts": [{**self.account, "account_last4": ""}]})
        self.assertEqual(saved.status_code, 200, saved.text)
        self.client.post("/v1/scan", headers=READ, json={"enabled": True})
        mailstore.save_connection("x" * 40, "owner@example.com")
        records: list[str] = []
        handler = logging.Handler()
        handler.emit = lambda record: records.append(record.getMessage())  # type: ignore[method-assign]
        logging.getLogger("dear.bills").addHandler(handler)
        try:
            result = scan.execute(messages=[
                self.mail("Duke Energy amount due $10.00"),
                self.mail("Duke Energy amount due $12.00"),
            ])
        finally:
            logging.getLogger("dear.bills").removeHandler(handler)
        self.assertEqual(result["matched"], 0)
        self.assertGreaterEqual(result["skipped"], 1)
        self.assertEqual(self.client.get("/v1/bills/history", headers=READ).json()["accounts"], [])
        logged = "\n".join(records)
        self.assertNotIn("10.00", logged)
        self.assertNotIn("12.00", logged)
        self.assertNotIn("x" * 40, logged)

    def test_a_manual_scan_runs_while_the_daily_switch_is_off(self):
        self.client.post("/v1/accounts", headers=READ, json={"accounts": [self.account]})
        self.client.post("/v1/scan", headers=READ, json={"enabled": False})
        mailstore.save_connection("z" * 40, "owner@example.com")
        found = scan.execute(messages=[self.mail("Duke Energy account 3456 amount due $40.00")], force=True)
        self.assertEqual(found, {"ok": True, "matched": 1, "skipped": 0, "searched": True})
        held = scan.execute(messages=[self.mail("Duke Energy account 3456 amount due $40.00")])
        self.assertFalse(held["searched"])

    def test_history_keeps_every_month_and_the_feed_stays_latest_only(self):
        self.client.post("/v1/accounts", headers=READ, json={"accounts": [self.account]})
        self.client.post("/v1/scan", headers=READ, json={"enabled": True})
        mailstore.save_connection("y" * 40, "owner@example.com")
        month = this_month()
        scan.execute(messages=[self.mail(f"Duke Energy account 3456 statement {month} amount due $40.00")])
        history = self.client.get("/v1/bills/history", headers=READ)
        self.assertEqual(history.status_code, 200)
        self.assertEqual(history.json()["accounts"][0]["months"][0]["amount"], "40.00")
        latest = self.client.get("/v1/bills", headers=READ)
        self.assertEqual(latest.json()["bills"], [])
        rejected = self.client.get("/v1/bills/history")
        self.assertEqual(rejected.status_code, 401)

    def test_connect_link_checks_the_signature(self):
        missing = self.client.get("/gmail/start")
        self.assertEqual(missing.status_code, 401)
        exp = str(int(datetime.now(timezone.utc).timestamp()) + 300)
        sig = hmac.new(b"r" * 40, exp.encode(), hashlib.sha256).hexdigest()
        unconfigured = self.client.get("/gmail/start", params={"exp": exp, "sig": sig})
        self.assertEqual(unconfigured.status_code, 503)
        os.environ["GOOGLE_CLIENT_ID"] = "client"
        os.environ["GOOGLE_CLIENT_SECRET"] = "secret"
        try:
            started = self.client.get("/gmail/start", params={"exp": exp, "sig": sig})
        finally:
            os.environ.pop("GOOGLE_CLIENT_ID", None)
            os.environ.pop("GOOGLE_CLIENT_SECRET", None)
        self.assertEqual(started.status_code, 302)
        self.assertIn("accounts.google.com", started.headers["location"])
        self.assertIn("gmail.readonly", started.headers["location"])

    def test_a_connect_state_is_taken_once_and_not_after_it_expires(self):
        mailstore.put_state("fresh-state")
        self.assertTrue(mailstore.take_state("fresh-state"))
        self.assertFalse(mailstore.take_state("fresh-state"))
        digest = hashlib.sha256(b"old-state").hexdigest()
        with mailstore.store.open_db() as db:
            db.execute("INSERT INTO gmail_states (state_hash, expires_at) VALUES (?, ?)",
                       (digest, "2000-01-01T00:00:00+00:00"))
        self.assertFalse(mailstore.take_state("old-state"))


    def test_malformed_gmail_message_returns_scan_failed(self):
        from unittest.mock import patch
        import httpx
        from bridge import gmail_api

        self.client.post("/v1/accounts", headers=READ, json={"accounts": [self.account]})
        mailstore.save_connection("z" * 40, "owner@example.com")
        mailstore.save_statement(NOTE, "2026-10", "12.00")
        payloads = [
            {"headers": [{"name": "Date", "value": "Mon, 01 Dec 2026 00:00:00 +0000"}],
             "mimeType": "text/plain", "body": {"data": "A"}},
            {"headers": 1},
            {"parts": 1},
        ]
        for payload in payloads:
            def get(url, **kwargs):
                if url.endswith("/messages"):
                    return httpx.Response(200, json={"messages": [{"id": "message-1"}]})
                return httpx.Response(200, json={"payload": payload})

            with self.subTest(payload=payload), \
                    patch.dict(os.environ, {"GOOGLE_CLIENT_ID": "client", "GOOGLE_CLIENT_SECRET": "secret"}), \
                    patch.object(gmail_api, "_access", return_value="access"), \
                    patch.object(gmail_api.httpx, "get", side_effect=get):
                response = self.client.get("/v1/gmail/scan?now=1", headers=READ)
                self.assertEqual(response.status_code, 502, response.text)
                self.assertEqual(response.json(), {"error": "scan_failed"})
        self.assertEqual(mailstore.history()["accounts"][0]["months"], [{"period": "2026-10", "amount": "12.00"}])


if __name__ == "__main__":
    unittest.main()

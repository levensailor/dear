"""Bill storage, statement parsing, and request validation on disposable SQLite."""
import json
import os
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

os.environ["BILLS_FORCE_SQLITE"] = "1"
os.environ.pop("DATABASE_URL", None)

import httpx

from bridge import gmail_api, mailstore, scan, store
from bridge.match import Mail, chosen_amount
from tests.app_client import client

READ = {"Authorization": "Bearer " + ("r" * 40), "Origin": "https://my.dearnotes.app"}
FIRST = "AAAAAAAA-BBBB-CCCC-DDDD-000000000001"
SECOND = "AAAAAAAA-BBBB-CCCC-DDDD-000000000002"


class IntegrityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.original = store.DB_PATH
        store.use_sqlite(Path(self.temp.name) / "integrity.sqlite")
        self.env = patch.dict(os.environ, {
            "DEAR_READ_TOKEN": "r" * 40,
            "TOKEN_ENCRYPTION_KEY": "e" * 32,
            "GOOGLE_CLIENT_ID": "client",
            "GOOGLE_CLIENT_SECRET": "secret",
        })
        self.env.start()
        mailstore.replace_accounts([
            {"id": note, "title": title, "provider": "Duke Energy", "account_last4": ""}
            for note, title in ((FIRST, "First"), (SECOND, "Second"))
        ])
        mailstore.save_connection("z" * 40, "owner@example.com")
        self.messages = [Mail("bills@example.com", "Your bill",
                              "Duke Energy statement 2026-10 amount due $40.00", "2026-10")]

    def tearDown(self):
        self.env.stop()
        store.use_sqlite(self.original)
        self.temp.cleanup()

    def test_scan_saves_all_statements_in_one_transaction(self):
        with patch.object(store, "open_db", wraps=store.open_db) as opened:
            result = scan.execute(messages=self.messages, force=True)
        self.assertEqual(result["matched"], 2)
        # Status, accounts, and one write transaction.
        self.assertEqual(opened.call_count, 3)
        scan.execute(messages=self.messages, force=True)
        self.assertEqual(
            [row["months"] for row in mailstore.history()["accounts"]],
            [[{"period": "2026-10", "amount": "40.00"}]] * 2,
        )

    def test_failed_scan_write_rolls_back_every_statement(self):
        mailstore.save_statement(FIRST, "2026-10", "12.00")
        before = mailstore.history()
        with store.open_db() as db:
            db.execute(f"""CREATE TRIGGER fail_second BEFORE INSERT ON statements
                WHEN NEW.note_id='{SECOND}'
                BEGIN SELECT RAISE(ABORT, 'test failure'); END""")
        with self.assertRaises(sqlite3.IntegrityError):
            scan.execute(messages=self.messages, force=True)
        self.assertEqual(mailstore.history(), before)
        with store.open_db() as db:
            db.execute("DROP TRIGGER fail_second")
        self.assertEqual(scan.execute(messages=self.messages, force=True)["matched"], 2)

    def test_non_finite_statement_amounts_are_ignored(self):
        for amount in ("NaN", "sNaN", "Infinity", "-Infinity", "1e1000"):
            with self.subTest(amount=amount):
                mailstore.save_statement(FIRST, "2026-10", amount)
        self.assertEqual(mailstore.history()["accounts"], [])

    def test_unclear_amounts_do_not_use_another_balance(self):
        for text in (
            "Amount due $40.00 and amount due $50.00; bill total $50.00",
            "Prior balance $30.00",
            "Amount due $0.00; prior balance $30.00",
            "Amount due $40.5",
            "Amount due $40.123",
            "Amount due $1,234.5",
            "Amount due -$40.00",
        ):
            with self.subTest(text=text):
                self.assertIsNone(chosen_amount(text))

    def test_clear_amounts_remain_readable(self):
        cases = {
            "Amount due $40.00. Prior balance $30.00": "40.00",
            "Amount due $40.00, bill total $50.00": "40.00",
            "Amount due - $40.00": "40.00",
            "Your bill is $25.00": "25.00",
            "Prior balance $30.00; please pay $50.00": "50.00",
            "Prior balance $50.00; please pay $50.00": "50.00",
        }
        for text, expected in cases.items():
            with self.subTest(text=text):
                self.assertEqual(chosen_amount(text), expected)

    def test_repeated_gmail_search_is_requested_once(self):
        searches = []

        def get(url, **kwargs):
            searches.append(url)
            return httpx.Response(200, json={})

        with patch.object(gmail_api, "_access", return_value="access"), \
                patch.object(gmail_api.httpx, "get", side_effect=get):
            self.assertEqual(gmail_api.collect("refresh", mailstore.accounts()), [])
        self.assertEqual(len(searches), 1)

    def test_malformed_gmail_list_fails_without_changing_history(self):
        mailstore.save_statement(FIRST, "2026-10", "12.00")
        before = mailstore.history()
        for messages in ("bad", {}, 1, False):
            with self.subTest(messages=messages), \
                    patch.object(gmail_api, "_access", return_value="access"), \
                    patch.object(gmail_api.httpx, "get",
                                 return_value=httpx.Response(200, json={"messages": messages})):
                response = client.get("/v1/gmail/scan?now=1", headers=READ)
                self.assertEqual(response.status_code, 502, response.text)
                self.assertEqual(response.json(), {"error": "scan_failed"})
        self.assertEqual(mailstore.history(), before)

    def test_unreadable_json_returns_validation_errors(self):
        for path, error in (
            ("/oauth/register", "invalid_client_metadata"),
            ("/v1/accounts", "invalid accounts"),
            ("/v1/scan", "invalid scan"),
        ):
            for body in (b"\xff", b"[" * 30000):
                with self.subTest(path=path, size=len(body)):
                    response = client.post(path, content=body,
                                           headers={**READ, "Content-Type": "application/json"})
                    self.assertEqual(response.status_code, 400, response.text)
                    self.assertEqual(response.json(), {"error": error})

    def test_registration_rejects_text_that_cannot_be_encoded(self):
        body = json.dumps({
            "redirect_uris": ["https://chatgpt.com/connector/oauth/example"],
            "client_name": "\ud800",
        }).encode()
        response = client.post("/oauth/register", content=body,
                               headers={"Content-Type": "application/json"})
        self.assertEqual(response.status_code, 400, response.text)
        self.assertEqual(response.json()["error"], "invalid_client_metadata")

    def test_postgres_connection_timeout_preserves_explicit_configuration(self):
        import psycopg

        cases = [
            ("postgresql://localhost/test", {}, 10),
            ("postgresql://localhost/test?connect_timeout=3", {}, None),
            ("postgresql://localhost/test", {"PGCONNECT_TIMEOUT": "4"}, None),
        ]
        for url, env, expected in cases:
            with self.subTest(url=url, env=env), patch.dict(os.environ, env), \
                    patch.object(psycopg, "connect") as connect:
                if not env:
                    os.environ.pop("PGCONNECT_TIMEOUT", None)
                store.PostgresDatabase(url)
                self.assertEqual(connect.call_args.kwargs.get("connect_timeout"), expected)

    def test_failed_postgres_initialization_closes_connection(self):
        import psycopg

        connection = MagicMock()
        connection.execute.side_effect = RuntimeError("initialization failed")
        with patch.object(psycopg, "connect", return_value=connection):
            with self.assertRaises(RuntimeError):
                store.PostgresDatabase("postgresql://localhost/test")
        connection.close.assert_called_once()

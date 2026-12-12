import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from bridge import store


class StoreTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.original = store.DB_PATH
        store.DB_PATH = Path(self.temp.name) / "test.sqlite"

    def tearDown(self):
        store.DB_PATH = self.original
        self.temp.cleanup()

    def test_upsert_and_latest(self):
        with patch("bridge.store.datetime") as clock:
            clock.now.return_value.strftime.return_value = "2026-12"
            clock.now.return_value.isoformat.return_value = "2026-12-12T00:00:00Z"
            store.save_bill(period="2026-10", category="power", amount="101.20", provider="Duke", quality="observed", source="bank_transaction")
            store.save_bill(period="2026-11", category="power", amount="111.25", provider="Duke", quality="observed", source="bank_transaction")
            store.save_bill(period="2026-11", category="water", amount="90.00", provider="Utility", quality="estimate", source="analysis")
            result = store.get_bills()
        self.assertEqual(len(result["bills"]), 2)
        self.assertEqual(result["bills"][0]["amount"], "111.25")

    def test_invalid_amount(self):
        with self.assertRaises(ValueError):
            store.save_bill(period="2023-01", category="water", amount="nan", provider="x", quality="observed", source="manual")

    def test_future_period_rejected(self):
        with self.assertRaises(ValueError):
            store.save_bill(period="2099-01", category="power", amount="25", provider="x", quality="observed", source="manual")

if __name__ == "__main__":
    unittest.main()

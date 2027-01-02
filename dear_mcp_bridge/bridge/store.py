"""Single-user bill snapshots. Production uses Postgres. Tests use SQLite.

Do not put bank account numbers in this database.
"""
from __future__ import annotations

import os
import re
import sqlite3
from datetime import datetime, timezone
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Any

CATEGORIES = {
    "power", "water", "internet", "cell_phone", "gas", "mortgage",
    "daycare", "insurance", "support", "trash", "other",
}
PERIOD = re.compile(r"^20\d\d-(0[1-9]|1[0-2])$")
OWNER = "owner"
DB_PATH = Path(os.environ.get("BILLS_DB", "data/bills.sqlite3"))

_backend = "sqlite"
_database_url = ""

BILLS_SQL = """CREATE TABLE IF NOT EXISTS bills (
  user_id TEXT NOT NULL,
  category TEXT NOT NULL,
  period TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  provider TEXT NOT NULL,
  quality TEXT NOT NULL,
  source TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (user_id, category, period)
)"""

CLIENTS_SQL = """CREATE TABLE IF NOT EXISTS oauth_clients (
  client_id TEXT PRIMARY KEY,
  secret_hash TEXT,
  redirect_uris TEXT NOT NULL,
  auth_method TEXT NOT NULL,
  client_name TEXT NOT NULL,
  scope TEXT NOT NULL,
  created_at TEXT NOT NULL
)"""

CODES_SQL = """CREATE TABLE IF NOT EXISTS oauth_codes (
  code_hash TEXT PRIMARY KEY,
  client_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  redirect_uri TEXT NOT NULL,
  scope TEXT NOT NULL,
  resource TEXT NOT NULL,
  code_challenge TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  used INTEGER NOT NULL
)"""

TOKENS_SQL = """CREATE TABLE IF NOT EXISTS oauth_tokens (
  token_hash TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  client_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  scope TEXT NOT NULL,
  resource TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  family TEXT NOT NULL,
  rotated INTEGER NOT NULL
)"""

MAIL_ACCOUNTS_SQL = """CREATE TABLE IF NOT EXISTS mail_accounts (
  user_id TEXT NOT NULL,
  note_id TEXT NOT NULL,
  title TEXT NOT NULL,
  provider TEXT NOT NULL,
  account_last4 TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (user_id, note_id)
)"""

STATEMENTS_SQL = """CREATE TABLE IF NOT EXISTS statements (
  user_id TEXT NOT NULL,
  note_id TEXT NOT NULL,
  period TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (user_id, note_id, period)
)"""

GMAIL_SQL = """CREATE TABLE IF NOT EXISTS gmail_connection (
  user_id TEXT PRIMARY KEY,
  refresh_token TEXT NOT NULL,
  email TEXT NOT NULL,
  scan_enabled INTEGER NOT NULL,
  updated_at TEXT NOT NULL
)"""

GMAIL_STATES_SQL = """CREATE TABLE IF NOT EXISTS gmail_states (
  state_hash TEXT PRIMARY KEY,
  expires_at TEXT NOT NULL
)"""

PLAID_ITEMS_SQL = """CREATE TABLE IF NOT EXISTS plaid_items (
  user_id TEXT NOT NULL,
  item_id TEXT NOT NULL,
  access_token TEXT NOT NULL,
  institution_id TEXT NOT NULL,
  institution_name TEXT NOT NULL,
  cursor TEXT NOT NULL,
  status TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (user_id, item_id)
)"""

PLAID_ACCOUNTS_SQL = """CREATE TABLE IF NOT EXISTS plaid_accounts (
  user_id TEXT NOT NULL,
  item_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  name TEXT NOT NULL,
  official_name TEXT NOT NULL,
  mask TEXT NOT NULL,
  type TEXT NOT NULL,
  subtype TEXT NOT NULL,
  current_cents INTEGER,
  available_cents INTEGER,
  limit_cents INTEGER,
  iso_currency TEXT NOT NULL,
  PRIMARY KEY (user_id, account_id)
)"""

PLAID_TRANSACTIONS_SQL = """CREATE TABLE IF NOT EXISTS plaid_transactions (
  user_id TEXT NOT NULL,
  transaction_id TEXT NOT NULL,
  item_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  date TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  merchant TEXT NOT NULL,
  name TEXT NOT NULL,
  category TEXT NOT NULL,
  pending INTEGER NOT NULL,
  PRIMARY KEY (user_id, transaction_id)
)"""

PLAID_RECURRING_SQL = """CREATE TABLE IF NOT EXISTS plaid_recurring (
  user_id TEXT NOT NULL,
  stream_id TEXT NOT NULL,
  item_id TEXT NOT NULL,
  merchant TEXT NOT NULL,
  description TEXT NOT NULL,
  frequency TEXT NOT NULL,
  last_amount_cents INTEGER NOT NULL,
  last_date TEXT NOT NULL,
  predicted_next_date TEXT NOT NULL,
  is_active INTEGER NOT NULL,
  category TEXT NOT NULL,
  PRIMARY KEY (user_id, stream_id)
)"""

PLAID_LINKS_SQL = """CREATE TABLE IF NOT EXISTS plaid_link_sessions (
  link_token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  expires_at TEXT NOT NULL
)"""

PLAID_HIDDEN_SQL = """CREATE TABLE IF NOT EXISTS plaid_hidden_accounts (
  user_id TEXT NOT NULL,
  item_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  PRIMARY KEY (user_id, account_id)
)"""

SCHEMA = (
    BILLS_SQL, CLIENTS_SQL, CODES_SQL, TOKENS_SQL,
    MAIL_ACCOUNTS_SQL, STATEMENTS_SQL, GMAIL_SQL, GMAIL_STATES_SQL,
    PLAID_ITEMS_SQL, PLAID_ACCOUNTS_SQL, PLAID_TRANSACTIONS_SQL,
    PLAID_RECURRING_SQL, PLAID_LINKS_SQL, PLAID_HIDDEN_SQL,
)


def use_sqlite(path: Path | None = None) -> None:
    """Force the SQLite backend. Tests call this before the app opens a database."""
    global _backend, DB_PATH
    if path is not None:
        DB_PATH = path
    _backend = "sqlite"


def use_postgres(url: str) -> None:
    global _backend, _database_url
    _database_url = normalize_database_url(url)
    _backend = "postgres"


def configure_from_env() -> None:
    url = os.environ.get("DATABASE_URL", "").strip()
    if url and os.environ.get("BILLS_FORCE_SQLITE") != "1":
        use_postgres(url)
    else:
        use_sqlite()


def normalize_database_url(url: str) -> str:
    if url.startswith("postgres://"):
        return "postgresql://" + url[len("postgres://"):]
    return url


class Database:
    def execute(self, sql: str, params: tuple = ()) -> Any:
        raise NotImplementedError

    def fetchall(self, sql: str, params: tuple = ()) -> list[dict[str, Any]]:
        raise NotImplementedError

    def fetchone(self, sql: str, params: tuple = ()) -> dict[str, Any] | None:
        raise NotImplementedError

    def close(self, commit: bool) -> None:
        raise NotImplementedError


class SqliteDatabase(Database):
    def __init__(self, path: Path) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        self.conn = sqlite3.connect(str(path), timeout=15)
        try:
            self.conn.row_factory = sqlite3.Row
            self.conn.execute("PRAGMA journal_mode=WAL")
            for statement in SCHEMA:
                self.conn.execute(statement)
            columns = {row[1] for row in self.conn.execute("PRAGMA table_info(plaid_accounts)")}
            if "limit_cents" not in columns:
                self.conn.execute("ALTER TABLE plaid_accounts ADD COLUMN limit_cents INTEGER")
            self.conn.commit()
        except BaseException:
            self.conn.close()
            raise

    def execute(self, sql: str, params: tuple = ()) -> Any:
        return self.conn.execute(sql, params)

    def fetchall(self, sql: str, params: tuple = ()) -> list[dict[str, Any]]:
        return [dict(row) for row in self.conn.execute(sql, params).fetchall()]

    def fetchone(self, sql: str, params: tuple = ()) -> dict[str, Any] | None:
        row = self.conn.execute(sql, params).fetchone()
        return dict(row) if row is not None else None

    def close(self, commit: bool) -> None:
        if commit:
            self.conn.commit()
        else:
            self.conn.rollback()
        self.conn.close()


class PostgresDatabase(Database):
    def __init__(self, url: str) -> None:
        import psycopg
        from psycopg.conninfo import conninfo_to_dict
        from psycopg.rows import dict_row
        options: dict[str, Any] = {}
        if "connect_timeout" not in conninfo_to_dict(url) and not os.environ.get("PGCONNECT_TIMEOUT"):
            options["connect_timeout"] = 10
        self.conn = psycopg.connect(url, row_factory=dict_row, **options)
        try:
            for statement in SCHEMA:
                self.conn.execute(statement)
            self.conn.execute("ALTER TABLE plaid_accounts ADD COLUMN IF NOT EXISTS limit_cents INTEGER")
            self.conn.commit()
        except BaseException:
            self.conn.close()
            raise

    def _sql(self, sql: str) -> str:
        return sql.replace("?", "%s")

    def execute(self, sql: str, params: tuple = ()) -> Any:
        return self.conn.execute(self._sql(sql), params)

    def fetchall(self, sql: str, params: tuple = ()) -> list[dict[str, Any]]:
        return list(self.conn.execute(self._sql(sql), params).fetchall())

    def fetchone(self, sql: str, params: tuple = ()) -> dict[str, Any] | None:
        return self.conn.execute(self._sql(sql), params).fetchone()

    def close(self, commit: bool) -> None:
        if commit:
            self.conn.commit()
        else:
            self.conn.rollback()
        self.conn.close()


class _Connection:
    def __enter__(self) -> Database:
        if _backend == "postgres":
            self.db: Database = PostgresDatabase(_database_url)
        else:
            self.db = SqliteDatabase(DB_PATH)
        return self.db

    def __exit__(self, exc_type, exc, tb) -> None:
        self.db.close(commit=exc_type is None)


def open_db() -> _Connection:
    return _Connection()


def validate_period(period: str) -> None:
    if not PERIOD.fullmatch(period):
        raise ValueError("period must be YYYY-MM")
    current = datetime.now(timezone.utc).strftime("%Y-%m")
    if period >= current:
        raise ValueError("period must be a completed month")


def save_bill(*, period: str, category: str, amount: str, provider: str,
              quality: str, source: str, user_id: str = OWNER) -> dict[str, Any]:
    validate_period(period)
    if category not in CATEGORIES:
        raise ValueError(f"unknown category: {category}")
    if quality not in {"observed", "estimate"}:
        raise ValueError("quality must be observed or estimate")
    if source not in {"bank_transaction", "manual", "analysis"}:
        raise ValueError("unknown source")
    if not provider or len(provider) > 100 or not provider.isprintable():
        raise ValueError("provider must be printable and 1–100 chars")
    if not user_id or len(user_id) > 64:
        raise ValueError("unknown user")
    try:
        value = Decimal(amount)
    except InvalidOperation as error:
        raise ValueError("invalid decimal amount") from error
    if not value.is_finite() or value < 0 or value > 100000 or value.as_tuple().exponent < -2:
        raise ValueError("amount must be a positive USD value with <=2 decimals")
    cents = int(value * 100)
    updated = datetime.now(timezone.utc).isoformat()
    with open_db() as db:
        db.execute("""INSERT INTO bills
           (user_id, category, period, amount_cents, provider, quality, source, updated_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)
           ON CONFLICT(user_id, category, period) DO UPDATE SET
             amount_cents=excluded.amount_cents,
             provider=excluded.provider,
             quality=excluded.quality,
             source=excluded.source,
             updated_at=excluded.updated_at""",
                    (user_id, category, period, cents, provider, quality, source, updated))
    return {"category": category, "period": period, "amount": f"{cents / 100:.2f}",
            "provider": provider, "quality": quality, "source": source, "updated_at": updated}


def get_bills(period: str | None = None, user_id: str = OWNER) -> dict[str, Any]:
    with open_db() as db:
        if period is None:
            rows = db.fetchall("""SELECT b.* FROM bills b JOIN
              (SELECT category, MAX(period) period FROM bills WHERE user_id=? GROUP BY category) latest
              ON b.category=latest.category AND b.period=latest.period
              WHERE b.user_id=?
              ORDER BY b.category""", (user_id, user_id))
        else:
            if not PERIOD.fullmatch(period):
                raise ValueError("period must be YYYY-MM")
            rows = db.fetchall(
                "SELECT * FROM bills WHERE user_id=? AND period=? ORDER BY category",
                (user_id, period))
    return {"schema_version": 1, "period": period,
            "bills": [{"category": row["category"], "period": row["period"],
                       "amount": f'{row["amount_cents"] / 100:.2f}',
                       "provider": row["provider"], "quality": row["quality"],
                       "source": row["source"], "updated_at": row["updated_at"]}
                      for row in rows]}


def count_bills(user_id: str = OWNER, category: str | None = None, period: str | None = None) -> int:
    sql = "SELECT COUNT(*) AS n FROM bills WHERE user_id=?"
    params: list[Any] = [user_id]
    if category is not None:
        sql += " AND category=?"
        params.append(category)
    if period is not None:
        sql += " AND period=?"
        params.append(period)
    with open_db() as db:
        row = db.fetchone(sql, tuple(params))
    return int(row["n"]) if row else 0

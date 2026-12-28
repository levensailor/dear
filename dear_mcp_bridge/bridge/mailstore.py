"""Account tiles, Gmail connection, and month-by-month statement amounts."""
from __future__ import annotations

import hashlib
import re
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation
from typing import Any

from . import crypto, store

NOTE_ID = re.compile(r"^[A-F0-9-]{8,80}$")
LAST4 = re.compile(r"^\d{4}$")
PERIOD = store.PERIOD


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _period_ok(period: str) -> bool:
    if not PERIOD.fullmatch(period):
        return False
    return period <= datetime.now(timezone.utc).strftime("%Y-%m")


def _clean_accounts(rows: list[Any]) -> list[dict[str, str]]:
    if len(rows) > 40:
        raise ValueError("invalid accounts")
    cleaned: list[dict[str, str]] = []
    seen: set[str] = set()
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("invalid accounts")
        note_id = str(row.get("id") or "").upper()
        title = " ".join(str(row.get("title") or "").split())
        provider = " ".join(str(row.get("provider") or "").split())
        last4 = str(row.get("account_last4") or "")
        if not NOTE_ID.fullmatch(note_id) or note_id in seen:
            raise ValueError("invalid accounts")
        if not title or len(title) > 80 or not title.isprintable():
            raise ValueError("invalid accounts")
        if len(provider) > 100 or (provider and not provider.isprintable()):
            raise ValueError("invalid accounts")
        if last4 and not LAST4.fullmatch(last4):
            raise ValueError("invalid accounts")
        seen.add(note_id)
        cleaned.append({
            "note_id": note_id, "title": title, "provider": provider, "account_last4": last4,
        })
    return cleaned


def replace_accounts(rows: list[Any], user_id: str = store.OWNER) -> int:
    cleaned = _clean_accounts(rows)
    updated = _now()
    with store.open_db() as db:
        db.execute("DELETE FROM mail_accounts WHERE user_id=?", (user_id,))
        for row in cleaned:
            db.execute("""INSERT INTO mail_accounts
               (user_id, note_id, title, provider, account_last4, updated_at)
               VALUES (?, ?, ?, ?, ?, ?)""",
                       (user_id, row["note_id"], row["title"], row["provider"], row["account_last4"], updated))
    return len(cleaned)


def accounts(user_id: str = store.OWNER) -> list[dict[str, str]]:
    with store.open_db() as db:
        rows = db.fetchall(
            "SELECT note_id, title, provider, account_last4 FROM mail_accounts WHERE user_id=? ORDER BY title",
            (user_id,))
    return [{
        "note_id": row["note_id"], "title": row["title"],
        "provider": row["provider"], "account_last4": row["account_last4"],
    } for row in rows]


def save_connection(refresh_token: str, email: str, user_id: str = store.OWNER) -> None:
    if len(refresh_token) < 20 or len(refresh_token) > 512:
        raise ValueError("invalid connection")
    address = email.strip()
    if len(address) > 200 or any(ord(ch) < 32 or ord(ch) > 126 for ch in address):
        raise ValueError("invalid connection")
    sealed = crypto.encrypt(refresh_token)
    updated = _now()
    with store.open_db() as db:
        db.execute("""INSERT INTO gmail_connection
           (user_id, refresh_token, email, scan_enabled, updated_at)
           VALUES (?, ?, ?, 0, ?)
           ON CONFLICT(user_id) DO UPDATE SET
             refresh_token=excluded.refresh_token,
             email=excluded.email,
             updated_at=excluded.updated_at""",
                   (user_id, sealed, address, updated))


def set_enabled(enabled: bool, user_id: str = store.OWNER) -> None:
    flag = 1 if enabled else 0
    updated = _now()
    with store.open_db() as db:
        row = db.fetchone("SELECT user_id FROM gmail_connection WHERE user_id=?", (user_id,))
        if row is None:
            db.execute("""INSERT INTO gmail_connection
               (user_id, refresh_token, email, scan_enabled, updated_at)
               VALUES (?, '', '', ?, ?)""", (user_id, flag, updated))
        else:
            db.execute(
                "UPDATE gmail_connection SET scan_enabled=?, updated_at=? WHERE user_id=?",
                (flag, updated, user_id))


def status(user_id: str = store.OWNER) -> dict[str, Any]:
    with store.open_db() as db:
        row = db.fetchone(
            "SELECT refresh_token, email, scan_enabled FROM gmail_connection WHERE user_id=?",
            (user_id,))
    if row is None:
        return {"connected": False, "email": "", "enabled": False}
    return {
        "connected": bool(row["refresh_token"]),
        "email": row["email"] or "",
        "enabled": bool(int(row["scan_enabled"])),
    }


def refresh_token(user_id: str = store.OWNER) -> str:
    with store.open_db() as db:
        row = db.fetchone("SELECT refresh_token FROM gmail_connection WHERE user_id=?", (user_id,))
    if row is None or not row["refresh_token"]:
        return ""
    return crypto.decrypt(row["refresh_token"])


def save_statement(note_id: str, period: str, amount: str, user_id: str = store.OWNER) -> None:
    save_statements([(note_id, period, amount)], user_id=user_id)


def save_statements(statements: list[tuple[str, str, str]], user_id: str = store.OWNER) -> None:
    """Save one scan's statements in a single transaction, preserving order."""
    updated = _now()
    rows: list[tuple[str, str, str, int, str]] = []
    for note_id, period, amount in statements:
        if not _period_ok(period):
            continue
        try:
            value = Decimal(amount)
            if not value.is_finite() or value < 0 or value > 100_000:
                continue
            cents = int(value * 100)
        except (InvalidOperation, ValueError):
            continue
        if cents < 0 or cents > 10_000_000:
            continue
        rows.append((user_id, note_id, period, cents, updated))
    if not rows:
        return
    with store.open_db() as db:
        for row in rows:
            db.execute("""INSERT INTO statements
               (user_id, note_id, period, amount_cents, updated_at)
               VALUES (?, ?, ?, ?, ?)
               ON CONFLICT(user_id, note_id, period) DO UPDATE SET
                 amount_cents=excluded.amount_cents,
                 updated_at=excluded.updated_at""", row)


def history(user_id: str = store.OWNER) -> dict[str, Any]:
    with store.open_db() as db:
        rows = db.fetchall(
            """SELECT note_id, period, amount_cents FROM statements
               WHERE user_id=? ORDER BY note_id, period""",
            (user_id,))
    grouped: dict[str, list[dict[str, str]]] = {}
    for row in rows:
        months = grouped.setdefault(row["note_id"], [])
        if len(months) >= 120:
            months.pop(0)
        months.append({"period": row["period"], "amount": f'{row["amount_cents"] / 100:.2f}'})
    return {
        "schema_version": 2,
        "accounts": [{"note_id": note_id, "months": months} for note_id, months in grouped.items()],
    }


def put_state(state: str) -> None:
    digest = hashlib.sha256(state.encode("utf-8")).hexdigest()
    expires = (datetime.now(timezone.utc) + timedelta(minutes=10)).isoformat()
    now = _now()
    with store.open_db() as db:
        db.execute("DELETE FROM gmail_states WHERE expires_at < ?", (now,))
        db.execute("INSERT INTO gmail_states (state_hash, expires_at) VALUES (?, ?)", (digest, expires))


def take_state(state: str) -> bool:
    if not state or len(state) > 200:
        return False
    digest = hashlib.sha256(state.encode("utf-8")).hexdigest()
    now = _now()
    with store.open_db() as db:
        claimed = db.execute(
            "DELETE FROM gmail_states WHERE state_hash=? AND expires_at >= ?", (digest, now))
        return claimed.rowcount == 1

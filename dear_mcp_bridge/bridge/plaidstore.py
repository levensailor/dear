"""Per-user Plaid Items, accounts, transactions, and recurring streams."""
from __future__ import annotations

import hashlib
import re
from datetime import datetime, timezone
from typing import Any

from . import crypto, store

NOTE_ID = re.compile(r"^[A-F0-9-]{8,80}$")
LAST4 = re.compile(r"^\d{4}$")
STATUSES = {"ok", "login_required", "pending_disconnect"}


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _cents(amount: Any) -> int | None:
    if amount is None:
        return None
    try:
        value = float(amount)
    except (TypeError, ValueError):
        return None
    if value != value:  # NaN
        return None
    return int(round(value * 100))


def _money(cents: int | None) -> str:
    if cents is None:
        return ""
    return f"{cents / 100:.2f}"


def save_link(link_token: str, user_id: str, lifetime: int = 1800) -> None:
    digest = hashlib.sha256(link_token.encode("utf-8")).hexdigest()
    expires = datetime.fromtimestamp(datetime.now(timezone.utc).timestamp() + lifetime, timezone.utc).isoformat()
    with store.open_db() as db:
        db.execute(
            "INSERT INTO plaid_link_sessions (link_token_hash, user_id, expires_at) VALUES (?, ?, ?) "
            "ON CONFLICT(link_token_hash) DO UPDATE SET user_id=excluded.user_id, expires_at=excluded.expires_at",
            (digest, user_id, expires),
        )


def user_for_link(link_token: str) -> str:
    digest = hashlib.sha256(link_token.encode("utf-8")).hexdigest()
    with store.open_db() as db:
        row = db.fetchone("SELECT user_id, expires_at FROM plaid_link_sessions WHERE link_token_hash=?", (digest,))
    if not row:
        return ""
    if row["expires_at"] < _now():
        return ""
    return str(row["user_id"])


def save_item(user_id: str, item_id: str, access_token: str, institution_id: str, institution_name: str) -> None:
    if not user_id or not item_id or len(access_token) < 8:
        raise ValueError("invalid item")
    encrypted = crypto.encrypt(access_token)
    with store.open_db() as db:
        db.execute(
            """INSERT INTO plaid_items
               (user_id, item_id, access_token, institution_id, institution_name, cursor, status, updated_at)
               VALUES (?, ?, ?, ?, ?, '', 'ok', ?)
               ON CONFLICT(user_id, item_id) DO UPDATE SET
                 access_token=excluded.access_token,
                 institution_id=excluded.institution_id,
                 institution_name=excluded.institution_name,
                 status='ok',
                 updated_at=excluded.updated_at""",
            (user_id, item_id, encrypted, institution_id[:80], institution_name[:80], _now()),
        )


def items(user_id: str) -> list[dict[str, str]]:
    with store.open_db() as db:
        rows = db.fetchall(
            "SELECT item_id, access_token, institution_id, institution_name, cursor, status FROM plaid_items WHERE user_id=? ORDER BY institution_name",
            (user_id,),
        )
    out = []
    for row in rows:
        token = crypto.decrypt(row["access_token"])
        if not token:
            continue
        out.append({
            "item_id": row["item_id"],
            "access_token": token,
            "institution_id": row["institution_id"],
            "institution_name": row["institution_name"],
            "cursor": row["cursor"],
            "status": row["status"],
        })
    return out


def item_by_id(item_id: str) -> dict[str, str] | None:
    with store.open_db() as db:
        row = db.fetchone(
            "SELECT user_id, item_id, access_token, cursor, status FROM plaid_items WHERE item_id=?",
            (item_id,),
        )
    if not row:
        return None
    token = crypto.decrypt(row["access_token"])
    if not token:
        return None
    return {
        "user_id": row["user_id"],
        "item_id": row["item_id"],
        "access_token": token,
        "cursor": row["cursor"],
        "status": row["status"],
    }


def all_items() -> list[dict[str, str]]:
    with store.open_db() as db:
        rows = db.fetchall("SELECT user_id, item_id FROM plaid_items")
    found = []
    for row in rows:
        item = item_by_id(row["item_id"])
        if item:
            found.append(item)
    return found


def set_cursor(user_id: str, item_id: str, cursor: str) -> None:
    with store.open_db() as db:
        db.execute(
            "UPDATE plaid_items SET cursor=?, updated_at=? WHERE user_id=? AND item_id=?",
            (cursor, _now(), user_id, item_id),
        )


def set_status(item_id: str, status: str) -> None:
    if status not in STATUSES:
        return
    with store.open_db() as db:
        db.execute("UPDATE plaid_items SET status=?, updated_at=? WHERE item_id=?", (status, _now(), item_id))


def replace_accounts(user_id: str, item_id: str, rows: list[dict[str, Any]]) -> None:
    with store.open_db() as db:
        db.execute("DELETE FROM plaid_accounts WHERE user_id=? AND item_id=?", (user_id, item_id))
        for row in rows:
            account_id = str(row.get("account_id") or "")
            if not account_id:
                continue
            balances = row.get("balances") if isinstance(row.get("balances"), dict) else {}
            db.execute(
                """INSERT INTO plaid_accounts
                   (user_id, item_id, account_id, name, official_name, mask, type, subtype,
                    current_cents, available_cents, limit_cents, iso_currency)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (
                    user_id, item_id, account_id,
                    str(row.get("name") or "")[:80],
                    str(row.get("official_name") or "")[:80],
                    str(row.get("mask") or "")[:8],
                    str(row.get("type") or "")[:32],
                    str(row.get("subtype") or "")[:32],
                    _cents(balances.get("current")),
                    _cents(balances.get("available")),
                    _cents(balances.get("limit")),
                    str(balances.get("iso_currency_code") or "USD")[:8],
                ),
            )


def apply_transactions(user_id: str, item_id: str, added: list[dict[str, Any]], modified: list[dict[str, Any]], removed: list[dict[str, Any]]) -> None:
    with store.open_db() as db:
        for row in removed:
            tx_id = str(row.get("transaction_id") or "")
            if tx_id:
                db.execute("DELETE FROM plaid_transactions WHERE user_id=? AND transaction_id=?", (user_id, tx_id))
        for row in added + modified:
            tx_id = str(row.get("transaction_id") or "")
            date = str(row.get("date") or "")
            cents = _cents(row.get("amount"))
            if not tx_id or not date or cents is None:
                continue
            category = ""
            pfc = row.get("personal_finance_category")
            if isinstance(pfc, dict):
                category = str(pfc.get("primary") or "")[:64]
            db.execute(
                """INSERT INTO plaid_transactions
                   (user_id, transaction_id, item_id, account_id, date, amount_cents, merchant, name, category, pending)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                   ON CONFLICT(user_id, transaction_id) DO UPDATE SET
                     item_id=excluded.item_id, account_id=excluded.account_id, date=excluded.date,
                     amount_cents=excluded.amount_cents, merchant=excluded.merchant, name=excluded.name,
                     category=excluded.category, pending=excluded.pending""",
                (
                    user_id, tx_id, item_id, str(row.get("account_id") or ""),
                    date[:10], cents,
                    str(row.get("merchant_name") or "")[:80],
                    str(row.get("name") or "")[:120],
                    category,
                    1 if row.get("pending") else 0,
                ),
            )


def replace_recurring(user_id: str, item_id: str, streams: list[dict[str, Any]]) -> None:
    with store.open_db() as db:
        db.execute("DELETE FROM plaid_recurring WHERE user_id=? AND item_id=?", (user_id, item_id))
        for row in streams:
            stream_id = str(row.get("stream_id") or "")
            if not stream_id:
                continue
            last = row.get("last_amount") if isinstance(row.get("last_amount"), dict) else {}
            cents = _cents(last.get("amount") if last else row.get("last_amount"))
            if cents is None:
                continue
            category = ""
            pfc = row.get("personal_finance_category")
            if isinstance(pfc, dict):
                category = str(pfc.get("primary") or "")[:64]
            db.execute(
                """INSERT INTO plaid_recurring
                   (user_id, stream_id, item_id, merchant, description, frequency, last_amount_cents,
                    last_date, predicted_next_date, is_active, category)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (
                    user_id, stream_id, item_id,
                    str(row.get("merchant_name") or "")[:80],
                    str(row.get("description") or "")[:120],
                    str(row.get("frequency") or "")[:32],
                    abs(cents),
                    str(row.get("last_date") or "")[:10],
                    str(row.get("predicted_next_date") or "")[:10],
                    1 if row.get("is_active", True) else 0,
                    category,
                ),
            )


def remove_item(user_id: str, item_id: str) -> None:
    with store.open_db() as db:
        db.execute("DELETE FROM plaid_hidden_accounts WHERE user_id=? AND item_id=?", (user_id, item_id))
        db.execute("DELETE FROM plaid_accounts WHERE user_id=? AND item_id=?", (user_id, item_id))
        db.execute("DELETE FROM plaid_transactions WHERE user_id=? AND item_id=?", (user_id, item_id))
        db.execute("DELETE FROM plaid_recurring WHERE user_id=? AND item_id=?", (user_id, item_id))
        db.execute("DELETE FROM plaid_items WHERE user_id=? AND item_id=?", (user_id, item_id))


def item_for_account(user_id: str, account_id: str) -> str:
    if not user_id or not account_id:
        return ""
    with store.open_db() as db:
        row = db.fetchone(
            "SELECT item_id FROM plaid_accounts WHERE user_id=? AND account_id=?",
            (user_id, account_id),
        )
        hidden = db.fetchone(
            "SELECT account_id FROM plaid_hidden_accounts WHERE user_id=? AND account_id=?",
            (user_id, account_id),
        )
    if not row or hidden:
        return ""
    return str(row["item_id"])


def visible_account_ids(user_id: str, item_id: str) -> list[str]:
    with store.open_db() as db:
        rows = db.fetchall(
            """SELECT account_id FROM plaid_accounts
               WHERE user_id=? AND item_id=?
               AND account_id NOT IN (
                 SELECT account_id FROM plaid_hidden_accounts WHERE user_id=?
               )""",
            (user_id, item_id, user_id),
        )
    return [str(row["account_id"]) for row in rows]


def hide_account(user_id: str, item_id: str, account_id: str) -> None:
    with store.open_db() as db:
        db.execute(
            "INSERT INTO plaid_hidden_accounts (user_id, item_id, account_id) VALUES (?, ?, ?) "
            "ON CONFLICT(user_id, account_id) DO NOTHING",
            (user_id, item_id, account_id),
        )
        db.execute(
            "DELETE FROM plaid_transactions WHERE user_id=? AND account_id=?",
            (user_id, account_id),
        )


def _fold(value: str) -> str:
    return re.sub(r"[^a-z0-9]", "", value.casefold())


def _phrase_in(haystack: str, needle: str) -> bool:
    left, right = _fold(haystack), _fold(needle)
    if not left or not right:
        return False
    return right in left or left in right


def match_months(user_id: str, tiles: list[dict[str, str]]) -> list[dict[str, Any]]:
    with store.open_db() as db:
        hidden = {
            row["account_id"]
            for row in db.fetchall("SELECT account_id FROM plaid_hidden_accounts WHERE user_id=?", (user_id,))
        }
        txs = db.fetchall(
            "SELECT account_id, date, amount_cents, merchant, name, pending FROM plaid_transactions WHERE user_id=?",
            (user_id,),
        )
        accounts = {
            row["account_id"]: row["mask"]
            for row in db.fetchall("SELECT account_id, mask FROM plaid_accounts WHERE user_id=?", (user_id,))
        }
    months: list[dict[str, Any]] = []
    for tile in tiles:
        note_id = tile["note_id"]
        provider = tile["provider"] or tile["title"]
        last4 = tile["account_last4"]
        by_period: dict[str, set[int]] = {}
        for tx in txs:
            if tx["pending"] or tx["amount_cents"] <= 0 or tx["account_id"] in hidden:
                continue
            text = f"{tx['merchant']} {tx['name']}"
            if not (_phrase_in(text, provider) or _phrase_in(text, tile["title"])):
                continue
            mask = accounts.get(tx["account_id"], "")
            if last4 and mask and last4 != mask[-4:]:
                continue
            period = str(tx["date"])[:7]
            by_period.setdefault(period, set()).add(tx["amount_cents"])
        points = []
        for period, amounts in sorted(by_period.items()):
            if len(amounts) != 1:
                continue
            points.append({"period": period, "amount": _money(next(iter(amounts)))})
        months.append({"note_id": note_id, "months": points})
    return months


def snapshot(user_id: str, tiles: list[dict[str, str]]) -> dict[str, Any]:
    with store.open_db() as db:
        item_rows = db.fetchall(
            "SELECT item_id, institution_name, status FROM plaid_items WHERE user_id=? ORDER BY institution_name",
            (user_id,),
        )
        hidden = {
            row["account_id"]
            for row in db.fetchall("SELECT account_id FROM plaid_hidden_accounts WHERE user_id=?", (user_id,))
        }
        account_rows = [
            row for row in db.fetchall(
                "SELECT item_id, account_id, name, mask, type, subtype, current_cents, available_cents, limit_cents, iso_currency "
                "FROM plaid_accounts WHERE user_id=? ORDER BY name",
                (user_id,),
            )
            if row["account_id"] not in hidden
        ]
        recurring = db.fetchall(
            "SELECT stream_id, merchant, description, frequency, last_amount_cents, last_date, predicted_next_date, is_active, category "
            "FROM plaid_recurring WHERE user_id=? AND is_active=1 ORDER BY predicted_next_date, merchant",
            (user_id,),
        )
        month = datetime.now(timezone.utc).strftime("%Y-%m")
        spend_rows = db.fetchall(
            "SELECT category, SUM(amount_cents) AS total FROM plaid_transactions "
            "WHERE user_id=? AND pending=0 AND amount_cents>0 AND date LIKE ? "
            "AND account_id NOT IN (SELECT account_id FROM plaid_hidden_accounts WHERE user_id=?) "
            "GROUP BY category",
            (user_id, month + "%", user_id),
        )
    visible_items = {row["item_id"] for row in account_rows}
    item_rows = [row for row in item_rows if row["item_id"] in visible_items]
    matched_names = {(tile["provider"] or tile["title"]).casefold() for tile in tiles}
    subscriptions = []
    upcoming = []
    for row in recurring:
        merchant = row["merchant"] or row["description"]
        entry = {
            "stream_id": row["stream_id"],
            "merchant": merchant,
            "amount": _money(row["last_amount_cents"]),
            "frequency": row["frequency"],
            "last_date": row["last_date"],
            "predicted_next_date": row["predicted_next_date"],
            "category": row["category"],
        }
        upcoming.append(entry)
        if merchant.casefold() not in matched_names:
            subscriptions.append(entry)
    spending = [
        {"category": row["category"] or "OTHER", "amount": _money(int(row["total"] or 0))}
        for row in spend_rows if row["total"]
    ]
    spending.sort(key=lambda item: item["category"])
    return {
        "items": [{"item_id": row["item_id"], "institution": row["institution_name"], "status": row["status"]} for row in item_rows],
        "accounts": [{
            "item_id": row["item_id"],
            "account_id": row["account_id"],
            "name": row["name"],
            "mask": row["mask"],
            "type": row["type"],
            "subtype": row["subtype"],
            "current": _money(row["current_cents"]),
            "available": _money(row["available_cents"]),
            "limit": _money(row["limit_cents"] if "limit_cents" in row.keys() else None),
            "currency": row["iso_currency"],
        } for row in account_rows],
        "upcoming": upcoming,
        "subscriptions": subscriptions,
        "spending": spending,
        "months": match_months(user_id, tiles),
        "reconnect": any(row["status"] != "ok" for row in item_rows),
    }


def clean_tiles(rows: list[Any]) -> list[dict[str, str]]:
    if not isinstance(rows, list) or len(rows) > 80:
        raise ValueError("invalid accounts")
    cleaned: list[dict[str, str]] = []
    seen: set[str] = set()
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("invalid accounts")
        note_id = str(row.get("id") or row.get("note_id") or "").upper()
        title = " ".join(str(row.get("title") or "").split())
        provider = " ".join(str(row.get("provider") or "").split())
        last4 = str(row.get("account_last4") or "")
        if not NOTE_ID.fullmatch(note_id) or note_id in seen:
            raise ValueError("invalid accounts")
        if not title or len(title) > 80:
            raise ValueError("invalid accounts")
        if last4 and not LAST4.fullmatch(last4):
            raise ValueError("invalid accounts")
        seen.add(note_id)
        cleaned.append({"note_id": note_id, "title": title, "provider": provider, "account_last4": last4})
    return cleaned

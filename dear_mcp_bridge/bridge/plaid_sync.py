"""Link, exchange, sync, recurring, and unlink against Plaid."""
from __future__ import annotations

import os
from typing import Any

from . import log as bill_log, plaid_api, plaidstore

WEB_REDIRECT = "https://my.dearnotes.app/plaid/oauth"
DONE_REDIRECT = "https://my.dearnotes.app/plaid/done"
NATIVE_DONE = "dear://plaid/done"


def _redirect(platform: str) -> str:
    if platform == "native":
        return os.environ.get("PLAID_NATIVE_REDIRECT", DONE_REDIRECT).strip() or DONE_REDIRECT
    return os.environ.get("PLAID_WEB_REDIRECT", WEB_REDIRECT).strip() or WEB_REDIRECT


def create_link_token(user_id: str, platform: str, item_id: str = "") -> dict[str, str]:
    payload: dict[str, Any] = {
        "client_name": "Dear",
        "country_codes": ["US"],
        "language": "en",
        "user": {"client_user_id": user_id},
        "webhook": plaid_api.webhook_url() or None,
        "redirect_uri": _redirect(platform),
    }
    if payload["webhook"] is None:
        del payload["webhook"]
    if item_id:
        found = next((row for row in plaidstore.items(user_id) if row["item_id"] == item_id), None)
        if not found:
            raise ValueError("unknown item")
        payload["access_token"] = found["access_token"]
    else:
        payload["products"] = ["transactions"]
        payload["transactions"] = {"days_requested": 180}
    if platform == "native":
        payload["hosted_link"] = {
            "completion_redirect_uri": NATIVE_DONE,
            "is_mobile_app": True,
        }
    data = plaid_api.call("/link/token/create", payload)
    link_token = str(data.get("link_token") or "")
    if not link_token:
        raise plaid_api.PlaidError("invalid_response")
    plaidstore.save_link(link_token, user_id)
    return {
        "link_token": link_token,
        "hosted_link_url": str(data.get("hosted_link_url") or ""),
        "expiration": str(data.get("expiration") or ""),
    }


def exchange(user_id: str, public_token: str, institution_id: str = "", institution_name: str = "") -> str:
    data = plaid_api.call("/item/public_token/exchange", {"public_token": public_token})
    access = str(data.get("access_token") or "")
    item_id = str(data.get("item_id") or "")
    if not access or not item_id:
        raise plaid_api.PlaidError("invalid_response")
    if not institution_name:
        try:
            item = plaid_api.call("/item/get", {"access_token": access})
            institution_id = str((item.get("item") or {}).get("institution_id") or institution_id)
        except plaid_api.PlaidError:
            pass
        if institution_id and not institution_name:
            try:
                inst = plaid_api.call("/institutions/get_by_id", {
                    "institution_id": institution_id, "country_codes": ["US"],
                })
                institution_name = str((inst.get("institution") or {}).get("name") or "")
            except plaid_api.PlaidError:
                institution_name = institution_id
    plaidstore.save_item(user_id, item_id, access, institution_id, institution_name or "Bank")
    sync_item(user_id, item_id)
    return item_id


def complete_link(user_id: str, link_token: str) -> str:
    owner = plaidstore.user_for_link(link_token)
    if owner != user_id:
        raise ValueError("unknown link")
    data = plaid_api.call("/link/token/get", {"link_token": link_token})
    sessions = data.get("link_sessions") if isinstance(data.get("link_sessions"), list) else []
    public = ""
    institution_id = ""
    institution_name = ""
    for session in sessions:
        if not isinstance(session, dict):
            continue
        results = session.get("results") if isinstance(session.get("results"), dict) else {}
        adds = results.get("item_add_results") if isinstance(results.get("item_add_results"), list) else []
        for add in adds:
            if isinstance(add, dict) and add.get("public_token"):
                public = str(add["public_token"])
                inst = add.get("institution") if isinstance(add.get("institution"), dict) else {}
                institution_id = str(inst.get("institution_id") or "")
                institution_name = str(inst.get("name") or "")
    if not public:
        return ""
    return exchange(user_id, public, institution_id, institution_name)


def sync_item(user_id: str, item_id: str) -> None:
    found = next((row for row in plaidstore.items(user_id) if row["item_id"] == item_id), None)
    if not found:
        return
    access = found["access_token"]
    try:
        accounts = plaid_api.call("/accounts/get", {"access_token": access})
        plaidstore.replace_accounts(user_id, item_id, accounts.get("accounts") or [])
        cursor = found["cursor"]
        added: list[dict[str, Any]] = []
        modified: list[dict[str, Any]] = []
        removed: list[dict[str, Any]] = []
        while True:
            page = plaid_api.call("/transactions/sync", {
                "access_token": access,
                **({"cursor": cursor} if cursor else {}),
                "count": 500,
            })
            added.extend(page.get("added") or [])
            modified.extend(page.get("modified") or [])
            removed.extend(page.get("removed") or [])
            cursor = str(page.get("next_cursor") or cursor)
            if not page.get("has_more"):
                break
        plaidstore.apply_transactions(user_id, item_id, added, modified, removed)
        plaidstore.set_cursor(user_id, item_id, cursor)
        try:
            recurring = plaid_api.call("/transactions/recurring/get", {"access_token": access})
            streams = list(recurring.get("outflow_streams") or [])
            plaidstore.replace_recurring(user_id, item_id, streams)
        except plaid_api.PlaidError:
            bill_log.log.info("plaid recurring skipped")
        plaidstore.set_status(item_id, "ok")
        bill_log.log.info("plaid sync items=1 added=%s", len(added))
    except plaid_api.PlaidError as error:
        if error.code in {"ITEM_LOGIN_REQUIRED", "PENDING_DISCONNECT"}:
            status = "login_required" if error.code == "ITEM_LOGIN_REQUIRED" else "pending_disconnect"
            plaidstore.set_status(item_id, status)
        bill_log.log.info("plaid sync failed")
        raise


def sync_user(user_id: str) -> None:
    for row in plaidstore.items(user_id):
        try:
            sync_item(user_id, row["item_id"])
        except plaid_api.PlaidError:
            continue


def sync_all() -> int:
    count = 0
    for row in plaidstore.all_items():
        try:
            sync_item(row["user_id"], row["item_id"])
            count += 1
        except plaid_api.PlaidError:
            continue
    return count


def hide_account(user_id: str, account_id: str) -> None:
    item_id = plaidstore.item_for_account(user_id, account_id)
    if not item_id:
        raise ValueError("unknown account")
    remaining = plaidstore.visible_account_ids(user_id, item_id)
    if account_id not in remaining:
        raise ValueError("unknown account")
    if len(remaining) == 1:
        unlink(user_id, item_id)
        return
    plaidstore.hide_account(user_id, item_id, account_id)


def unlink(user_id: str, item_id: str) -> None:
    found = next((row for row in plaidstore.items(user_id) if row["item_id"] == item_id), None)
    if not found:
        raise ValueError("unknown item")
    try:
        plaid_api.call("/item/remove", {"access_token": found["access_token"]})
    except plaid_api.PlaidError:
        bill_log.log.info("plaid remove skipped")
    plaidstore.remove_item(user_id, item_id)


def handle_webhook(payload: dict[str, Any]) -> None:
    kind = str(payload.get("webhook_type") or "")
    code = str(payload.get("webhook_code") or "")
    if kind == "LINK" and code == "SESSION_FINISHED":
        link_token = str(payload.get("link_token") or "")
        user_id = plaidstore.user_for_link(link_token)
        tokens = payload.get("public_tokens") if isinstance(payload.get("public_tokens"), list) else []
        if user_id and tokens:
            exchange(user_id, str(tokens[0]))
        return
    item_id = str(payload.get("item_id") or "")
    found = plaidstore.item_by_id(item_id) if item_id else None
    if not found:
        return
    if kind == "ITEM" and code in {"ERROR", "PENDING_EXPIRATION", "PENDING_DISCONNECT"}:
        error = payload.get("error") if isinstance(payload.get("error"), dict) else {}
        err = str(error.get("error_code") or code)
        if err == "ITEM_LOGIN_REQUIRED" or code == "PENDING_EXPIRATION":
            plaidstore.set_status(item_id, "login_required")
        elif code == "PENDING_DISCONNECT":
            plaidstore.set_status(item_id, "pending_disconnect")
        return
    if code in {"SYNC_UPDATES_AVAILABLE", "RECURRING_TRANSACTIONS_UPDATE", "DEFAULT_UPDATE"}:
        try:
            sync_item(found["user_id"], item_id)
        except plaid_api.PlaidError:
            return

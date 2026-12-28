"""Gmail read calls. Message bodies and PDFs stay in memory for the match, then are dropped."""
from __future__ import annotations

import base64
import os
import re
from email.utils import parsedate_to_datetime
from html import unescape
from datetime import timezone

import httpx

from . import pdftext
from .log import log
from .match import Mail, chosen_amount, search_query

SCOPE = "https://www.googleapis.com/auth/gmail.readonly"
TOKEN_URL = "https://oauth2.googleapis.com/token"
AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
GMAIL = "https://gmail.googleapis.com/gmail/v1/users/me"


class ScanError(Exception):
    pass


def client_id() -> str:
    return os.environ.get("GOOGLE_CLIENT_ID", "")


def client_secret() -> str:
    return os.environ.get("GOOGLE_CLIENT_SECRET", "")


def redirect_uri(issuer: str) -> str:
    return issuer.rstrip("/") + "/gmail/callback"


def _b64(value: str) -> bytes:
    pad = "=" * (-len(value) % 4)
    return base64.urlsafe_b64decode(value + pad)


def _json(response: httpx.Response) -> dict:
    if response.status_code != 200:
        log.info("gmail status=%s", response.status_code)
        raise ScanError("gmail")
    try:
        body = response.json()
    except ValueError as error:
        raise ScanError("gmail") from error
    if not isinstance(body, dict):
        raise ScanError("gmail")
    return body


def exchange(code: str, issuer: str) -> tuple[str, str]:
    if not client_id() or not client_secret() or not code:
        raise ScanError("gmail")
    try:
        token = httpx.post(TOKEN_URL, data={
            "code": code,
            "client_id": client_id(),
            "client_secret": client_secret(),
            "redirect_uri": redirect_uri(issuer),
            "grant_type": "authorization_code",
        }, timeout=20)
        access_body = _json(token)
        refresh = access_body.get("refresh_token")
        access = access_body.get("access_token")
        if not isinstance(refresh, str) or not isinstance(access, str):
            raise ScanError("gmail")
        profile = httpx.get(f"{GMAIL}/profile", headers={"Authorization": f"Bearer {access}"}, timeout=20)
        email = _json(profile).get("emailAddress")
    except httpx.HTTPError as error:
        raise ScanError("gmail") from error
    return refresh, email if isinstance(email, str) else ""


def _access(refresh: str) -> str:
    try:
        response = httpx.post(TOKEN_URL, data={
            "client_id": client_id(),
            "client_secret": client_secret(),
            "refresh_token": refresh,
            "grant_type": "refresh_token",
        }, timeout=20)
        access = _json(response).get("access_token")
    except httpx.HTTPError as error:
        raise ScanError("gmail") from error
    if not isinstance(access, str) or not access:
        raise ScanError("gmail")
    return access


def _plain(html: str) -> str:
    text = re.sub(r"(?is)<(script|style)\b.*?>.*?</\1>", " ", html)
    text = re.sub(r"(?s)<[^>]+>", " ", text)
    return unescape(text)


def _walk(part: dict, plain: list[str], html: list[str], pdfs: list[tuple[str, int]],
          text_files: list[tuple[str, str, int]]) -> None:
    mime = str(part.get("mimeType") or "")
    body = part.get("body") if isinstance(part.get("body"), dict) else {}
    data = body.get("data")
    size = body.get("size") if isinstance(body.get("size"), int) else 0
    if mime == "text/plain" and isinstance(data, str):
        plain.append(_b64(data).decode("utf-8", errors="replace"))
    elif mime == "text/html" and isinstance(data, str):
        html.append(_plain(_b64(data).decode("utf-8", errors="replace")))
    elif mime in {"text/plain", "text/html"} and isinstance(body.get("attachmentId"), str):
        text_files.append((mime, body["attachmentId"], size))
    elif mime == "application/pdf" and isinstance(body.get("attachmentId"), str):
        pdfs.append((body["attachmentId"], size))
    for child in part.get("parts") or []:
        if isinstance(child, dict):
            _walk(child, plain, html, pdfs, text_files)


def _header(payload: dict, name: str) -> str:
    for row in payload.get("headers") or []:
        if isinstance(row, dict) and str(row.get("name") or "").lower() == name:
            return str(row.get("value") or "")
    return ""


def _month(value: str) -> str:
    try:
        when = parsedate_to_datetime(value)
    except (TypeError, ValueError, IndexError, OverflowError):
        return ""
    if when is None:
        return ""
    if when.tzinfo is None:
        when = when.replace(tzinfo=timezone.utc)
    return when.astimezone(timezone.utc).strftime("%Y-%m")


def _attachment(access: str, message_id: str, attachment_id: str) -> bytes:
    try:
        response = httpx.get(
            f"{GMAIL}/messages/{message_id}/attachments/{attachment_id}",
            headers={"Authorization": f"Bearer {access}"}, timeout=20)
        data = _json(response).get("data")
    except httpx.HTTPError as error:
        raise ScanError("gmail") from error
    if not isinstance(data, str):
        return b""
    return _b64(data)


def _message(access: str, message_id: str) -> Mail | None:
    try:
        return _read_message(access, message_id)
    except (ValueError, TypeError, RecursionError) as error:
        log.info("gmail message invalid: %s", type(error).__name__)
        raise ScanError("gmail") from error


def _read_message(access: str, message_id: str) -> Mail | None:
    try:
        response = httpx.get(
            f"{GMAIL}/messages/{message_id}",
            headers={"Authorization": f"Bearer {access}"},
            params={"format": "full"}, timeout=20)
        payload = _json(response).get("payload")
    except httpx.HTTPError as error:
        raise ScanError("gmail") from error
    if not isinstance(payload, dict):
        return None
    plain: list[str] = []
    html: list[str] = []
    pdfs: list[tuple[str, int]] = []
    text_files: list[tuple[str, str, int]] = []
    _walk(payload, plain, html, pdfs, text_files)
    if not plain and not html:
        for mime, attachment_id, size in text_files:
            if not 0 < size <= 1_000_000:
                continue
            raw = _attachment(access, message_id, attachment_id).decode("utf-8", errors="replace")
            if mime == "text/plain":
                plain.append(raw)
            else:
                html.append(_plain(raw))
            if plain:
                break
    body = "\n".join(plain) if plain else "\n".join(html)
    month = _month(_header(payload, "date"))
    if not month:
        return None
    pdf_text = ""
    if chosen_amount(body) is None and len(pdfs) == 1 and 0 < pdfs[0][1] <= 5_000_000:
        pdf_text = pdftext.text_from_pdf(_attachment(access, message_id, pdfs[0][0]))
    return Mail(
        sender=_header(payload, "from"), subject=_header(payload, "subject"),
        body=body, month=month, pdf_text=pdf_text, pdf_count=len(pdfs))


def collect(refresh: str, accounts: list[dict]) -> list[Mail]:
    if not refresh or not client_id() or not client_secret():
        raise ScanError("gmail")
    access = _access(refresh)
    seen: set[str] = set()
    found: list[Mail] = []
    searched: set[str] = set()
    for account in accounts[:30]:
        query = search_query(str(account.get("provider") or ""))
        if not query or query in searched:
            continue
        searched.add(query)
        try:
            listed = httpx.get(
                f"{GMAIL}/messages",
                headers={"Authorization": f"Bearer {access}"},
                params={"q": query, "maxResults": 3},
                timeout=20)
            rows = _json(listed).get("messages")
        except httpx.HTTPError as error:
            raise ScanError("gmail") from error
        if rows is None:
            rows = []
        if not isinstance(rows, list):
            log.info("gmail message list invalid")
            raise ScanError("gmail")
        for row in rows:
            if not isinstance(row, dict) or not isinstance(row.get("id"), str):
                continue
            if row["id"] in seen:
                continue
            seen.add(row["id"])
            if len(seen) > 20:
                return found
            mail = _message(access, row["id"])
            if mail is not None:
                found.append(mail)
    return found

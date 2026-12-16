"""Daily Gmail scan. It writes a month only when every matching message agrees."""
from __future__ import annotations

from . import gmail_api, mailstore
from .log import log
from .match import Mail, collapse, collect


def execute(messages: list[Mail] | None = None, *, force: bool = False) -> dict:
    state = mailstore.status()
    if not state["connected"] or (not state["enabled"] and not force):
        log.info("scan skipped")
        return {"ok": True, "matched": 0, "skipped": 0, "searched": False}
    rows = mailstore.accounts()
    if messages is None:
        messages = gmail_api.collect(mailstore.refresh_token(), rows)
    hits, unclear = collect(rows, messages)
    saved, disagreed = collapse(hits)
    for note_id, period, amount in saved:
        mailstore.save_statement(note_id, period, amount)
    log.info("scan accounts=%s messages=%s saved=%s skipped=%s", len(rows), len(messages), len(saved), unclear + disagreed)
    return {"ok": True, "matched": len(saved), "skipped": unclear + disagreed, "searched": True}

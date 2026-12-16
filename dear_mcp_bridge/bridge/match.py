"""Match a bill email to one account tile. A month is kept only when one amount is clear."""
from __future__ import annotations

import re
from dataclasses import dataclass

PERIOD = re.compile(r"^20\d\d-(0[1-9]|1[0-2])$")
DOLLAR = re.compile(r"(?:\$|USD)\s*(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?(?!\d|\.)", re.IGNORECASE)
ISO_MONTH = re.compile(r"\b(20\d\d)-(0[1-9]|1[0-2])\b")
NAMED_MONTH = re.compile(
    r"\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|"
    r"aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
    r"\.?\s+\d{1,2},?\s+(20\d\d)\b",
    re.IGNORECASE,
)
NAMED_MONTH_YEAR = re.compile(
    r"\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|"
    r"aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
    r"\.?\s+(20\d\d)\b",
    re.IGNORECASE,
)
SLASH_MONTH = re.compile(r"\b(0?[1-9]|1[0-2])[/-](0?[1-9]|[12]\d|3[01])[/-](20\d\d)\b")
LABEL = re.compile(r"statement|billing|bill date|period ending|service period", re.IGNORECASE)

# A provider word that is not the sender's domain. The domain is searched and matched too.
SENDER_DOMAINS = {"cfpua": "cfpua-ebill.org"}

MONTHS = {
    "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
    "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6, "jul": 7, "july": 7,
    "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
    "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
}


@dataclass(frozen=True)
class Mail:
    sender: str
    subject: str
    body: str
    month: str
    pdf_text: str = ""
    pdf_count: int = 0


def folded(value: str) -> str:
    return " ".join(value.casefold().split())


def digits(value: str) -> str:
    return re.sub(r"\D", "", value)


def distinct_amounts(text: str) -> list[str]:
    found: set[str] = set()
    for match in DOLLAR.finditer(text):
        whole = match.group(1).replace(",", "")
        if len(whole) > 6:
            continue
        cents = int(whole) * 100 + int(match.group(2) or "0")
        if cents > 10_000_000:
            continue
        found.add(f"{cents / 100:.2f}")
    return sorted(found)


def _stamp(year: str, month: int) -> str | None:
    period = f"{year}-{month:02d}"
    return period if PERIOD.fullmatch(period) else None


def _collect_months(text: str) -> list[tuple[str, int]]:
    found: list[tuple[str, int]] = []
    for match in ISO_MONTH.finditer(text):
        period = f"{match.group(1)}-{match.group(2)}"
        found.append((period, match.start()))
    for pattern in (NAMED_MONTH, NAMED_MONTH_YEAR):
        for match in pattern.finditer(text):
            period = _stamp(match.group(2), MONTHS[match.group(1).casefold()])
            if period:
                found.append((period, match.start()))
    for match in SLASH_MONTH.finditer(text):
        period = _stamp(match.group(3), int(match.group(1)))
        if period:
            found.append((period, match.start()))
    return found


def statement_month(text: str, message_month: str) -> str:
    found = _collect_months(text)
    if not found:
        return message_month if PERIOD.fullmatch(message_month) else ""
    labeled = [period for period, start in found if LABEL.search(text[max(0, start - 40):start])]
    chosen = labeled or [period for period, _start in found]
    unique = set(chosen)
    if len(unique) == 1:
        return next(iter(unique))
    return message_month if PERIOD.fullmatch(message_month) else ""


def provider_domain(provider: str) -> str:
    words = folded(provider).split()
    for word in words:
        if word in SENDER_DOMAINS:
            return SENDER_DOMAINS[word]
    return ""


def search_query(provider: str) -> str:
    text = folded(provider).replace('"', "")
    if len(text) < 2:
        return ""
    domain = provider_domain(text)
    if domain:
        return f'("{text}" OR {domain}) newer_than:90d'
    return f'"{text}" newer_than:90d'


def _matches(account: dict, message: Mail) -> bool:
    provider = folded(str(account.get("provider") or ""))
    if len(provider) < 2:
        return False
    haystack = folded("\n".join((message.sender, message.subject, message.body)))
    domain = provider_domain(provider)
    if provider not in haystack and (not domain or domain not in haystack):
        return False
    last4 = str(account.get("account_last4") or "")
    if not last4:
        return True
    return last4 in digits("\n".join((message.sender, message.subject, message.body)))


def consider(account: dict, message: Mail) -> tuple[str, str] | None:
    """(period, amount) when the message is this tile and one amount is clear. None otherwise."""
    if not _matches(account, message):
        return None
    amounts = distinct_amounts(message.body)
    source = message.body
    if len(amounts) > 1:
        return None
    if not amounts:
        if message.pdf_count != 1:
            return None
        amounts = distinct_amounts(message.pdf_text)
        source = message.pdf_text
        if len(amounts) != 1:
            return None
    period = statement_month(source, message.month)
    if not PERIOD.fullmatch(period):
        return None
    return period, amounts[0]


def collect(accounts: list[dict], messages: list[Mail]) -> tuple[list[tuple[str, str, str]], int]:
    """Clear hits as (note id, period, amount), plus a count of matched messages with no clear amount."""
    hits: list[tuple[str, str, str]] = []
    skipped = 0
    for message in messages:
        for account in accounts:
            if not _matches(account, message):
                continue
            found = consider(account, message)
            if found is None:
                skipped += 1
                continue
            hits.append((str(account["note_id"]), found[0], found[1]))
    return hits, skipped


def collapse(hits: list[tuple[str, str, str]]) -> tuple[list[tuple[str, str, str]], int]:
    """One amount per tile and month. Two different amounts leave that month untouched."""
    grouped: dict[tuple[str, str], set[str]] = {}
    for note_id, period, amount in hits:
        grouped.setdefault((note_id, period), set()).add(amount)
    saved: list[tuple[str, str, str]] = []
    skipped = 0
    for (note_id, period), amounts in grouped.items():
        if len(amounts) == 1:
            saved.append((note_id, period, next(iter(amounts))))
        else:
            skipped += 1
    return saved, skipped

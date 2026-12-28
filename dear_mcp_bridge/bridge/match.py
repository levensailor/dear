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

# Sender domains taken from a starred example of each bill. The scan searches these domains.
SENDER_DOMAINS = {
    "cfpua": ("cfpua-ebill.org",),
    "progressive": ("e.progressive.com",),
    "cornerstone": ("noreply-servicing@myloanservicer.com",),
    "piedmont": ("piedmontng.com", "info.piedmontng.com"),
    "duke": ("dukeenergy.com", "paperless.dukeenergy.com"),
    "att": ("att-mail.com", "emaildl.att-mail.com"),
}
PRIOR_BALANCE = re.compile(
    r"\b(?:prior|previous|past|opening)\s+balance\b\s*[:\-]?\s*-?\s*(?:\$|USD)\s*"
    r"(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?",
    re.IGNORECASE,
)
AMOUNT_LABELS = (
    "amount due", "bill total", "amount paid", "total due", "current charges", "upcoming payment",
)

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


def provider_domains(provider: str) -> tuple[str, ...]:
    found: list[str] = []
    for word in folded(provider).split():
        found.extend(SENDER_DOMAINS.get(word, ()))
    return tuple(dict.fromkeys(found))


def _words(value: str) -> list[str]:
    return re.findall(r"[a-z0-9]+", folded(value))


def _phrase(provider: str, text: str) -> bool:
    words = _words(provider)
    haystack = _words(text)
    width = len(words)
    if not width:
        return False
    return any(haystack[index:index + width] == words for index in range(len(haystack) - width + 1))


def search_query(provider: str) -> str:
    text = folded(provider).replace('"', "")
    if len(text) < 2:
        return ""
    domains = provider_domains(text)
    if domains:
        clause = " OR ".join(f"from:{domain}" for domain in domains)
        return f"({clause}) newer_than:90d"
    if text.replace(" ", "") == "tmobile":
        return '("t-mobile" OR tmobile) newer_than:90d'
    return f'"{text}" newer_than:90d'


def _money(whole: str, cents: str | None) -> str | None:
    number = whole.replace(",", "")
    if len(number) > 6:
        return None
    value = int(number) * 100 + int(cents or "0")
    if value <= 0 or value > 10_000_000:
        return None
    return f"{value / 100:.2f}"


def chosen_amount(text: str) -> str | None:
    """The labeled bill amount. A prior balance or a second labeled amount does not win."""
    labeled = re.compile(
        r"\b(amount due|bill total|amount paid|total due|current charges|upcoming payment)\b"
        r"(?:\s+of)?\s*[:\-]?\s*(?:\$|usd)?\s*(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?(?!\d)",
        re.IGNORECASE,
    )
    found: dict[str, set[str]] = {label: set() for label in AMOUNT_LABELS}
    invalid: set[str] = set()
    has_labeled_amount = False
    for match in labeled.finditer(text):
        has_labeled_amount = True
        label = match.group(1).casefold()
        prefix = text[match.end(1):match.start(2)]
        malformed = bool(re.match(r"\.\d", text[match.end():]))
        negative = bool(re.search(r"-\s*(?:\$|usd)\s*$", prefix, re.IGNORECASE)) or prefix.endswith("-")
        # A dash separated from the amount by spaces is a label separator: "Amount due - $40.00".
        if re.fullmatch(r"(?:\s+of)?\s+-\s+(?:(?:\$|usd)\s*)?", prefix, re.IGNORECASE):
            negative = False
        if malformed or negative:
            invalid.add(label)
            continue
        amount = _money(match.group(2), match.group(3))
        if amount:
            found[label].add(amount)
    for label in AMOUNT_LABELS:
        if label in invalid or len(found[label]) > 1:
            return None
        if len(found[label]) == 1:
            return next(iter(found[label]))
    if has_labeled_amount:
        return None
    # An unlabeled fallback must not save a previous balance as this month's bill.
    remaining = PRIOR_BALANCE.sub(" ", text)
    dollars = [amount for amount in distinct_amounts(remaining) if amount != "0.00"]
    if len(dollars) == 1:
        return dollars[0]
    return None


def _matches(account: dict, message: Mail) -> bool:
    provider = folded(str(account.get("provider") or ""))
    if len(provider) < 2:
        return False
    text = "\n".join((message.sender, message.subject, message.body))
    domains = provider_domains(provider)
    sender = folded(message.sender)
    if not _phrase(provider, text) and not any(domain in sender for domain in domains):
        return False
    last4 = str(account.get("account_last4") or "")
    if not last4:
        return True
    return last4 in digits(text)


def consider(account: dict, message: Mail) -> tuple[str, str] | None:
    """(period, amount) when the message is this tile and one amount is clear. None otherwise."""
    if not _matches(account, message):
        return None
    source = message.body
    amount = chosen_amount(source)
    if amount is None and not distinct_amounts(message.body) and message.pdf_count == 1:
        source = message.pdf_text
        amount = chosen_amount(source)
    if amount is None:
        return None
    period = statement_month(source, message.month)
    if not PERIOD.fullmatch(period):
        return None
    return period, amount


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

"""Text from a statement PDF. The file itself is not stored."""
from __future__ import annotations

from io import BytesIO

from pypdf import PdfReader


def text_from_pdf(data: bytes) -> str:
    if not data or len(data) > 5_000_000:
        return ""
    try:
        reader = PdfReader(BytesIO(data))
    except Exception:
        return ""
    pages = reader.pages[:8]
    parts: list[str] = []
    for page in pages:
        try:
            parts.append(page.extract_text() or "")
        except Exception:
            continue
    return "\n".join(parts)

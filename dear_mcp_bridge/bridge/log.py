"""Console and rotating file log. Scan lines are counts only: no tokens, bodies, or amounts."""
from __future__ import annotations

import logging
from datetime import datetime
from logging.handlers import RotatingFileHandler
from pathlib import Path
from zoneinfo import ZoneInfo

_EASTERN = ZoneInfo("America/New_York")
_READY = False

log = logging.getLogger("dear.bills")


class _Eastern(logging.Formatter):
    def formatTime(self, record: logging.LogRecord, datefmt: str | None = None) -> str:
        when = datetime.fromtimestamp(record.created, _EASTERN)
        return when.strftime("%Y-%m-%d %H:%M:%S %Z")


def configure() -> None:
    global _READY
    if _READY:
        return
    _READY = True
    log.setLevel(logging.INFO)
    log.propagate = False
    formatter = _Eastern("%(asctime)s %(levelname)s %(funcName)s:%(lineno)d %(message)s")
    stream = logging.StreamHandler()
    stream.setFormatter(formatter)
    log.addHandler(stream)
    path = Path(__file__).resolve().parents[1] / "data" / "dear-bills.log"
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        file = RotatingFileHandler(path, maxBytes=1_000_000, backupCount=3, encoding="utf-8")
    except OSError:
        try:
            file = RotatingFileHandler("/tmp/dear-bills.log", maxBytes=1_000_000, backupCount=3, encoding="utf-8")
        except OSError:
            return
    file.setFormatter(formatter)
    log.addHandler(file)

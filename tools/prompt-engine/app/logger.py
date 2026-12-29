"""Console plus rotating-file logging with EST timestamps, file:line, and function name."""

from __future__ import annotations

import logging
import sys
from datetime import datetime
from logging.handlers import RotatingFileHandler
from zoneinfo import ZoneInfo

from . import settings

LOG_ZONE = ZoneInfo("America/New_York")
FORMAT = "%(asctime)s [%(levelname)s] %(filename)s:%(lineno)d %(funcName)s - %(message)s"


class EstFormatter(logging.Formatter):
    def formatTime(self, record: logging.LogRecord, datefmt: str | None = None) -> str:
        stamp = datetime.fromtimestamp(record.created, LOG_ZONE)
        return stamp.strftime("%Y-%m-%d %H:%M:%S.") + f"{int(record.msecs):03d} " + (stamp.tzname() or "")


def configure() -> logging.Logger:
    logger = logging.getLogger(settings.app_slug())
    if logger.handlers:
        return logger
    logger.setLevel(logging.INFO)
    logger.propagate = False
    formatter = EstFormatter(FORMAT)
    console = logging.StreamHandler(sys.stdout)
    console.setFormatter(formatter)
    logger.addHandler(console)
    try:
        settings.log_dir().mkdir(parents=True, exist_ok=True)
        rotating = RotatingFileHandler(settings.log_dir() / "backend.log", maxBytes=1_048_576, backupCount=3)
        rotating.setFormatter(formatter)
        logger.addHandler(rotating)
    except OSError as exc:
        logger.warning("file logging disabled: %s", exc)
    return logger


log = configure()

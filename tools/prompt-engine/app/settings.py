"""Runtime settings for the Dear prompt-engine oracle. Paths stay local to this tooling."""

from __future__ import annotations

import os
from pathlib import Path

VERSION = "0.15.0"


def env(name: str, default: str) -> str:
    value = os.environ.get(name, "").strip()
    return value or default


def app_slug() -> str:
    return env("DEAR_PROMPT_SLUG", "dear-prompts")


def log_dir() -> Path:
    return Path(env("DEAR_PROMPT_LOG_DIR", str(Path(__file__).resolve().parent.parent / "logs")))

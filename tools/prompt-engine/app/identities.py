"""Detects identities already configured on this Mac so modals can prefill and offer 'use saved identity'."""

from __future__ import annotations

import configparser
import json
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

from .logger import log
from .models import IdentitySummary

CACHE_SECONDS = 60
_cache: tuple[float, IdentitySummary] | None = None

EXTRA_PATH = ["/opt/homebrew/bin", "/usr/local/bin", str(Path.home() / ".local/bin"), "/usr/bin", "/bin"]


def search_env() -> dict[str, str]:
    env = dict(os.environ)
    parts = env.get("PATH", "").split(":") + EXTRA_PATH
    env["PATH"] = ":".join(dict.fromkeys(p for p in parts if p))
    return env


def which(tool: str) -> str | None:
    return shutil.which(tool, path=search_env()["PATH"])


def run(args: list[str], timeout: float = 4) -> str:
    exe = which(args[0])
    if not exe:
        return ""
    try:
        done = subprocess.run([exe, *args[1:]], capture_output=True, text=True, timeout=timeout, env=search_env())
        return (done.stdout or "") + (done.stderr or "")
    except (OSError, subprocess.TimeoutExpired) as exc:
        log.warning("%s failed: %s", args[0], exc)
        return ""


def github_user() -> str | None:
    match = re.search(r"Logged in to github\.com (?:account|as) (\S+)", run(["gh", "auth", "status", "--hostname", "github.com"]))
    return match.group(1) if match else None


def gitlab_user() -> str | None:
    match = re.search(r"Logged in to \S+ as (\S+)", run(["glab", "auth", "status"]))
    return match.group(1) if match else None


def git_identity() -> tuple[str | None, str | None]:
    name = run(["git", "config", "--global", "user.name"]).strip() or None
    email = run(["git", "config", "--global", "user.email"]).strip() or None
    return name, email


def ssh_keys() -> list[str]:
    ssh = Path.home() / ".ssh"
    return sorted(p.name for p in ssh.glob("id_*.pub")) if ssh.is_dir() else []


def aws_profiles() -> tuple[list[str], str | None]:
    profiles: list[str] = []
    region: str | None = None
    config = configparser.ConfigParser()
    config.read([Path.home() / ".aws" / "config", Path.home() / ".aws" / "credentials"])
    for section in config.sections():
        name = section.removeprefix("profile ").strip()
        if name.startswith("sso-session"):
            continue
        if name not in profiles:
            profiles.append(name)
        if name == "default" and config.has_option(section, "region"):
            region = config.get(section, "region")
    if region is None:
        for section in config.sections():
            if config.has_option(section, "region"):
                region = config.get(section, "region")
                break
    return profiles, region


def vercel_cli_linked() -> bool:
    candidates = [
        Path.home() / "Library" / "Application Support" / "com.vercel.cli" / "auth.json",
        Path.home() / ".vercel" / "auth.json",
        Path.home() / ".local" / "share" / "com.vercel.cli" / "auth.json",
    ]
    for path in candidates:
        try:
            if path.is_file() and json.loads(path.read_text()).get("token"):
                return True
        except (OSError, ValueError):
            continue
    return False


def cursor_mcp_servers() -> list[str]:
    path = Path.home() / ".cursor" / "mcp.json"
    try:
        servers = json.loads(path.read_text()).get("mcpServers", {})
        return sorted(servers.keys())
    except (OSError, ValueError, AttributeError):
        return []


def apple_team_ids() -> list[str]:
    output = run(["security", "find-identity", "-v", "-p", "codesigning"])
    teams = re.findall(r'"(?:Developer ID Application|Apple Distribution|Developer ID Installer)[^"]*\(([A-Z0-9]{10})\)"', output)
    return sorted(set(teams))


def container_runtimes() -> list[str]:
    return [tool for tool in ("docker", "orb", "podman", "kubectl") if which(tool)]


def detect(force: bool = False) -> IdentitySummary:
    global _cache
    if not force and _cache and time.monotonic() - _cache[0] < CACHE_SECONDS:
        return _cache[1]
    name, email = git_identity()
    profiles, region = aws_profiles()
    summary = IdentitySummary(
        github_user=github_user(),
        gitlab_user=gitlab_user(),
        git_name=name,
        git_email=email,
        ssh_keys=ssh_keys(),
        aws_profiles=profiles,
        aws_default_region=region,
        vercel_cli_linked=vercel_cli_linked(),
        cursor_mcp_servers=cursor_mcp_servers(),
        apple_team_ids=apple_team_ids(),
        container_runtimes=container_runtimes(),
    )
    _cache = (time.monotonic(), summary)
    log.info(
        "identities: github=%s gitlab=%s aws_profiles=%d vercel=%s apple_teams=%d",
        summary.github_user, summary.gitlab_user, len(profiles), summary.vercel_cli_linked, len(summary.apple_team_ids),
    )
    return summary

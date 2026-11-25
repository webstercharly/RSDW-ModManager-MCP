"""Public read-only MCP tools for RuneScape: Dragonwilds diagnostics."""
from __future__ import annotations

import json
import msvcrt
import os
from pathlib import Path
import re
import time
from typing import Annotated, Any, Literal
from uuid import uuid4

from mcp.server.fastmcp import FastMCP
from pydantic import Field

LOCAL = Path(os.environ["LOCALAPPDATA"])
MAILBOX = Path(os.environ.get("DRAGONWILDS_MCP_MAILBOX", LOCAL / "RSDWModManager" / "logs"))
GAME_LOG = LOCAL / "RSDragonwilds" / "Saved" / "Logs" / "RSDragonwilds.log"
Category = Literal["chests", "buried_chests", "mining", "trees", "anima"]
BossScope = Literal["bosses", "dragons", "mini_bosses", "all"]
DiagnosticSource = Literal["mod_manager", "ue4ss", "game", "all"]
DiagnosticSeverity = Literal["warning", "error", "timing", "all"]
SERVER_VERSION = "1.0.1"


def find_ue4ss_log() -> Path:
    configured = os.environ.get("DRAGONWILDS_UE4SS_LOG")
    if configured:
        return Path(configured)
    candidates = [
        Path(os.environ.get("DRAGONWILDS_GAME_DIR", "")) / "RSDragonwilds" / "Binaries" / "Win64" / "ue4ss" / "UE4SS.log",
        Path(os.environ.get("PROGRAMFILES(X86)", "C:/Program Files (x86)"))
        / "Steam" / "steamapps" / "common" / "RSDragonwilds" / "RSDragonwilds"
        / "Binaries" / "Win64" / "ue4ss" / "UE4SS.log",
    ]
    for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
        candidates.append(Path(f"{letter}:/SteamLibrary/steamapps/common/RSDragonwilds/RSDragonwilds/Binaries/Win64/ue4ss/UE4SS.log"))
    return next((path for path in candidates if str(path) and path.is_file()), candidates[1])


UE4SS_LOG = find_ue4ss_log()
mcp = FastMCP("Dragonwilds Read-Only Diagnostics", log_level="WARNING")
CAPABILITIES = {
    "observations": {
        "game_status": "available",
        "player_status": "available",
        "scan_nearby": "available",
        "boss_states": "available",
        "profile_session": "available",
        "recent_diagnostics": "available",
    },
    "actions": {},
}

UE4SS_LINE = re.compile(r"^\[(?P<time>\d{4}-\d{2}-\d{2} [^]]+)](?P<body>.*)$")
GAME_LINE = re.compile(r"^\[(?P<time>\d{4}\.\d{2}\.[^]]+)](?:\[[^]]*])?(?P<body>.*)$")
ERROR_WORDS = re.compile(r"\b(?:error|failed|failure|fatal|exception|crash(?:ed)?)\b", re.IGNORECASE)
WARNING_WORDS = re.compile(r"\bwarn(?:ing)?\b", re.IGNORECASE)
TIMING_WORDS = re.compile(
    r"\b\d+(?:\.\d+)?\s*ms\b|Took [0-9.]+ seconds to LoadMap|Streaming performance changed:",
    re.IGNORECASE,
)
USER_PATH = re.compile(r"(?i)\b[A-Z]:\\Users\\[^\\\s]+")
OPAQUE_ID = re.compile(r"\b[0-9a-fA-F]{32}\b")


def request_game(action: str, timeout: float, **arguments: Any) -> dict[str, Any]:
    MAILBOX.mkdir(parents=True, exist_ok=True)
    with (MAILBOX / "dragonwilds-mcp.lock").open("a+b") as lock:
        lock.seek(0)
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            return {"error": "Another Dragonwilds diagnostic is already running."}

        request = MAILBOX / "dragonwilds-mcp-request.json"
        request_id = uuid4().hex
        staging = MAILBOX / f"dragonwilds-mcp-request-{request_id}.tmp"
        reply = MAILBOX / f"dragonwilds-mcp-response-{request_id}.json"
        try:
            payload = {
                "id": request_id,
                "expires": int(time.time() + timeout),
                "action": action,
                **arguments,
            }
            staging.write_text(json.dumps(payload), encoding="utf-8")
            os.replace(staging, request)
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                try:
                    return json.loads(reply.read_text(encoding="utf-8")[:65_536])
                except FileNotFoundError:
                    time.sleep(0.1)
            return {"error": "No live reply. Start Dragonwilds with the public MCP module installed."}
        finally:
            staging.unlink(missing_ok=True)
            request.unlink(missing_ok=True)
            reply.unlink(missing_ok=True)


def tail(path: Path, limit: int = 2 * 1024 * 1024) -> str:
    try:
        with path.open("rb") as log:
            size = log.seek(0, os.SEEK_END)
            log.seek(max(0, size - limit))
            if size > limit:
                log.readline(limit)
            return log.read(limit).decode("utf-8", errors="replace")
    except FileNotFoundError:
        return ""


def file_status(path: Path) -> dict[str, Any]:
    try:
        stat = path.stat()
    except FileNotFoundError:
        return {"available": False, "size_bytes": 0, "age_seconds": None}
    return {
        "available": True,
        "size_bytes": stat.st_size,
        "age_seconds": round(max(0.0, time.time() - stat.st_mtime), 1),
    }


def redact(message: str) -> str:
    return OPAQUE_ID.sub("<redacted-id>", USER_PATH.sub("%USERPROFILE%", message))


def diagnostic_line(line: str, source: Literal["ue4ss", "game"]) -> dict[str, str] | None:
    match = (UE4SS_LINE if source == "ue4ss" else GAME_LINE).match(line.strip())
    if not match:
        return None
    body = match.group("body").strip()
    if ERROR_WORDS.search(body):
        severity = "error"
    elif WARNING_WORDS.search(body):
        severity = "warning"
    elif TIMING_WORDS.search(body):
        severity = "timing"
    else:
        return None
    owner = "mod_manager" if "[ModManager]" in body else source
    return {
        "timestamp": match.group("time"),
        "source": owner,
        "severity": severity,
        "message": redact(body),
    }


def collect_diagnostics(source: DiagnosticSource, severity: DiagnosticSeverity) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []
    selections: list[tuple[Literal["ue4ss", "game"], Path]] = []
    if source in ("mod_manager", "ue4ss", "all"):
        selections.append(("ue4ss", UE4SS_LOG))
    if source in ("game", "all"):
        selections.append(("game", GAME_LOG))
    for log_source, path in selections:
        for line in tail(path).splitlines():
            entry = diagnostic_line(line, log_source)
            if not entry or (source == "mod_manager" and entry["source"] != "mod_manager"):
                continue
            if severity != "all" and entry["severity"] != severity:
                continue
            entries.append(entry)
    return entries


def last_match(pattern: str, text: str) -> str | None:
    return next((match.group(1) for match in reversed(list(re.finditer(pattern, text)))), None)


@mcp.tool()
def capabilities() -> dict[str, Any]:
    """List the server's observation-only capabilities."""
    return {
        "server_version": SERVER_VERSION,
        "mode": "read_only",
        "live_actions_enabled": False,
        "capabilities": CAPABILITIES,
        "safety": {
            "game_state_writes": False,
            "generic_console_or_lua": False,
            "generic_reflection": False,
            "private_automation_loaded": False,
        },
    }


@mcp.tool()
def game_status() -> dict[str, Any]:
    """Check the live read-only bridge and world readiness."""
    started = time.monotonic()
    live = request_game("status", 4)
    log = tail(UE4SS_LOG)
    return {
        "server_version": SERVER_VERSION,
        "live": live,
        "bridge_roundtrip_ms": round((time.monotonic() - started) * 1000, 1),
        "last_logged_loader_sha": last_match(r"Git SHA #([a-f0-9]+)", log),
        "logs": {"ue4ss": file_status(UE4SS_LOG), "game": file_status(GAME_LOG)},
    }


@mcp.tool()
def player_status() -> dict[str, Any]:
    """Read player health, survival meters and network role without changing game state."""
    return request_game("player_status", 6)


@mcp.tool()
def scan_nearby(
    category: Category,
    range_m: Annotated[int, Field(ge=100, le=1000)] = 1000,
    samples: Literal[1, 2] = 1,
    include_emptied: bool = True,
) -> dict[str, Any]:
    """Scan loaded chests or resources; two samples demonstrate actor-list cache reuse."""
    return request_game("scan", 15, category=category, range_m=range_m,
                        samples=samples, include_emptied=include_emptied)


@mcp.tool()
def boss_states(
    scope: BossScope = "all",
    range_m: Annotated[int, Field(ge=100, le=5000)] = 2000,
) -> dict[str, Any]:
    """List loaded catalogued bosses, dragons or mini-bosses."""
    return request_game("boss_states", 15, scope=scope, range_m=range_m)


@mcp.tool()
def profile_session() -> dict[str, Any]:
    """Read recent load, streaming and public MCP timings, even with the game closed."""
    game, loader = tail(GAME_LOG), tail(UE4SS_LOG)
    seconds = last_match(r"Took ([0-9.]+) seconds to LoadMap\(/Game/Maps/World/[^)]+\)", game)
    game_lines = game.splitlines()
    streaming = [redact(line.strip()) for line in game_lines if "Streaming performance changed:" in line]
    timing_markers = ("MCP read-only", "game-thread tick:", "Store save ", "Scheduler callback ", "Scheduler pass:")
    diagnostics = [redact(line.strip()) for line in loader.splitlines()
                   if "[ModManager]" in line and any(marker in line for marker in timing_markers)]
    movement = [match.group("time") for line in game_lines
                if "CreateSavedMove: Hit limit of " in line and " saved moves" in line
                if (match := GAME_LINE.match(line))]
    return {
        "world_load_seconds": float(seconds) if seconds else None,
        "streaming_transitions": streaming[-8:],
        "mod_timings": diagnostics[-24:],
        "saved_move_limit_warnings": len(movement),
        "last_saved_move_limit_warning_times": movement[-8:],
        "game_log_available": bool(game),
        "ue4ss_log_available": bool(loader),
    }


@mcp.tool()
def recent_diagnostics(
    source: DiagnosticSource = "mod_manager",
    severity: DiagnosticSeverity = "all",
    limit: Annotated[int, Field(ge=1, le=50)] = 20,
) -> dict[str, Any]:
    """Read bounded, redacted recent warnings, errors or timings."""
    entries = collect_diagnostics(source, severity)
    return {
        "source": source,
        "severity": severity,
        "matched": len(entries),
        "returned": min(len(entries), limit),
        "truncated": len(entries) > limit,
        "entries": entries[-limit:],
        "logs": {"ue4ss": file_status(UE4SS_LOG), "game": file_status(GAME_LOG)},
    }


if __name__ == "__main__":
    mcp.run(transport="stdio")

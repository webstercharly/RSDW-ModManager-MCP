# RSDW Mod Manager: MCP

A public, read-only MCP module for RuneScape: Dragonwilds and the
[RSDW Mod Manager](https://github.com/webstercharly/RSDW-ModManager). It gives
local MCP clients bounded game diagnostics without exposing cheats, arbitrary
reflection, console commands or Lua execution.

## Public safety boundary

This repository cannot change game state. Its capability report always returns
an empty `actions` object. Teleporting, opening or gathering chests, combat,
inventory changes, cooldown changes and automatic survival behavior belong in
separate **private** automation repositories and use a separate server/mailbox.
The public MCP does not load private automation.

## Tools

| Tool | Result |
| --- | --- |
| `capabilities` | Versions and the explicit read-only safety boundary |
| `game_status` | Live bridge connection and playable-world readiness |
| `player_status` | Health, hydration, hunger, fatigue and network role |
| `scan_nearby` | Loaded chests, ore, trees or anima vents; two samples compare cache reuse |
| `boss_states` | Loaded catalogued bosses, dragons and mini-bosses |
| `profile_session` | Recent world-load and streaming timings, save and scheduler phases, and saved-move limit warnings |
| `recent_diagnostics` | Bounded, filtered, redacted log diagnostics |

## Install

1. Install [RSDW Mod Manager](https://github.com/webstercharly/RSDW-ModManager).
2. Copy `Modules/MCP` into `RSDWModManager/Modules/MCP`.
3. Press **RELOAD MODS** or restart Dragonwilds. The MCP page should report
   `READ-ONLY MCP • CONNECTED`.
4. Install the Python requirements and register `Tools/dragonwilds_mcp.py` with
   your MCP client. See [setup and usage](Docs/SETUP.md).

Mutable mailbox files live under `%LOCALAPPDATA%\RSDWModManager\logs`. They are
short-lived and contain no authentication secret. The module processes one
allowlisted request at a time on the manager's shared game-thread scheduler.
An idle bridge performs no actor scan.

## Files

| File | Purpose |
| --- | --- |
| `Modules/MCP/manifest.json` | Drop-in module identity |
| `Modules/MCP/module.lua` | Module screen and reload-safe lifecycle |
| `Modules/MCP/rlm_mcp_bridge.lua` | Bounded read-only mailbox dispatcher |
| `Modules/MCP/rlm_mcp_scan.lua` | Request-driven loaded actor scans |
| `Modules/MCP/rlm_mcp_player.lua` | Named player-vital reads |
| `Modules/MCP/rlm_mcp_bosses.lua` | Catalogued loaded-boss observation |
| `Tools/dragonwilds_mcp.py` | Stdio MCP server |

The module depends only on the public manager's `rlm_engine`, `rlm_async`,
`rlm_paths`, `rlm_json` and `rlm_log` services.

## Licence

MIT. See `LICENSE`. RuneScape: Dragonwilds and its game data belong to Jagex.

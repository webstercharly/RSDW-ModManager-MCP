# Setup and usage

## Python

Use Python 3.11 or newer on Windows:

```powershell
python -m pip install -r requirements.txt
```

The server uses `%LOCALAPPDATA%\RSDWModManager\logs` by default. Optional
environment variables:

- `DRAGONWILDS_GAME_DIR`: the `.../steamapps/common/RSDragonwilds` directory.
- `DRAGONWILDS_UE4SS_LOG`: an explicit `UE4SS.log` path.

The server also checks the default Steam folder and `SteamLibrary` on mounted
drive letters. Live mailbox tools do not require the log path; only log-based
diagnostics do.

## Codex CLI

Register the stdio server using the absolute script path:

```powershell
codex mcp add dragonwilds -- python "C:\absolute\path\RSDW-ModManager-MCP\Tools\dragonwilds_mcp.py"
```

Open a new Codex session after changing the registered tool schema. To remove
the registration:

```powershell
codex mcp remove dragonwilds
```

Start Dragonwilds and enter a world for live reads. `profile_session` and
`recent_diagnostics` also work with the game closed.

Example prompt:

> Use Dragonwilds MCP to scan nearby chests twice and compare the timings.

## Transport

The Python process writes a request atomically and waits for the game module's
reply. A Windows lock refuses concurrent clients. Requests use 32-character
random IDs, expire within 30 seconds, and are capped at 4 KiB; replies are
capped at 64 KiB. The game bridge accepts only four internal operations:
`status`, `player_status`, `scan`, and `boss_states`.

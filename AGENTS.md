# Agent entry point

This repository is the public, read-only **MCP** module for RSDW Mod Manager.
It installs as `RSDWModManager/Modules/MCP` and contains no shell code.

Before changing game-facing Lua, read the Mod Manager repository's `AGENTS.md`,
module contract, mod-development skill, stability rules and relevant knowledge
base guides.

Repository rules:

- Keep everything the runtime needs inside `Modules/MCP/`.
- The public MCP is observation-only. It must expose no game mutation, generic
  Lua, reflection, console command, action registry or opaque executor.
- Game-writing MCP automation belongs in private repositories and uses a
  separate server and mailbox namespace.
- All UObject work runs through the manager's game-thread scheduler. Requests
  are bounded, validated and processed one at a time.
- `start(state)` is idempotent and reload-safe. Never retain an actor across a
  player/world generation change.
- Parse every changed Lua file, validate every changed JSON file, compile/test
  Python, and keep live results separate from static validation in `HANDOFF.md`.
- Run `Tools/Test-PublicPackage.ps1` before a public commit or handoff.

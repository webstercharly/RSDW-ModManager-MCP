# Handoff

## Session diagnostics (Python server 1.0.1)

- The existing read-only profile includes save and scheduler timings and counts
  native saved-move limit warnings in the bounded game log tail.
- Profiles redact log text and report warning timestamps. The Lua bridge and
  observation-only action allowlist stay on the existing 1.0.0 protocol.
- Validate the published layout against installed game logs after updating the
  Python server.

- All six Python tests passed, including the profile redaction and saved-move count.

## Public read-only module 1.0.0

- Objective: extract Dragonwilds diagnostics into an independently installable,
  public RSDW Mod Manager module with no cheat/action surface.
- The Python MCP server and Lua mailbox accept only capability, status, player,
  nearby scan and boss observation requests. Session profiling and recent-log
  diagnostics run locally in Python. There is no generic command executor.
- Exact next step: install `Modules/MCP`, restart or Reload Mods, register the
  Python server, and complete `Docs/TEST_PLAN.md` in Dragonwilds.

### Static validation

- All six Lua files parse with `luaparse`.
- `manifest.json` parses successfully.
- The Python server compiles and all five unit tests pass.
- The exported MCP surface contains seven read-only tools and advertises no
  actions or generic execution capability.

### Live validation

- None for this extracted module layout.

### Boundary

- Any future teleport, interaction, combat, inventory, cooldown or automatic
  survival operation belongs in a private automation repository with a separate
  MCP server/mailbox. The public module must not load it.

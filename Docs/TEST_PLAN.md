# Test plan: MCP

A box is checked only after the scenario passes in Dragonwilds. Static
validation does not count.

## Installation and lifecycle

- [ ] MCP appears as a module and reports `READ-ONLY` in the manager.
- [ ] Reload Mods logs MCP bridge 1.0.0 once without duplicate mailbox loops.
- [ ] Exit to the main menu and enter another world; status changes safely and
  no actor from the previous world is touched.
- [ ] Removing `Modules/MCP` leaves no game or character state behind.

## Tools

- [ ] `capabilities` reports read-only mode and an empty action set.
- [ ] `game_status` reports bridge/module versions and world readiness.
- [ ] `player_status` follows health and survival meters without exposing
  private cheat configuration.
- [ ] Two `scan_nearby` samples return the same nearby rows and the second sample
  reports actor-list cache reuse.
- [ ] Chest state distinguishes readable unopened/opened/emptied values and
  reports an unreadable value as unknown rather than unopened.
- [ ] Ore, tree and anima scans return only loaded actors within the requested
  range and never mutate resource state.
- [ ] `boss_states` returns loaded catalogued bosses with plausible distance.
- [ ] `profile_session` and `recent_diagnostics` remain useful with the game
  closed and redact user-profile paths and request identifiers.

## Safety boundary

- [ ] The MCP tool list contains no prepare/execute action, teleport, open,
  gather, combat, inventory, cooldown, auto-eat or generic console/Lua tool.
- [ ] Concurrent requests are refused, malformed/expired requests are ignored,
  and request/reply payloads stay within their documented bounds.

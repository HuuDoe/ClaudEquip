# ClaudEquip Switchboard

## What This Is

**ClaudEquip Switchboard** is a universal orchestrator plugin for AI coding agents. It keeps external CLI workers (Codex, Claude CLI, Gemini, any binary) alive across tasks, routes work by intent, and enables leader + persistent coworker collaboration via filesystem-signal communication.

- **External name:** ClaudEquip Switchboard
- **Code name:** `switchboard`
- **Config dir:** `.switchboard/`
- **Plugin namespace:** `claudequip` (e.g., `/claudequip:dispatch`)

## Project Status

- **Phase 1 scaffold built.** Core dispatch flow implemented (7 files, committed).
- **Canonical plan:** `docs/SWITCHBOARD-PRD.md` — full PRD with 4 implementation phases.
- **Background:** `docs/research/HANDOFF.md` — context from ZeroKit-dev research phase.

### Phase 1 Files (in place)

```
.claude-plugin/plugin.json       # Plugin manifest (Claude Code + Copilot CLI)
commands/dispatch.md             # /claudequip:dispatch <task>
scripts/dispatch.sh              # Task creation + delivery (security-hardened)
scripts/worker.sh                # Start/manage persistent worker (tmux)
scripts/wait-for-signal.sh       # Event-driven completion wait (inotifywait/fswatch/node)
templates/task.md.tmpl           # Task file template with YAML frontmatter
templates/config.json.tmpl       # Default provider config
```

### What's Next (Phase 2-4)

- Phase 2: Setup skill, routing logic, status/stop commands
- Phase 3: Copilot CLI smoke test + cross-platform fixes
- Phase 4: Stop hook for persistence enforcement

## Platform Compatibility

| Feature | Claude Code | Copilot CLI | Codex CLI |
|---------|------------|-------------|-----------|
| `plugin.json` | Yes | Yes | No |
| Skills (`.md`) | Yes | Yes | Yes (`~/.codex/skills/`) |
| Agents (`.md`) | Yes | Yes | Yes (inside skills) |
| Commands | Yes | Yes (subset) | Yes (native slash commands) |
| Hooks | Yes | Yes (different events) | Limited (sessionStart/stop only) |
| MCP | Yes | Yes | Yes (`codex mcp`) |

Primary targets: Claude Code + Copilot CLI. Codex is low-priority. Codex lacks plugin.json auto-load — cross-platform adaptation (commands → skills) is a planned Phase 3 task, not yet built.

## Architecture Constraints

1. **Bash + markdown only for v1** -- no TypeScript build step.
2. **Event-driven signals** -- `inotifywait` (Linux) / `fswatch` (macOS) / `node fs.watch` (fallback). No polling.
3. **Focused scope** -- persistent-worker plugin, not an orchestration framework.
4. **1 hook max for v1** -- Stop hook for persistence (Phase 4). Not 11 hooks.
5. **No MCP server for v1** -- commands cover dispatch/status/wait.
6. **Shell is the trust boundary** -- make shell scripts safe before adding layers.

## Security Requirements (non-negotiable)

These MUST be implemented in all scripts:

1. **No shell injection** -- `printf '%s'` or `process.env.*`, never string interpolation
2. **Atomic task IDs** -- `set -o noclobber` with redirect, not check-then-create
3. **Configurable sandbox** -- `.switchboard/config.json` safety block, not hardcoded flags
4. **Signals directory integrity** -- `chmod 0700`, `umask 077`
5. **Temp file cleanup** -- `trap 'rm -f "$TMPFILES"' EXIT` in every script
6. **No hardcoded binaries** -- all CLIs configurable, validated with `command -v`

## Key References

- `docs/SWITCHBOARD-PRD.md` -- canonical plan, routing tables, file structure, acceptance criteria
- `docs/research/HANDOFF.md` -- ZeroKit-dev research, architecture findings, lessons learned
- `reference/OMC-ARCHITECTURE-MAP.md` -- OMC patterns to port (atomic writes, lock files, heartbeats)
- `reference/plugin-api/` -- Claude Code plugin API reference (from official examples)
- `reference/zerokit-artifacts/` -- source files to port (push-task.sh, worker.js, signal-parser.ts)
- Official plugin examples: `/home/diabel/Desktop/myClaude/claude-code/plugins/`

## Convention: Build Only What the Platform Doesn't Provide

Claude Code natively handles: agents, commands, persistence loops, planning, team coordination.
ClaudEquip handles: keeping an external CLI process alive across tasks.
That's it. Don't rebuild what already exists.

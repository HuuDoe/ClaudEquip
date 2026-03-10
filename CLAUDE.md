# ClaudEquip — Persistent External CLI Workers for Claude Code

## What This Is

ClaudEquip is a Claude Code plugin that keeps external CLI workers (Codex, Claude, Gemini, any binary) alive across tasks. It uses filesystem-signal communication to dispatch work and detect completion without polling.

This capability does not exist in any official Claude Code plugin.

## Project Status

- **Phase:** Phase 1 scaffold built. Core dispatch flow implemented (7 files).
- **Read first:** `HANDOFF.md` — complete context from the ZeroKit-dev research phase.
- **PRD:** `SWITCHBOARD-PRD.md` — full product requirements with 4 implementation phases.

## Key Directories

- `HANDOFF.md` — full handoff document with architecture, security findings, lessons learned
- `reference/zerokit-artifacts/` — source files to port (push-task.sh, worker.js, signal-parser.ts, planning docs)
- `Previous works/` — earlier research documents (background reading, not actionable)
- Official plugin examples at `/home/diabel/Desktop/myClaude/claude-code/plugins/` — study `ralph-wiggum` and `feature-dev` first

## Architecture Constraints

1. **No TypeScript build step for v1** — markdown + bash only. Official plugins prove it works.
2. **Event-driven signals** — `inotifywait` (Linux) → `fswatch` (macOS) → `node fs.watch` (fallback). No polling.
3. **Focused scope** — persistent-worker plugin only, not an orchestration framework.
4. **1 hook max for v1** — Stop hook for persistence loop (ralph-wiggum pattern). Not 11 hooks.
5. **No MCP server for v1** — `` !`command` `` syntax in commands covers dispatch/status/wait.
6. **Shell is the trust boundary** — make shell scripts safe before adding layers on top.

## Security Requirements (from 4-agent review)

These MUST be fixed in any ported code:
1. `push-task.sh` shell injection — use `process.env.*` not string interpolation in `node -e`
2. TOCTOU race in task ID — use `set -o noclobber`
3. Sandbox bypass — make `--dangerously-bypass-approvals-and-sandbox` configurable, not hardcoded
4. Signals directory — `chmod 0700`, add nonce for integrity
5. Temp file cleanup — `trap cleanup EXIT`

## 5-File MVP Target → Phase 1 (Built)

```
claudequip/
├── .claude-plugin/plugin.json       # Plugin entry point
├── commands/dispatch.md             # /dispatch <task> — core user action
├── scripts/dispatch.sh              # Task creation + delivery (security-hardened)
├── scripts/worker.sh                # Start/manage persistent worker (any CLI)
├── scripts/wait-for-signal.sh       # Event-driven completion wait (platform-adaptive)
├── templates/task.md.tmpl           # Task file template with YAML frontmatter
└── templates/config.json.tmpl       # Default provider config
```

## Convention: Build Only What the Platform Doesn't Provide

Claude Code natively handles: agents, commands, persistence loops, planning, team coordination.
ClaudEquip handles: keeping an external CLI process alive across tasks.
That's it. Don't rebuild what already exists.

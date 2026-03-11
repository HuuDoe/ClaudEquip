# ClaudEquip Switchboard — PRD & Implementation Plan v1

> Generated: 2026-03-10
> Method: Claude Opus 4.6 + Codex CLI peer debate (xhigh effort, 2 rounds, consensus)
> Status: Ready for external agent implementation

---

## 1. Product Definition

### What It Is
**ClaudEquip Switchboard** is a universal orchestrator plugin for AI coding agents. It keeps external CLI workers (Codex, Claude CLI, Gemini, any binary) alive across tasks, routes work by intent, and promotes hierarchical collaboration — leader + persistent coworkers — without siloed context or context flooding.

### What It Is Not
- Not an orchestration framework (OMC already exists for that)
- Not a model wrapper (codeagent-wrapper already exists)
- Not a Claude-only tool (works on Claude Code AND GitHub Copilot CLI)

### Core Value Proposition
1. **Persistent workers** — External CLI processes survive across tasks (no cold-start penalty)
2. **Intent-based routing** — Right model for the right job via policy-layer task classes
3. **Cross-platform** — One plugin works on Claude Code and GitHub Copilot CLI
4. **Collaborative independence** — "Shared facts, private reasoning" between agents

### Naming Convention
- **External name:** ClaudEquip Switchboard
- **Code name:** `switchboard`
- **Config dir:** `.switchboard/`
- **Plugin namespace:** `claudequip` (e.g., `/claudequip:dispatch`, `/claudequip:setup`)

---

## 2. Architecture

### 2.1 Platform Compatibility (Confirmed Facts)

| Feature | Claude Code | GitHub Copilot CLI | Codex CLI |
|---------|------------|-------------------|-----------|
| `plugin.json` | `.claude-plugin/` | `.claude-plugin/` (also `.github/plugin/`) | Not documented |
| Skills (`.md`) | `.claude/skills/` | `.claude/skills/` + `.copilot/skills/` | `~/.codex/skills/` (SKILL.md format) |
| Agents (`.md`) | `.claude/agents/` | `.claude/agents/` | `agents/` inside skills |
| Commands (`.md`) | `commands/` with frontmatter | `commands/` (subset: no `argument-hint`, no `model`) | Not documented |
| Hooks | `hooks.json` (Stop, PreToolUse, etc.) | `hooks.json` (agentStop, subagentStop, etc.) | Not documented |
| MCP Servers | `.mcp.json` | `.mcp.json` | `codex mcp` subcommand |
| Model Selection | Native tiers (Haiku/Sonnet/Opus) | `--model` flag (GPT/Claude/Gemini) | `--model` flag |
| Skill Marketplace | Community plugins | `copilot plugin marketplace` | `github.com/openai/skills` (curated + experimental) |
| Skill Installer | Manual / `skill-install` | `copilot plugin install` | Built-in `skill-installer` system skill |

**Conclusion:** All three platforms support skills with similar structure. Claude Code and Copilot share the deepest compatibility (plugin.json, hooks, commands). Codex shares skills/agents but lacks plugin.json and hooks. The real adaptation layer is for hooks and commands, not skills.

### 2.2 High-Level Architecture

```
┌─────────────────────────────────────────────────────┐
│              Plugin Entry Point                      │
│  .claude-plugin/plugin.json                         │
│  (loads on both Claude Code and Copilot CLI)         │
└─────────────────────┬───────────────────────────────┘
                      │
         ┌────────────┼────────────┐
         │            │            │
    ┌────▼────┐  ┌────▼────┐  ┌───▼─────┐
    │Commands │  │ Skills  │  │  Hooks  │
    │         │  │         │  │         │
    │dispatch │  │ setup   │  │ stop    │
    │status   │  │         │  │ (v1: 1) │
    │stop     │  │         │  │         │
    └────┬────┘  └────┬────┘  └────┬────┘
         │            │            │
         └────────────┼────────────┘
                      │
         ┌────────────▼────────────┐
         │     scripts/ (bash)     │
         │                         │
         │  switchboard.sh         │  ← Core orchestrator
         │  worker.sh              │  ← Worker lifecycle
         │  dispatch.sh            │  ← Task dispatch
         │  wait-for-signal.sh     │  ← Event-driven wait
         │  setup.sh               │  ← Interactive config
         └────────────┬────────────┘
                      │
         ┌────────────▼────────────┐
         │   .switchboard/         │  ← Runtime state
         │                         │
         │  config.json            │  ← User preferences
         │  workers/               │  ← Worker state
         │  tasks/                 │  ← Task queue
         │  signals/               │  ← Completion signals
         └─────────────────────────┘
```

### 2.3 Host Seam (Data-Only, No Code Split)

For v1, one source tree serves both hosts. A tiny data seam handles known differences:

```json
{
  "host_config": {
    "claude": {
      "stop_hook_event": "Stop",
      "command_supports_model": true,
      "command_supports_argument_hint": true
    },
    "copilot": {
      "stop_hook_event": "agentStop",
      "command_supports_model": false,
      "command_supports_argument_hint": false
    }
  }
}
```

**Split trigger conditions (defer until one happens):**
- Need Claude-only command frontmatter fields
- Need lifecycle hooks (agentStop vs Stop diverge)
- Copilot command behavior diverges in empirical testing

---

## 3. Task Routing

### 3.1 Policy-Layer Model Routing

Route by **task class**, not model ID. Classes resolve to host-specific models at runtime.

| Task Class | Intent | Claude Code | Copilot CLI | Codex CLI |
|------------|--------|-------------|-------------|-----------|
| `fast` | Quick lookup, simple edit | Haiku | Haiku / GPT-4o-mini | o4-mini |
| `balanced` | General implementation | Sonnet | Sonnet / GPT-4o | o4-mini |
| `deep` | Architecture, complex reasoning | Opus | Opus / GPT-o3 | o3 |
| `review` | Code review, security audit | Sonnet (read-only) | Sonnet (read-only) | o4-mini |
| `external` | Dispatch to persistent worker | N/A (dispatches) | N/A (dispatches) | N/A (is the worker) |

### 3.2 Routing Configuration (`.switchboard/config.json`)

```json
{
  "version": 1,
  "providers": {
    "codex": {
      "enabled": true,
      "binary": "codex",
      "default_model": null,
      "flags": ["--full-auto"]
    },
    "copilot": {
      "enabled": false,
      "binary": "gh copilot",
      "default_model": null,
      "flags": []
    },
    "gemini": {
      "enabled": false,
      "binary": "gemini",
      "default_model": null,
      "flags": []
    }
  },
  "routing": {
    "fast": "leader",
    "balanced": "leader",
    "deep": "leader",
    "review": "codex",
    "external": "codex"
  },
  "concurrency": {
    "max_workers": 1,
    "task_timeout_seconds": 600
  },
  "safety": {
    "sandbox_bypass": false,
    "approval_bypass": false,
    "allowed_bypass_flags": []
  }
}
```

---

## 4. Worker Protocol (v1)

### 4.1 Task Dispatch

**Task file:** `.switchboard/tasks/{id}.task.md`

```markdown
---
task_id: "task-003"
task_class: "review"
done_path: ".switchboard/signals/task-003.done.json"
owned_paths:
  - "src/auth/"
  - "src/middleware/auth.ts"
acceptance_criteria:
  - "No OWASP Top 10 vulnerabilities"
  - "All existing tests pass"
created_at: "2026-03-10T15:00:00Z"
---

## Objective
Review the authentication module for security vulnerabilities.

## Context
Recent changes added JWT token handling in src/auth/jwt.ts.
The middleware at src/middleware/auth.ts was updated to validate tokens.

## Constraints
- Do not modify files outside owned_paths
- Run existing tests before marking complete
```

### 4.2 Task Delivery

1. Write `.task.md` atomically (temp file + rename)
2. If worker is a tmux session: `tmux send-keys` with pointer to task file
3. Worker reads task file, executes, writes done signal

### 4.3 Completion Signal

**Done file:** `.switchboard/signals/{id}.done.json`

```json
{
  "task_id": "task-003",
  "status": "completed",
  "summary": "No critical vulnerabilities found. 2 medium-severity issues flagged.",
  "checks": [
    {"name": "tests", "exit_code": 0},
    {"name": "lint", "exit_code": 0}
  ],
  "output_path": ".switchboard/tasks/task-003.result.md",
  "timestamp": "2026-03-10T15:12:00Z"
}
```

### 4.4 Signal Detection

**Event-driven, not polling:**
```bash
# Linux
inotifywait -q -e create,moved_to ".switchboard/signals/" --include ".*\\.done\\.json"

# macOS
fswatch -1 -e ".*" -i "\\.done\\.json$" ".switchboard/signals/"

# Fallback
node -e "require('fs').watch('.switchboard/signals/',(_,f)=>{if(f.endsWith('.done.json'))process.exit(0)})"
```

---

## 5. Context Sharing Model

### "Shared Facts, Private Reasoning"

| Shared (visible to all) | Private (per agent) |
|--------------------------|---------------------|
| Task registry (`.switchboard/tasks/`) | Full conversation transcript |
| Decision log (`.switchboard/decisions.jsonl`) | Internal reasoning / chain-of-thought |
| Artifacts / output files | Working drafts |
| Worker heartbeats | Model-specific prompts |
| Completion signals | Error recovery attempts |

### Context Injection (per task dispatch)

Each task packet contains ONLY:
- **Objective** — what to accomplish
- **Owned paths** — which files the worker owns
- **Selected skills** — curated skill references (paths, not contents)
- **Relevant decisions** — filtered from decision log
- **Acceptance criteria** — machine-checkable completion conditions

Maximum task envelope: ~500 tokens of context. Stable context (CONVENTIONS.md, project rules) loaded once at worker startup, referenced by path thereafter.

---

## 6. File Structure (v1)

```
claudequip/
├── .claude-plugin/
│   └── plugin.json              # Plugin manifest (works on Claude + Copilot)
│
├── commands/
│   ├── dispatch.md              # /claudequip:dispatch <task> — core dispatch
│   ├── status.md                # /claudequip:status — worker health
│   └── stop.md                  # /claudequip:stop — graceful shutdown
│
├── skills/
│   └── setup/
│       └── SKILL.md             # /claudequip:setup — interactive first-run config
│
├── hooks/
│   └── hooks.json               # Stop hook only (persistence enforcement)
│
├── scripts/
│   ├── switchboard.sh           # Core orchestrator (dispatch routing)
│   ├── worker.sh                # Worker lifecycle (start/stop/health)
│   ├── dispatch.sh              # Task creation + delivery
│   ├── wait-for-signal.sh       # Event-driven completion wait
│   └── setup.sh                 # Config generation
│
├── templates/
│   ├── task.md.tmpl             # Task file template
│   └── config.json.tmpl         # Default config template
│
└── README.md
```

**Total: ~15 files, ~1500 lines (bash + markdown).**

---

## 7. Interactive Setup Flow

On `/claudequip:setup`:

```
┌─────────────────────────────────────────┐
│  ClaudEquip Switchboard — Setup         │
│                                         │
│  Detected host: Claude Code             │
│  Available CLIs: codex ✓  copilot ✓     │
│                                         │
│  1. Enable providers:                   │
│     [x] Codex CLI                       │
│     [ ] Copilot CLI (as worker)         │
│     [ ] Gemini CLI                      │
│     [ ] Custom binary                   │
│                                         │
│  2. Default routing:                    │
│     review tasks → codex                │
│     external tasks → codex              │
│     (fast/balanced/deep → leader)       │
│                                         │
│  3. Safety:                             │
│     Sandbox bypass: OFF                 │
│     Approval bypass: OFF                │
│                                         │
│  Config written to .switchboard/config.json
└─────────────────────────────────────────┘
```

**Defaults:**
- Inherit host's current default model
- Cross-provider routing off by default
- Only detected+enabled providers get workers
- Sandbox/approval bypass OFF (explicit allowlist only)

---

## 8. Security Requirements (Non-Negotiable)

Carried forward from 4-agent security review, all must be implemented:

| # | Requirement | Implementation |
|---|-------------|----------------|
| 1 | No shell injection | All values via `process.env.*` or `printf '%s'`, never string interpolation in `node -e` or heredocs |
| 2 | Atomic task IDs | `set -o noclobber` with redirect, not check-then-create |
| 3 | Configurable sandbox | `.switchboard/config.json` safety block, not hardcoded flags |
| 4 | Signals directory integrity | `chmod 0700` on creation, `umask 077` in scripts |
| 5 | Temp file cleanup | `trap 'rm -f "$TMPFILES"' EXIT` in every script |
| 6 | No hardcoded binaries | All CLIs configurable via config, with `command -v` validation |

---

## 9. Implementation Phases

### Phase 1: Core Dispatch (v1.0)
**Goal:** Leader can dispatch one task to one persistent Codex worker and get a completion signal.

**Files to create:**
1. `.claude-plugin/plugin.json` — manifest
2. `commands/dispatch.md` — slash command
3. `scripts/worker.sh` — tmux session management (start/stop/status)
4. `scripts/dispatch.sh` — task file creation + send-keys delivery
5. `scripts/wait-for-signal.sh` — inotifywait/fswatch event-driven wait
6. `templates/task.md.tmpl` — task file template
7. `templates/config.json.tmpl` — default config

**Acceptance criteria:**
- [ ] Worker starts in tmux, persists across 3+ sequential tasks without restart
- [ ] Task dispatch writes atomic `.task.md` with YAML frontmatter
- [ ] Completion detected via inotifywait (no polling)
- [ ] All 6 security requirements pass
- [ ] Works from Claude Code session

### Phase 2: Setup & Routing (v1.1)
**Goal:** Interactive setup, multi-provider config, intent-based routing.

**Files to create:**
8. `skills/setup/SKILL.md` — setup skill
9. `scripts/setup.sh` — config generation
10. `scripts/switchboard.sh` — routing logic (task class → provider)
11. `commands/status.md` — worker health command
12. `commands/stop.md` — graceful shutdown command

**Acceptance criteria:**
- [ ] `/claudequip:setup` generates valid config
- [ ] Routing resolves task classes to configured providers
- [ ] Status shows worker health (heartbeat freshness)
- [ ] Graceful shutdown sends signal, waits, then kills

### Phase 3: Cross-Platform (v1.2)
**Goal:** Verify and ship Copilot CLI compatibility.

**Tasks:**
13. Smoke test: install plugin in Copilot CLI, verify skills/agents/commands load
14. Fix any command frontmatter incompatibilities
15. Add host detection (`claude` vs `copilot`) to scripts
16. Document platform-specific behavior

**Acceptance criteria:**
- [ ] Same plugin.json loads in both Claude Code and Copilot CLI
- [ ] At least one shared skill works identically on both
- [ ] Commands work on both (or documented workaround)

### Phase 4: Persistence Hook (v1.3)
**Goal:** Stop hook keeps leader working until all dispatched tasks complete.

**Files to create:**
17. `hooks/hooks.json` — Stop hook registration
18. `scripts/stop-hook.sh` — persistence check (are all tasks done?)

**Acceptance criteria:**
- [ ] Leader doesn't stop while tasks are in-flight
- [ ] Clean exit when all tasks complete
- [ ] Cancel mechanism works (`/claudequip:stop --force`)

---

## 10. Codex CLI Adapter

Codex shares the skill/agent structure (`~/.codex/skills/` with `SKILL.md` + `agents/`) but lacks plugin.json, hooks, and commands. The adaptation layer is narrower than originally assumed:

**What Codex already has:**
- Skills with `SKILL.md` format (same structure as Claude/Copilot)
- Agents inside skills (`agents/` subdirectory)
- Built-in skill installer + creator system skills
- MCP server support (`codex mcp`)
- Curated skill marketplace (`github.com/openai/skills`)

**What Codex lacks (adaptation needed):**
- `plugin.json` manifest — Codex discovers skills by directory, not plugin manifest
- `hooks.json` — no hook event system for persistence enforcement
- `commands/` — no slash-command support
- The Stop hook (persistence loop) cannot work on Codex natively

**Dispatch flow (unchanged from original design):**

```
Leader (Claude Code / Copilot)
  │
  │  /claudequip:dispatch "review auth module" --class review
  │
  ▼
switchboard.sh
  │  resolves: review → codex provider
  │
  ▼
dispatch.sh
  │  writes: .switchboard/tasks/004.task.md
  │  creates: tmux session "switchboard-codex-1"
  │  sends: tmux send-keys "codex -p 'Read .switchboard/tasks/004.task.md and execute' --full-auto"
  │
  ▼
wait-for-signal.sh
  │  inotifywait .switchboard/signals/ → detects 004.done.json
  │
  ▼
Leader reads result, continues
```

The adapter is the **task file format + send-keys delivery**, not a plugin hook.

---

## 11. Decision Log (Consensus from Debate)

| Decision | Rationale | Confidence |
|----------|-----------|------------|
| Name: "Switchboard" | Conveys routing across persistent endpoints without vendor lock-in | High |
| One plugin, no preemptive split | Claude + Copilot share substrate; split only when forced | High |
| Codex adaptation is hooks/commands, not skills | Codex has skills+agents but lacks plugin.json/hooks/commands | High |
| Policy-layer routing (task classes) | Abstracts over model families; resolves per host | High |
| Pointer file = v1 protocol | `.task.md` with YAML frontmatter + `.done.json` is sufficient | High |
| `/switchboard setup` as skill | Explicit > implicit; more reliable than SessionStart hook | High |
| "Shared facts, private reasoning" | Task registry shared, transcripts private, distilled memos | High |
| v1 = leader + one coworker | Prove single-worker before adding complexity | High |
| Bash + markdown only for v1 | No build step; official plugins prove it works | High |
| Hook split deferred | No evidence of incompatibility yet; smoke test first | High |

---

## 12. Open Questions (To Resolve During Implementation)

1. Does one plugin directory load unchanged in both Claude Code and Copilot CLI for `commands/`?
2. For `.task.md` frontmatter, use YAML or TOML? (Recommendation: YAML, more universal)
3. When phase 2 adds hooks, render one hook source per host or separate files?
4. Should the decision log be JSONL or Markdown? (Recommendation: JSONL for machine consumption)
5. What's the right heartbeat interval? (Recommendation: 30s, matching OMC)

---

## 13. External Agent Instructions

**To implement this plan, an external agent should:**

1. Read this document completely
2. Read `reference/OMC-ARCHITECTURE-MAP.md` for patterns to adopt (Section 13: "What to Take")
3. Read `reference/zerokit-artifacts/push-task.sh` and `worker.js` for reference implementations
4. Implement Phase 1 first (files 1-7)
5. Run the Phase 1 acceptance criteria before moving to Phase 2
6. Security requirements are non-negotiable — implement all 6 before any testing

**Key patterns to port from OMC:**
- Atomic file writes (temp file + rename)
- Lock file task claiming (`O_CREAT|O_EXCL`)
- Heartbeat freshness check
- YAML frontmatter in markdown for structured data

**Key patterns to NOT port from OMC:**
- TypeScript build system (we're bash + markdown)
- 150-file hook system (we have 1 hook)
- HUD / notifications / providers
- Model routing scorer (we use policy-layer classes)

---

*Generated via codex-think-about peer debate. Claude Opus 4.6 + Codex CLI. 2 rounds, xhigh effort, consensus reached on all 7 questions.*

---
date: 2026-03-01
author:
  - Claude Opus 4.6
  - Codex (peer review)
method: codex-think-about peer debate
tags:
  - persistent-codex
  - omc-pr
  - implementation-plan
  - architecture
status: draft
---
[[Gaps of Dual Agent setup]]
# Persistent Codex Worker — OMC PR Implementation Plan

## Executive Summary

The persistent Codex worker is a novel feature that keeps a CLI worker alive across multiple tasks, avoiding cold-start overhead and preserving context. It is **not currently PR-compatible** with OMC due to mismatched signal paths, missing reliability features, and divergent lifecycle expectations. This plan describes how to refactor it into an OMC-native feature.

**Verdict**: ~70% aligned today. The core concept (persistent pane reuse) is sound and fills a real gap in OMC. The implementation needs a TypeScript rewrite using OMC abstractions, with persistence as an opt-in mode flag.

---

## 1. Compatibility Assessment

### What's Compatible (No Changes Needed)
| Feature | Status | Notes |
|---------|--------|-------|
| Task storage path | ALIGNED | `.omc/state/team/persistent-codex/tasks/{id}.json` matches OMC's `TeamPaths.tasks()` |
| Ready detection | ALIGNED | `paneLooksReady()` uses identical regex patterns |
| Trust prompt handling | ALIGNED | `paneHasTrustPrompt()` matches OMC |
| Busy detection | ALIGNED | `paneHasActiveTask()` matches OMC |
| Task ID format | ALIGNED | Auto-incrementing string IDs |
| Self-verification | ALIGNED | tsc/lint before done signal |
| Learnings accumulation | ALIGNED | Same concept as OMC's wisdom/notepad |

### What's Incompatible (Must Fix)
| Feature | Gap | Impact |
|---------|-----|--------|
| Done signal path | Writes to `.omc/persistent-codex/signals/` instead of `.omc/state/team/<name>/workers/<worker>/done.json` | OMC monitor/watchdog can't detect completion |
| Done signal format | Missing `summary` field, no `failed` status | OMC result collection fails |
| Worker lifecycle | Persistent (stays alive) vs OMC's one-shot (exits after done) | OMC runtime kills pane on completion |
| Worker overlay | Uses `CONVENTIONS.md` instead of `AGENTS.md` overlay with protocol spec | Worker doesn't know OMC's inbox/heartbeat/shutdown protocol |
| Heartbeat | Not implemented | OMC watchdog can't distinguish "working" from "frozen" |
| Watchdog | Not implemented | Dead panes go undetected |
| Copy-mode protection | Not implemented | Silent message drops possible |
| Adaptive retry | Not implemented | Stuck send-keys not recovered |
| Task claiming | Direct assignment, no locking | Safe for single-worker but incompatible with multi-worker |
| Failure sidecar | Not implemented | No retry tracking or escalation |
| Shutdown protocol | Not implemented | Pane lives forever, resource leak |
| Path sanitization | Not implemented | Potential directory traversal |
| Kitty dependency | Hard-coded | Not portable to other terminals |

### What's Novel (Preserve in PR)
| Innovation | Value | PR Strategy |
|------------|-------|-------------|
| Persistent TUI pane | Eliminates 4-8s cold start per task | Core feature of persistent mode |
| File-based task delivery | No size limit, inspectable on disk | Replace OMC's 200-char send-keys limit |
| Separate terminal window | Visual separation, multi-monitor | Optional via config flag |
| CONVENTIONS.md injection | Compensates for Codex's lack of session memory | Integrate into overlay generation |
| Context accumulation (learnings.md) | Cross-task knowledge | Integrate into OMC notepad/wisdom |

---

## 2. Architecture Design

### Core Principle
Persistence is a **mode flag** on OMC's existing runtime, not a parallel system.

```
                    OMC Runtime (runtime.ts)
                    ┌──────────────────────┐
                    │  persistent: false    │  ← existing behavior (one-shot)
                    │  persistent: true     │  ← new behavior (reuse pane)
                    └──────────────────────┘
                              │
                    ┌─────────┴─────────┐
                    │                   │
              one-shot mode       persistent mode
              (spawn → run →      (spawn → run →
               signal → kill)      signal → wait →
                                   next task → ...)
```

### Key Design Decisions

1. **Extend `runtime.ts`, don't create `persistent-runtime.ts`** — One runtime with a flag avoids parallel maintenance burden.

2. **Extend existing MCP tools only** — Add `persistent: true` to `omc_run_team_start`, add enqueue capability to `omc_run_team_wait` or as a new action on existing tools. No new top-level MCP tools. Source: `src/mcp/team-server.ts` (not `bridge/mcp-server.cjs`).

3. **Layered context: path-reference by default, delta-only per task** — Stable context (CONVENTIONS.md, learnings.md) is loaded once at worker startup via the persistent overlay and referenced by path thereafter. Per-task envelopes contain ONLY delta context: subject, description, acceptance criteria, and task-specific file paths. Full stable context is re-injected only on explicit refresh or worker restart. Strict per-task token budget: 300 tokens max for delta envelope. Sanitized via `sanitizePromptContent()` from `worker-bootstrap.ts`. This implements Principle C (layered context) and Recommended Standard #4 (thin task envelope).

4. **Make terminal window optional** — `OMC_PERSISTENT_TERMINAL` env var: `kitty` | `alacritty` | `wezterm` | `none` (default: `none`, uses tmux-only).

5. **Provider-agnostic for interactive TUI agents only** — Use `model-contract.ts` but **disable persistence for `supportsPromptMode` agents** that lack interactive TUI. Guard: if `supportsPromptMode` is true, do NOT use `--prompt` flag in persistent mode (force interactive mode). For agents that are prompt-mode-only (no interactive fallback), reject with error. Check lives in `worker-bootstrap.ts` at overlay generation time.

6. **Long-lived runtime loop** — Persistent mode must keep the runtime process alive. Skip `shutdownTeam()` on task completion. Define explicit exit: `stop` action or configurable max timeout (default: OMC's `taskTimeoutMs` or codex-skills' max, whichever larger).

7. **Disk-based task discovery** — In persistent mode, the task directory is the source of truth (not in-memory `config.tasks`). Runtime loop scans task directory for pending tasks. **Runtime never allocates IDs** — it only reads and claims tasks. All ID allocation is done by `team-server.ts` via a global monotonic counter file (see MCP section).

8. **v1: single-worker persistent; v2: multi-worker with locking** — v1 uses direct assignment (safe for single worker). v2 reuses `withTaskLock`/`findNextTask` from `task-file-ops.ts` for atomic claiming.

9. **Integrate with OMC monitoring** — Persistent workers must register via `team-registration.ts`, emit heartbeats, and appear in `team-status.ts` / usage-tracker. Not invisible to OMC tooling.

10. **Intent routing and task decomposition contract** — The orchestrator (Claude) classifies each request by intent before dispatching: `explore`, `implement`, `fix`, `verify`, `review`, `document`. Routing rules map intents to agent types (see CLAUDE.md semantic_routing table). Task schema for enqueued work extends `{subject, description}` with: `type` (intent category), `acceptanceCriteria` (array of machine-checkable conditions), `dependencies` (array of task IDs that must complete first — flat ordering, not full DAG for v1), and `priority` (number, lower = higher priority). Enforcement: `team-server.ts` validates schema on enqueue; skill workflow provides intent classification. This implements Canonical Layers 1-2 and Blueprint Lead-role responsibilities.

11. **Protocol completeness in v1: failure sidecar, retry, and audit** — v1 includes:
    - Per-task failure sidecar: `tasks/{id}.failure.json` written on task failure with `{error, timestamp, attempt, workerName}`.
    - Retry counter: max 2 retries per task (configurable). `task-file-ops.ts`'s `writeTaskFailure()` increments attempt count. `isTaskRetryExhausted()` triggers escalation (mark task `failed`, notify orchestrator via outbox).
    - Append-only audit trail: `audit.jsonl` under `.omc/state/team/<team>/` with lifecycle events: `{event, taskId, timestamp, details}` for task-created, task-assigned, task-completed, task-failed, worker-started, worker-stopped, heartbeat-stale.
    This implements Recovery Layer and Recommended Standard #3.

12. **Machine-checkable verification gates** — Done signals must include a `verification` payload:
    ```json
    {
      "checks": [{"name": "tsc", "exitCode": 0}, {"name": "lint", "exitCode": 0}],
      "outputPath": "path/to/result",
      "outputDigest": "sha256:...",
      "timestamp": "ISO8601"
    }
    ```
    Runtime enforces schema validation before transitioning task to `completed`. If `verification` is missing or any check has non-zero exit code, task stays `in_progress` and worker is prompted to fix. This implements Principle D and Recommended Standard #6.

13. **Strict naming separation** — Canonical user-facing trigger: `persistent-worker` (or shorthand `pw`). Hard routing rules:
    - `/team` or `team` keyword → OMC native team mode (Claude Code teams)
    - `/omc-teams` or `codex`/`gemini` keyword → OMC tmux CLI workers (one-shot)
    - `/persistent-worker` or `pw` keyword → persistent worker mode (this feature)
    - Never use `team` in persistent-worker namespace. Skill trigger words: `"persistent worker"`, `"persistent codex"`, `"keep codex alive"`, `"pw"`.
    This implements Recommended Standard #5 and resolves the documented "use team" confusion.

14. **Acceptance metrics from comparative matrix** — Measurable targets for v1:
    - **Persistence**: worker survives across 10+ sequential tasks without restart.
    - **Context efficiency**: per-task delta envelope ≤300 tokens; stable context loaded once at startup only.
    - **Token efficiency**: ≥40% token reduction vs one-shot mode (measured by total tokens for 5-task sequence).
    - **Error handling maturity**: watchdog detects stall within 3min, failure sidecar written within 5s of failure, retry executes within 10s.
    - **Performance**: cold-start elimination (0s vs 4-8s baseline); task handoff latency ≤2s (control file detection).
    - **Completion reliability**: ≥95% of tasks reach terminal state (completed or failed) without manual intervention.
    These are testable acceptance criteria for the PR, not aspirational goals.

---

## 3. Implementation Phases

### Phase 1: TypeScript Core (OMC `src/team/`)

**New/modified files:**

#### `src/team/runtime.ts` — Add persistent mode (ISSUE-1, ISSUE-2 fixes)
```
Changes:
- Add `persistent?: boolean` to TeamConfig interface (types.ts)
- In startTeam(): if persistent, create detached tmux session instead of split pane
- CRITICAL (ISSUE-1): Add persistent runtime loop that:
  - Does NOT call shutdownTeam() on task completion
  - Keeps the runtime process alive in a while-loop
  - Scans task directory for new pending tasks (disk-based discovery, ISSUE-2)
  - Uses nextTaskFromDir() instead of nextPendingTaskIndex(config.tasks)
  - Runtime NEVER allocates task IDs — only reads and claims existing tasks
  - Exits only on: explicit 'stop' action, max timeout reached, or fatal error
- Add processControlQueue(): reads control dir, imports enqueue.json files
    (task files already written by team-server.ts), moves to .processed/
- Add stopPersistentWorker(): sends graceful shutdown, waits, then kills
- On task completion:
    1. Parse done signal — validate verification payload schema:
       {checks: [{name, exitCode}], outputPath, outputDigest, timestamp}
    2. If verification missing or any check has non-zero exit code:
       keep task in_progress, send inbox message to worker prompting fix
    3. If verification passes: update task status to completed,
       write audit event (task-completed), clear done.json, loop back to scan
    4. On task failure: write failure sidecar, increment retry counter,
       re-queue if retries remaining, else mark failed + write audit event
       + notify orchestrator via outbox
```

#### `src/team/tmux-session.ts` — Add detached session support
```
Changes:
- Add createDetachedSession(sessionName, cwd, cmd) function
  - Uses `tmux new-session -d -s <name>` instead of split-window
- Add optional terminal window opener:
  - Detect available terminal (kitty/alacritty/wezterm)
  - Open attached to the tmux session
  - Configurable via env var or config
- Export reusePaneIfAlive(sessionName) for persistent mode
```

#### `src/team/worker-bootstrap.ts` — Persistent overlay variant (ISSUE-5, ISSUE-6 fixes)
```
Changes:
- Add generatePersistentOverlay() that includes:
  - Standard OMC protocol (inbox, heartbeat, done signal)
  - "Wait for next task after completion" instruction
  - CONVENTIONS.md content — loaded ONCE at startup, referenced by path
    thereafter. Sanitized via sanitizePromptContent().
  - Learnings.md content — same: loaded once at startup, path-referenced.
  - Self-verification requirements with machine-checkable evidence schema
    (verification payload: checks[], outputPath, outputDigest, timestamp)
  - Per-task delta envelope template: subject + description +
    acceptanceCriteria + file paths only (≤300 tokens)
- ISSUE-6: Add guard that rejects persistent mode for prompt-mode-only agents
  - Check model-contract.ts: if supportsPromptMode is true, do NOT use
    --prompt flag in persistent mode (force interactive mode instead)
  - For agents that are prompt-mode-only with no interactive fallback,
    reject with error "Persistent mode requires interactive agent"
  - Detection: maintain an explicit allowlist of persistent-capable agents
    using actual model-contract.ts agent types: ['codex', 'claude']
    (NOT 'claude-code' — that is not a valid OMC agent type)
  - Check lives in worker-bootstrap.ts at overlay generation time
- Keep generateWorkerOverlay() unchanged for one-shot mode
```

#### `src/team/state-paths.ts` — Persistent worker paths
```
Changes:
- Add persistentWorkerDir(teamName) helper
- Add persistentDone(teamName) helper
- Add conventionsFile(teamName) and learningsFile(teamName) helpers
```

#### `src/team/task-file-ops.ts` — Locking strategy for persistent mode (ISSUE-3)
```
v1 (single-worker): Add failure sidecar and audit trail:
- Per-task failure sidecar: writeTaskFailure() writes tasks/{id}.failure.json
  with {error, timestamp, attempt, workerName} on task failure
- Retry counter: max 2 retries (configurable). isTaskRetryExhausted()
  triggers escalation (mark task 'failed', notify orchestrator via outbox)
- Append-only audit trail: appendAuditEvent() writes to
  .omc/state/team/<team>/audit.jsonl with {event, taskId, timestamp, details}
  Events: task-created, task-assigned, task-completed, task-failed,
  worker-started, worker-stopped, heartbeat-stale
- Direct assignment is safe for single worker

v2 (multi-worker persistent): Reuse existing locking infrastructure:
- Use withTaskLock() for atomic task claiming
- Use findNextTask() or assignTask() under lock
- Use writeTaskFailure() for retry tracking
- Use isTaskRetryExhausted() for escalation
- Add scanTaskDir(): list pending tasks from disk (supports dynamic enqueue)

The plan explicitly scopes v1 to single-worker persistent mode.
Multi-worker persistence is v2 and REQUIRES task-file-ops locking.
```

#### `src/team/model-contract.ts` — No changes needed
```
Existing contracts for codex/claude/gemini already provide the right
binary, args, and launch patterns. Persistent mode is orthogonal.
```

### Phase 2: Bridge/MCP Layer (ISSUE-4, ISSUE-7 fixes)

#### `src/team/runtime-cli.ts` — Extend for persistent mode (R2-ISSUE-2: IPC mechanism)
```
Changes:
- Accept `persistent: true` in stdin JSON config
- Route to persistent lifecycle loop in startTeam()
- CRITICAL (R2-ISSUE-2): Persistent runtime does NOT use stdin for enqueue/stop.
  Instead, uses file-based control queue:
  - Control dir: .omc/state/team/<team>/control/
  - Enqueue: team-server.ts writes {taskId}.enqueue.json to control dir
  - Stop: team-server.ts writes stop.json to control dir
  - Runtime loop polls control dir every 2s alongside task dir scan
  - This decouples the MCP tool (writes file) from the runtime (reads file)
  - No IPC, no socket, no second process — just filesystem
- On enqueue.json detected: move to control/.processed/, import task, trigger assignment
- On stop.json detected: move to control/.processed/, graceful shutdown
- On restart: scan control/ for unprocessed files, skip any whose taskId
  already exists in tasks/ (idempotency). Process remaining, then move to .processed/
- Periodic cleanup: delete .processed/ files older than 1 hour
- ISSUE-1: persistent runtime loop keeps process alive until explicit stop
```

#### `src/mcp/team-server.ts` — Extend existing tools ONLY (ISSUE-4)
```
NOTE: Source is src/mcp/team-server.ts, NOT bridge/mcp-server.cjs

Changes to omc_run_team_start:
- Add optional `persistent` parameter (boolean, default false)
- When persistent=true, starts persistent worker and returns immediately
- Returns { jobId, persistent: true, sessionName }

Changes to omc_run_team_wait (add enqueue capability):
- Add optional `enqueue` parameter: { subject, description, type, acceptanceCriteria, dependencies, priority }
  - type: intent category — 'explore' | 'implement' | 'fix' | 'verify' | 'review' | 'document'
    (required, enforced by schema validation)
  - acceptanceCriteria: array of machine-checkable conditions (required, ≥1 entry)
    e.g. ["tsc --noEmit passes", "test file exists and passes", "no new lint errors"]
  - dependencies: array of task IDs that must complete first (optional, default [])
  - priority: number, lower = higher priority (optional, default 10)
- Schema validation on enqueue: reject if type or acceptanceCriteria missing
- When enqueue is provided AND job is persistent:
  - Task ID allocation: use a global monotonic counter file at
    .omc/state/team/<team>/next-task-id (NOT withTaskLock which requires taskId).
    Allocation protocol:
    1. Acquire exclusive flock() on next-task-id.lock
    2. Read current counter from next-task-id (or 1 if missing)
    3. Write counter+1 back atomically
    4. Release lock
    5. Use counter as new task ID
    This is a global lock independent of any task, preventing all races.
    Only team-server.ts calls this allocator. Runtime never allocates IDs.
    Platform portability: use Node.js `fs.open()` with `O_EXCL` flag as
    the locking primitive (works on all platforms). On Unix, `flock()` via
    `fs-ext` is preferred if available; on Windows, `O_EXCL` create-lock
    is the fallback. v1 scope: Unix-like only (Linux/macOS); Windows
    support deferred to v2 with explicit "persistent mode requires
    Unix-like OS" guard at startup.
  - Write task JSON to .omc/state/team/<team>/tasks/{id}.json (under lock)
  - Write {id}.enqueue.json to .omc/state/team/<team>/control/ (after lock released)
  - Runtime loop detects control file, picks up new task
  - Return { taskId, status: "queued" }
- This avoids a new top-level tool — enqueue is an action on the
  existing wait/interaction tool

Extend omc_run_team_status:
- When persistent=true, also show pane health, current task, heartbeat age

Extend omc_run_team_cleanup:
- When persistent=true, send graceful shutdown, wait, kill if needed

NO new top-level MCP tools. All persistent functionality via existing tools.
```

#### `src/team/team-registration.ts` — Register persistent workers (ISSUE-7)
```
Changes:
- Add registerPersistentWorker(teamName, workerName, paneId)
- Persistent workers appear in listMcpWorkers() results
- Heartbeat file written on registration and updated periodically
- Deregistration on stop/cleanup
```

#### `src/team/team-status.ts` — Show persistent worker status (ISSUE-7)
```
Changes:
- Include persistent workers in status output
- Show: pane alive, current task, heartbeat age, tasks completed count
- Flag stale heartbeats (>3min) as WARNING
```

### Phase 3: Skill Definition

#### `skills/persistent-worker/SKILL.md`
```
Skill definition:
- Trigger: "persistent worker", "persistent codex", "keep codex alive"
- Workflow:
  1. Start persistent worker via omc_run_team_start(persistent=true)
  2. Enqueue tasks via omc_run_team_wait(enqueue={subject, description, type, acceptanceCriteria, dependencies?, priority?})
  3. Poll for completion via omc_run_team_status
  4. Stop when done via omc_run_team_cleanup
- Includes CONVENTIONS.md template and learnings protocol
- NO references to omc_persistent_enqueue (removed per consensus)
```

### Phase 4: CLAUDE.md Template Updates

```
Changes to CLAUDE.md model_routing section:
- Add persistent worker as alternative to push-task.sh
- Document MCP tool interface (existing tools with persistent flag)
- Keep push-task.sh as backward-compatible wrapper

Changes to tools section:
- Document omc_run_team_wait enqueue capability
- Update persistent worker workflow
- NO omc_persistent_enqueue references
```

---

## 4. Migration Path

### For Existing Users (ZeroKit-dev style)

1. **Phase 1 (Coexistence)**: Ship persistent mode in OMC. Keep project-local `worker.js` and `push-task.sh` working. No breaking changes.

2. **Phase 2 (Adopt)**: Update `push-task.sh` to call OMC MCP tools instead of `worker.js` directly. The script becomes a thin wrapper.

3. **Phase 3 (Migrate state)**: One-time migration script:
   ```bash
   # Migrate legacy done signals to OMC's single done.json per worker
   mkdir -p ".omc/state/team/persistent-codex/workers/worker-1"
   # OMC expects: workers/<worker>/done.json with {taskId, status, summary}
   # Legacy signals/*.done.json are incompatible — do NOT copy directly
   # Instead, mark all legacy tasks as completed in task files:
   for f in .omc/state/team/persistent-codex/tasks/*.json; do
     jq '.status = "completed" | .summary //= "migrated"' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
   done
   # Legacy done signals can be archived or deleted
   ```

4. **Phase 4 (Deprecate)**: Remove project-local `worker.js`, `push-task.sh`, `start.sh`. All persistent worker management goes through OMC.

### For New Users

- Use `/oh-my-claudecode:persistent-worker` skill or pass `persistent: true` to `omc_run_team_start`.
- No project-local scripts needed.

---

## 5. Risk Assessment

| Risk | Severity | Probability | Mitigation |
|------|----------|-------------|------------|
| Persistent pane stalls silently | High | Medium | Implement heartbeat + watchdog from OMC; stall detection (3min no output) |
| Message injection fails in busy pane | Medium | Low | Use OMC's copy-mode guard + adaptive retry + C-u line clear |
| Context bloat in long-running persistent session | Medium | Medium | Provide `restart` command; periodic context checkpoint/reset |
| Breaking existing one-shot team mode | High | Low | Persistent is opt-in flag; all existing tests must pass unchanged |
| Cross-platform tmux differences | Medium | Low | Reuse OMC's existing tmux abstractions which already handle this |
| Kitty/terminal dependency not portable | Low | High | Make terminal window optional (default: tmux-only, no external window) |
| PR review friction due to scope | Medium | Medium | Split into 2-3 smaller PRs: (1) detached session support, (2) persistent mode, (3) MCP tools + skill |

---

## 6. Testing Strategy

### Unit Tests
- Overlay generation: persistent vs default variant
- Done.json parsing: completed, failed, with summary
- Task status transitions in persistent mode
- State path helpers for persistent worker

### Integration Tests
- Fake worker binary that writes done.json → verify OMC runtime detects it
- Persistent pane reuse across 3+ sequential tasks
- Heartbeat timeout → watchdog detection
- Graceful shutdown flow

### E2E Tests (Manual)
- Start persistent Codex worker
- Send 3 sequential tasks, verify each completes
- Kill Codex pane → verify watchdog detects and reports
- Trust prompt → verify auto-bypass
- Busy pane → verify message queued and delivered
- Stop persistent worker → verify clean shutdown

### Regression Tests
- All existing OMC team tests pass unchanged
- One-shot worker mode unaffected by persistent code paths
- Multi-worker team mode unaffected

### Acceptance Metric Tests (from Decision 14)
- **Persistence**: automated sequence of 10 tasks → worker survives all without restart
- **Context efficiency**: measure delta envelope size per task → assert ≤300 tokens; verify stable context not re-injected after startup
- **Token efficiency**: run 5-task sequence in persistent vs one-shot mode → assert ≥40% token reduction (capture from Codex usage API or proxy)
- **Error handling maturity**: inject simulated stall → assert watchdog detection within 3min; inject task failure → assert failure sidecar written within 5s and retry within 10s
- **Performance**: measure first-task latency (cold start) vs subsequent-task latency → assert handoff ≤2s for tasks 2+
- **Completion reliability**: run 20-task stress sequence → assert ≥95% reach terminal state (completed or failed) without manual intervention
- Benchmark harness script: `test/benchmark-persistent.sh` orchestrates all metric tests and outputs pass/fail summary

---

## 7. PR Strategy

### Option A: Single PR (Not Recommended)
All changes in one PR. High review friction, hard to bisect issues.

### Option B: Staged PRs (Recommended)

**PR 1: Infrastructure** (~200 lines)
- `tmux-session.ts`: Add `createDetachedSession()` and `reusePaneIfAlive()`
- `state-paths.ts`: Add persistent worker path helpers
- `worker-bootstrap.ts`: Add `generatePersistentOverlay()`
- Unit tests for all new functions

**PR 2: Runtime Integration** (~300 lines)
- `runtime.ts`: Add `persistent` flag to TeamConfig, persistent lifecycle
- `runtime-cli.ts`: Add `processControlQueue()` polling (consumes control/*.enqueue.json and stop.json from filesystem — no stdin/IPC actions)
- Integration tests with fake worker

**PR 3: MCP + Skill** (~200 lines)
- `team-server.ts`: Extend `omc_run_team_start` with persistent flag, extend `omc_run_team_wait` with enqueue capability
- `skills/persistent-worker/SKILL.md`
- CLAUDE.md template updates
- E2E test documentation
- NO new MCP tools

---

## 8. Open Questions — RESOLVED

1. **Multi-worker persistence**: v1 = single-worker persistent (direct assignment). v2 roadmap = multi-worker with task-file-ops locking. Multi-agent support (Claude, Codex, Gemini via model-contract.ts) is provider-agnostic but v1 focuses on Claude orchestrator + 1 Codex worker. Multi-worker persistence is NOT in v1 scope.

2. **Naming**: Canonical trigger is `persistent-worker` (shorthand `pw`). Hard routing rules separate native teams, OMC one-shot workers, and persistent workers (see Design Decision 13). Provider-agnostic by design.

3. **Max timeout**: Use the maximum from OMC or codex-skills (whichever is larger). OMC watchdog uses heartbeat-based stall detection; codex-skills uses 3min no-output stall. Use configurable timeout, default to OMC's `taskTimeoutMs` (600000ms = 10min).

4. **Kitty/terminal**: Optional, project-local customization. Not part of PR. Configurable via env var for personal use.

5. **Context strategy**: Stable context (CONVENTIONS.md, learnings.md) loaded once at worker startup via persistent overlay, referenced by path thereafter. Per-task delta envelope ≤300 tokens (subject + description + acceptanceCriteria + file paths only). Full re-injection only on worker restart or explicit refresh. See Design Decision 3.

6. **Learnings accumulation**: OMC provides the mechanism; project provides content.

---

## 9. Consensus Points (Claude + Codex)

Both Claude and Codex agree on:
- Persistent mode is a valuable feature that fills a real gap in OMC
- It must be opt-in, not a replacement for one-shot workers
- The implementation needs a TypeScript rewrite using OMC abstractions
- Done signal paths must align with OMC's `state-paths.ts`
- Watchdog, heartbeat, copy-mode protection are required before PR
- Kitty dependency must be optional
- File-based task delivery is superior to OMC's 200-char send-keys limit

### Remaining Disagreements
| Point | Claude | Codex |
|-------|--------|-------|
| New module vs flag | Flag on `runtime.ts` | New `persistent-runtime.ts` |
| MCP tool strategy | Extend existing tools | 4 new dedicated tools |
| CONVENTIONS injection | Keep, optimize shorter | Reference file instead |

Claude's position prevails on all three (simpler, less API surface, pragmatic).

---

*Generated via codex-think-about peer debate. Claude Opus 4.6 + Codex CLI. 276s analysis time.*

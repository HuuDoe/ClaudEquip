---
date: 2026-02-27
author: Codex
agent_used: Codex
skills_used: []
tags:
  - persistent-codex
  - omc-alignment
  - architecture
  - refactor-plan
  - agent-workflow
  - performance
status: draft-plan
---
# Refactor Persistent Codex Worker Toward OMC-First Architecture

## Goal
Align the persistent Codex worker with oh‑my‑claudecode (OMC) primitives and infrastructure while preserving the **persistent Codex coworker** concept. The outcome should:
- Use OMC building blocks wherever possible.
- Keep Codex as a continuous coworker (persistent context).
- Use Claude Opus **only** as a lightweight planner/dispatcher to reduce token usage.
- Improve reliability with OMC’s watchdog/heartbeat/task‑locking patterns.

---

## Current State Review (Persistent Codex Worker)
Key traits of the current implementation:
- Dedicated tmux session `codex-worker` with a persistent Codex TUI pane.
- File‑based task delivery: writes `.task.md` and sends pointer via `tmux send-keys`.
- Simple poll for `.done.json` (10‑minute timeout).
- No watchdog, heartbeat, copy‑mode protection, or task retry sidecars.
- Task injection: `push-task.sh` pre‑pends `CONVENTIONS.md` and `learnings.md`.

Observed alignment gaps vs OMC:
- Missing OMC’s send‑keys resiliency, copy‑mode checks, adaptive retry.
- Missing OMC task locking, retry sidecars, heartbeat, watchdog.
- No audit log of task lifecycle events.
- Conventions/overlay are custom; OMC uses structured worker overlay + mailbox + heartbeat.

---

## Directional Assessment
**The persistent worker is correct directionally** for Codex CLI, but it is too far from OMC’s core patterns. This makes it less reliable, harder to reason about, and less interoperable with existing OMC tooling. The next step should be **OMC‑first architecture** with a **persistent Codex pane as a mode**, not a separate parallel system.

---

## Target Architecture (OMC‑First + Persistent Codex Mode)

### Core Principles
1. **Reuse OMC building blocks**: runtime/worker/task‑file‑ops/overlay/heartbeat/watchdog.
2. **Persistent Codex is a “worker mode”**, not a new workflow.
3. **Claude Opus = planner only**, minimal token use.
4. **Codex = coworker** with persistent context + skill rules.

### Roles
- **Claude Opus (Leader/Planner)**
  - Writes tasks, manages dependencies, decides when to hand off to Codex.
  - No deep implementation, no redundant context injection.

- **Codex (Worker)**
  - Persistent TUI context across tasks.
  - Reads OMC overlay + project conventions.
  - Executes, verifies, and signals done via OMC protocol.

---

## Step‑by‑Step Refactor Plan

### Step 1: Treat OMC runtime as the primary execution path
- **Goal**: Move to OMC’s `runtime-cli.cjs`/`tmux-session` as the baseline.
- **Action**:
  - Locate OMC runtime entry points and understand expected worker lifecycle.
  - Replace custom `worker.js` logic with OMC runtime calls.
  - Keep the *persistent* behavior as a configuration/flag.

Expected outcome:
- A single OMC‑compatible runtime that can run in **persistent Codex mode**.

---

### Step 2: Implement “Persistent Worker Mode” on top of OMC tmux session
- **Goal**: Use OMC tmux helpers, but avoid killing the pane between tasks.
- **Action**:
  - Add a `--persistent` (or `PERSISTENT=1`) mode that:
    - Creates a dedicated session if missing.
    - Reuses the pane if alive.
    - Skips “kill on task completion”.
  - Use OMC’s `paneLooksReady`, `paneHasTrustPrompt`, `paneInCopyMode`.

Expected outcome:
- Codex stays alive between tasks without diverging from OMC’s tmux API.

---

### Step 3: Replace custom task delivery with OMC worker overlay + mailbox
- **Goal**: Use OMC’s overlay spec (inbox path, heartbeat path, done signal path).
- **Action**:
  - Generate OMC‑style overlay that tells Codex:
    - Where to read tasks (`inbox`/mailbox).
    - Where to write `done.json`.
    - When to heartbeat.
  - Keep **file-based task payloads** but place them into the OMC mailbox.

Expected outcome:
- Task IO becomes OMC‑compatible with minimal change in worker behavior.

---

### Step 4: Adopt OMC task file ops, retries, and audit log
- **Goal**: Use OMC’s task lifecycle infra rather than bespoke files.
- **Action**:
  - Use OMC `task-file-ops` for:
    - Task creation/claiming with locking.
    - Failure sidecars and retry exhaustion.
    - Audit logging.
  - Only minimal wrappers to enqueue tasks for Codex.

Expected outcome:
- Reliability and observability on par with OMC.

---

### Step 5: Wire OMC heartbeat + watchdog to persistent pane
- **Goal**: Detect dead or stuck Codex quickly.
- **Action**:
  - Implement heartbeat writes from worker or orchestrator loop.
  - Use OMC watchdog to mark unresponsive worker.
  - Integrate stall detection (no output for N minutes).

Expected outcome:
- Clear failure modes and automatic detection without manual intervention.

---

### Step 6: Optimize Claude Opus usage (reduce tokens)
- **Goal**: Keep Claude’s role narrow (planning and dispatch only).
- **Action**:
  - Use concise task payloads (link to files rather than re‑inject everything).
  - Avoid re‑posting full conventions every task; reference a stable file.
  - Use short “task envelope” template with links to persistent context files.

Expected outcome:
- Less token consumption, faster orchestration.

---

### Step 7: Preserve Codex coworker autonomy
- **Goal**: Maintain a persistent, opinionated Codex coworker (not stateless tool).
- **Action**:
  - Keep persistent TUI context.
  - Keep learnings accumulation and skill adherence.
  - Encourage Codex to propose improvements before execution.

Expected outcome:
- Codex retains initiative and continuity without Claude micro‑managing.

---

## Performance/Overhead Considerations
- **Lower token usage** by not re‑embedding conventions into each task.
- **Faster completion** with a persistent pane and OMC’s send‑keys resiliency.
- **Lower orchestration overhead** by reusing OMC primitives instead of parallel logic.

---

## Risks and Mitigations
- **Risk**: OMC runtime expects one‑shot workers.
  - *Mitigation*: Add persistent mode as a guarded option that skips teardown.
- **Risk**: Mixing mailbox formats.
  - *Mitigation*: Keep OMC overlay spec and mailbox layout; only payload format differs.
- **Risk**: Claude confusion (“use team”).
  - *Mitigation*: Rename workflow to “Codex Worker” and avoid “team” keyword.

---

## Expected Deliverables (Next Phase)
1. A refactored runtime entry point using OMC helpers.
2. Persistent mode flag for tmux worker lifecycle.
3. OMC‑style overlay + mailbox compatibility.
4. Watchdog + heartbeat + retry sidecars wired up.
5. Reduced Claude token footprint (short task envelopes).

---

## Decision Checkpoint
Before implementation, confirm:
- Preferred name for the workflow (to avoid “team” collisions).
- Whether persistent mode should be default or opt‑in.
- Whether to keep the kitty window behavior or make it optional.


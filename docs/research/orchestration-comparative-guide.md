---
date: 2026-03-02
author: Codex
agent_used: Codex
skills_used: []
content_tags: [agent-orchestration, multi-agent, external-agents, token-optimization, performance, error-handling, omc, omo, myclaude, codex-skill, persistent-codex]
status: analysis
---
# Orchestration Foundations and External-Agent Handling Comparative Guide

## Scope
This document analyzes five implementations to extract reusable orchestration fundamentals and external-agent handling patterns:

1. `myclaude` (`stellarlinkco/myclaude`)
2. `oh-my-claudecode` (OMC, `Yeachan-Heo/oh-my-claudecode`, v4.5.1)
3. `oh-my-opencode` (OMO, `code-yeongyu/oh-my-opencode`, dev)
4. `codex_skill` (`lploc94/codex_skill`)
5. Custom persistent Codex worker in this repo (`.omc/persistent-codex/worker.js`)

Primary objective:
- Build a **technology-first map** for designing your own orchestration kit with compatibility and quality parity to mature projects.
- Compare how each system handles **external agents** (Codex/Gemini/Claude/etc.) with focus on context usage, token efficiency, performance, and failure handling.

---

## Part 1: Fundamental Base of Agent Orchestration Kits (HOW + WHY)

## 1) The Core Problem an Orchestrator Solves
Single-agent workflows fail on larger tasks because of:
- Context overload (one model holds planning + implementation + verification state).
- Control drift (task switching without strict lifecycle).
- Weak failure semantics (no robust retry/heartbeat/watchdog).
- Cost inefficiency (expensive model doing low-value work).

A mature orchestration kit separates concerns:
- Planner/orchestrator brain.
- Specialized executors.
- Structured state + signaling.
- Verification and recovery loops.

## 2) Minimal Architecture Pattern (Canonical)
All strong systems converge to this pattern:

1. **Intent Routing Layer**
- Classify request type before action (research, fix, implement, architecture, docs).
- Choose minimal set of agents/tools.

2. **Task Decomposition Layer**
- Convert request into atomic tasks with explicit acceptance criteria.
- Track dependencies (DAG or ordered phases).

3. **Execution Layer**
- Run tasks via selected workers (background or foreground).
- Isolate worker responsibilities.

4. **State and Signaling Layer**
- Persist task state, worker state, and checkpoints.
- Use durable artifacts (`*.json`, `*.jsonl`, heartbeats, done/failure sidecars).

5. **Verification Layer**
- Define completion as evidence, not model confidence.
- Enforce checks (tests, lint, diagnostics, policy constraints).

6. **Recovery Layer**
- Watchdog/stall detection.
- Retry policy + escalation path.
- Cleanup protocol for zombie processes and stale locks.

## 3) Why These Layers Matter
- **Reliability**: deterministic files/locks beat pure conversational state.
- **Observability**: explicit task/heartbeat/outbox artifacts enable debugging.
- **Cost control**: route cheap agents for exploration and expensive ones only when needed.
- **Composability**: new agents can join by obeying protocols, not rewriting runtime.

## 4) Reference-Derived Design Principles

### Principle A: Protocol over Prompt
- OMC and codex-skill are robust because they use explicit runtime contracts (done files, polling, watchdog, retries), not only instructions.

### Principle B: Planner and Worker Must Have Different Optimization Targets
- Planner: decision quality per token.
- Worker: execution throughput and local correctness.
- OMO demonstrates this clearly via multi-layer orchestration.

### Principle C: Context Must Be Layered
- Stable context (project conventions) should be file-referenced.
- Task-specific context should be small and explicit.
- Avoid re-injecting large static blocks every task.

### Principle D: Completion Must Be Machine-Checkable
- “done” must include enough data to verify integrity.
- Sidecars (`failure`, `heartbeat`, `audit`) are essential for production reliability.

### Principle E: One Runtime, Multiple Modes
- Persistent workers should be a runtime mode, not an independent stack.
- Diverging from core runtime increases maintenance and confusion.

---

## 5) Practical Blueprint for Your Custom Version
Target architecture (adapted to your goal: Claude Opus lead + Codex coworker):

1. **Lead role (Claude Opus)**
- Intent routing.
- Task authoring and sequencing.
- Lightweight synthesis only.

2. **Coworker role (Codex persistent worker)**
- Long-lived execution context.
- Implements and self-verifies.
- Writes structured completion/failure signals.

3. **Runtime substrate (OMC-first)**
- Reuse OMC team state paths, locks, inbox/outbox, heartbeat/watchdog, and bridge lifecycle.
- Add persistent worker as mode flag.

4. **Token economy strategy**
- Stop embedding full conventions per task.
- Reference stable files by path.
- Send short task envelopes with only delta context.

5. **Control semantics**
- Single canonical trigger phrase to avoid “team” collisions.
- Separate commands for native teams vs custom Codex worker mode.

---

## Part 2: How Each System Handles External Agents

## A) myclaude

### Mechanism
- Uses `codeagent-wrapper` as unified execution abstraction over `codex`, `claude`, `gemini`, `opencode`.
- Supports single-task and `--parallel` DAG execution via topological sort and concurrent layers.
- Agent presets (`~/.codeagent/models.json`) map logical agent names to backend/model.
- Supports `resume <session_id>` across supported backends.

### Context model
- Context packed into prompt envelopes by orchestrator skills (`do`, `omo`).
- Skills may append best-practice content and prompt files.
- Task history tracked in `.claude/do-tasks/*` for workflow state.

### Error handling
- Structured parser for JSON stream events from each backend.
- Timeout handling, stderr filtering, logger isolation per task, cleanup hooks.
- Parallel dependency failures propagate and skip blocked tasks.

### Performance and token profile
- Strong throughput due to backend abstraction + parallel DAG execution.
- Token usage can increase when large context packs are repeatedly forwarded.

### Strengths
- Unified multi-backend adapter with good operational ergonomics.
- Strong parallel execution for independent subtasks.
- Good backend portability and session resume support.

### Weaknesses
- External agents are subprocesses, not persistent coworkers by default.
- Context forwarding can become verbose and repetitive.
- Reliability relies on wrapper + prompts, not team-grade lock/heartbeat protocol by default.

---

## B) OMC (oh-my-claudecode)

### Mechanism
- Team-first orchestration surface.
- Runtime/team bridge uses tmux worker panes and explicit state paths.
- Robust task file operations with locks, path sanitization, retry sidecars.
- Worker communication includes inbox/outbox, heartbeat, shutdown/drain signals.

### Context model
- Worker overlays and inbox messages provide protocol + assignment context.
- Team state persisted under `.omc/state/team/*`.

### Error handling
- Watchdog detects dead/unresponsive workers and can reassign tasks.
- Heartbeat age used for liveness/stall heuristics.
- Failure tracking and retry exhaustion logic present.

### Performance and token profile
- Efficient for reliability-oriented multi-worker orchestration.
- Slightly higher orchestration overhead than minimal custom scripts, but much better fault tolerance.

### Strengths
- Best operational resilience among compared systems.
- Strong safety: locks, path validation, state consistency patterns.
- Mature lifecycle controls and cleanup semantics.

### Weaknesses
- Default CLI workers are typically one-shot lifecycle unless adapted.
- More infrastructure complexity than lightweight wrappers.

---

## C) OMO (oh-my-opencode)

### Mechanism
- Multi-model orchestration with explicit intent gate and category-based delegation.
- Layered agents (planner/reviewer/orchestrator/executor) and category routing.
- Supports background agents and configurable concurrency ceilings.

### Context model
- Uses plan/notepad system (`.sisyphus/notepads/*`) for cumulative learning and continuity.
- Category-specific prompts and model matching reduce mismatch drift.

### Error handling
- Strong process-level orchestration discipline through structured workflows.
- Emphasis on routing correctness and verification loops.

### Performance and token profile
- Can be highly efficient if categories/models are tuned correctly.
- If misconfigured, parallel fan-out can increase cost quickly.

### Strengths
- Best system-level reasoning about model specialization.
- Strong planning/execution separation and intent-aware routing.
- Excellent for large, heterogeneous tasks.

### Weaknesses
- Higher conceptual complexity and configuration surface.
- Requires disciplined model/category tuning.

---

## D) codex_skill

### Mechanism
- Focused review/debate loop using Codex as external reviewer.
- `codex-runner.js` handles `start/poll/stop/_watchdog` around Codex CLI process.
- State dir stores prompt/output/error/review artifacts.

### Context model
- Round-based structured prompts and rebuttals.
- Optional thread resume (`--thread-id`) for multi-round continuity.

### Error handling
- Explicit statuses: completed, failed, timeout, stalled.
- Watchdog subprocess and process identity verification before kill.
- Enforced cleanup step in workflow docs.

### Performance and token profile
- Efficient for scoped review workflows.
- Not a general orchestration platform for full implementation pipelines.

### Strengths
- Very clear operational loop and failure semantics.
- Good safety around process lifecycle and stale PID risk.

### Weaknesses
- Narrow scope (review/debate centric).
- Not designed as a broad multi-agent runtime substrate.

---

## E) Custom Persistent Codex Worker (current)

### Mechanism
- Dedicated persistent tmux session running Codex TUI.
- Sends short task pointers to `.task.md` files.
- Polls for `.done.json` completion signals.

### Context model
- Persistent Codex session preserves conversational continuity.
- Additional context injected via `push-task.sh` (`CONVENTIONS.md` + `learnings.md`).

### Error handling
- Basic liveness checks and timeout polling only.
- No heartbeat, watchdog, failure sidecar, locking, or audit trail.

### Performance and token profile
- Strong latency win from avoiding worker cold starts.
- Can lower Claude token use if Codex carries context across tasks.

### Strengths
- Practical persistent-coworker behavior.
- Simple and effective for small controlled workflows.

### Weaknesses
- Too far from OMC runtime primitives.
- Lower reliability and observability versus OMC-grade infrastructure.
- Terminology collision (“team”) creates routing confusion with native/OMC teams.

---

## Comparative Matrix (External Agent Handling)

| System | External Agent Runtime | Persistence | Context Efficiency | Token Efficiency | Error Handling Maturity | Performance | Best Use Case |
|---|---|---|---|---|---|---|---|
| myclaude | Unified wrapper subprocesses | Session resume by backend; not always process-persistent | Medium | Medium | Medium-High | High on parallelizable tasks | Practical multi-backend execution with simple orchestration |
| OMC | Team bridge + tmux workers + protocol state | Worker lifecycle managed by runtime; typically task-scoped | High | High (if prompts compact) | Very High | High and stable | Production-grade orchestration reliability |
| OMO | Multi-layer orchestrator + category routing | Strong workflow continuity via plans/notepads | High | High when tuned | High | High, potentially costly if over-fanout | Complex, mixed-domain orchestration |
| codex_skill | Codex runner loop | Thread resume within review loop | Medium-High (focused scope) | High (narrow purpose) | High for its domain | Medium | Codex-backed review/debate |
| persistent-codex (current) | Custom tmux + file signals | High (persistent TUI) | Medium (heavy context injection each task) | Potentially high, currently mixed | Low-Medium | High startup efficiency, lower operational resilience | Small-team custom coworker workflow |

---

## What This Means for Your Direction

## Is persistent Codex the right direction?
Yes, **as a mode**, not as a separate orchestration stack.

Your stated target:
- Claude Opus as planning lead.
- Codex as persistent coworker executor.
- Minimal overhead and token spend.

That target is valid and technically sound.

What must change:
- Move from custom standalone worker logic to **OMC-first runtime substrate**.
- Keep persistence as a worker lifecycle mode.
- Reuse OMC reliability primitives instead of reimplementing partial variants.

## Root cause of “use team” confusion
- Command semantics are overloaded across:
  - Native Claude Agent Teams,
  - OMC Team mode,
  - your custom persistent worker “team”.

The fix is architectural naming and explicit routing rules:
- Reserve `team` for native/OMC semantics.
- Use a dedicated trigger for custom mode (`codex-worker`, `persistent-codex`, etc.).
- Encode this in orchestrator instructions and command wrappers.

---

## Recommended Implementation Standard (for your next refactor)

1. **Single orchestration substrate**
- OMC team runtime components are the base.
- No duplicate bridge logic unless strictly necessary.

2. **Persistent mode flag**
- Add persistent behavior as runtime option.
- Keep standard OMC task lifecycle structures.

3. **Protocol completeness**
- Must include heartbeat, watchdog, locking, retries, failure sidecars, and audit.

4. **Thin task envelope**
- Reference `CONVENTIONS.md` and `learnings.md` by path.
- Pass only delta context and acceptance criteria.

5. **Strict naming separation**
- Distinct command namespace for custom persistent Codex mode.
- Avoid the keyword `team` for that path.

6. **Verification gates**
- Done signal must include machine-checked evidence field(s).
- Enforce post-task checks before completion state transition.

---

## References

### Repositories and docs
- myclaude: https://github.com/stellarlinkco/myclaude/tree/master
- oh-my-claudecode v4.5.1: https://github.com/Yeachan-Heo/oh-my-claudecode/tree/v4.5.1
- oh-my-opencode dev: https://github.com/code-yeongyu/oh-my-opencode/tree/dev
- codex_skill: https://github.com/lploc94/codex_skill

### Key source files inspected
- myclaude wrapper and skills:
  - `/tmp/myclaude-src/codeagent-wrapper/internal/app/cli.go`
  - `/tmp/myclaude-src/codeagent-wrapper/internal/executor/executor.go`
  - `/tmp/myclaude-src/codeagent-wrapper/internal/parser/parser.go`
  - `/tmp/myclaude-src/skills/do/SKILL.md`
  - `/tmp/myclaude-src/skills/omo/SKILL.md`
- OMC runtime and team bridge primitives:
  - `/tmp/omc-src/src/team/runtime.ts`
  - `/tmp/omc-src/src/team/tmux-session.ts`
  - `/tmp/omc-src/src/team/task-file-ops.ts`
  - `/tmp/omc-src/src/team/inbox-outbox.ts`
  - `/tmp/omc-src/src/team/worker-bootstrap.ts`
- OMO orchestration docs and agents:
  - `/tmp/omo-src/docs/guide/orchestration.md`
  - `/tmp/omo-src/docs/guide/overview.md`
  - `/tmp/omo-src/docs/reference/features.md`
  - `/tmp/omo-src/src/agents/sisyphus.ts`
  - `/tmp/omo-src/src/agents/atlas/agent.ts`
- codex_skill runtime and workflows:
  - `/tmp/codex-skill-src/skill-packs/codex-review/scripts/codex-runner.js`
  - `/tmp/codex-skill-src/skill-packs/codex-review/skills/codex-impl-review/references/workflow.md`
- Custom persistent worker:
  - `/home/diabel/Desktop/ZeroKit-dev/.omc/persistent-codex/worker.js`
  - `/home/diabel/Desktop/ZeroKit-dev/.omc/persistent-codex/push-task.sh`
  - `/home/diabel/Desktop/ZeroKit-dev/.omc/persistent-codex/CONVENTIONS.md`
  - `/home/diabel/Desktop/myClaude/myclaude-first-look-message.txt`


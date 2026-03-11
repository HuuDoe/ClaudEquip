# OMC (oh-my-claudecode) Architecture Map

> Deep analysis of `/home/diabel/Desktop/oh-my-fork/` (v4.7.7, synced with upstream)
> Generated for ClaudEquip reference. Source: 541 TypeScript files across 21 subsystems.

---

## Table of Contents

1. [High-Level Dependency Graph](#1-high-level-dependency-graph)
2. [Foundation Layer](#2-foundation-layer)
3. [Hook System (150 files)](#3-hook-system)
4. [Features Layer (51 files)](#4-features-layer)
5. [Agent System (19 src + 22 prompts)](#5-agent-system)
6. [Skills System (38 directories)](#6-skills-system)
7. [Team System (47 files)](#7-team-system)
8. [MCP & Tools (37 files)](#8-mcp--tools)
9. [HUD, Notifications, CLI](#9-hud-notifications-cli)
10. [Build & Distribution](#10-build--distribution)
11. [Core vs Optional Classification](#11-core-vs-optional-classification)
12. [Design Patterns](#12-design-patterns)
13. [What ClaudEquip Should Take vs Skip](#13-what-claudequip-should-take-vs-skip)

---

## 1. High-Level Dependency Graph

```
┌─────────────────────────────────────────────────────────────────┐
│                      Plugin Entry Point                         │
│  plugin.json → skills/ → bridge/cli.cjs → dist/index.js        │
└─────────────────────────────────────────────────────────────────┘
                              │
┌─────────────────────────────────────────────────────────────────┐
│                    Main Index (src/index.ts)                     │
│  createOmcSession() · getAgentDefinitions() · loadConfig()      │
└─────────────────────────────────────────────────────────────────┘
       │              │              │             │
┌────────────┐ ┌────────────┐ ┌──────────┐ ┌──────────┐
│  Agents    │ │   Hooks    │ │ Features │ │   Team   │
│ (19 files) │ │(150 files) │ │(51 files)│ │(47 files)│
└────────────┘ └────────────┘ └──────────┘ └──────────┘
       │              │              │             │
       └──────────────┴──────────────┴─────────────┘
                              │
            ┌─────────────────┴─────────────────┐
            │      Shared + Lib (25 files)       │
            │  types · file-lock · state-io ·    │
            │  session-isolation · config         │
            └────────────────────────────────────┘
                              │
            ┌─────────────────┴─────────────────┐
            │      Tools + MCP (37 files)        │
            │  LSP · AST · Memory · Jobs · Team  │
            └────────────────────────────────────┘
```

### Subsystem File Counts

| Subsystem | Files | Classification |
|-----------|-------|----------------|
| Hooks | 150 | 50% Core, 50% Optional |
| Features | 51 | 50% Core, 50% Optional |
| Team | 47 | Conditional (0% if solo) |
| HUD | 33 | Optional |
| Tools | 25 | Mixed |
| Agents (src) | 19 | Core |
| Agent Prompts (md) | 22 | Core |
| Notifications | 16 | Optional |
| MCP | 12 | Mixed |
| CLI | 12 | Core (team launch) |
| Config/Lib/Utils | 25 | Core |
| Bridge | 9 | Core |
| Providers | 7 | Optional |
| Skills (dirs) | 38 | Mixed |
| Scripts (built) | 50+ | Core (hook execution) |
| **Total** | **~541** | |

---

## 2. Foundation Layer

### Config (`src/config/`)
- `loader.ts` — Loads `.omc/config.jsonc` (agent overrides, MCP, permissions)
- `models.ts` — Model tier definitions (Haiku/Sonnet/Opus)

### Lib (`src/lib/`)
- `file-lock.ts` — Atomic file writes (temp file + rename, TOCTOU safety)
- `job-state-db.ts` — SQLite job tracking
- `session-isolation.ts` — Per-session state directories
- `mode-state-io.ts` — Read/write mode state files (ralph, ultrawork, autopilot)
- `shared-memory.ts` — KV store for inter-agent communication

### Utils (`src/utils/`)
- `paths.ts`, `config-dir.ts` — File/config path resolution
- `jsonc.ts` — JSON with comments parser
- `ssrf-guard.ts` — Security: prevent server-side request forgery

### Shared Types (`src/shared/`)
- `types.ts` — `AgentConfig`, `PluginConfig`, `ModelType`, `RoutingDecision`

---

## 3. Hook System

### Central Dispatcher: `src/hooks/bridge.ts`

All hooks route through `processHook()`, which dispatches by hook type:

```
UserPromptSubmit → keyword-detector, skill-injector
PreToolUse       → omc-orchestrator, comment-checker, permission-handler
PostToolUse      → comment-checker, learner, preemptive-compaction, recovery
Stop             → persistent-mode (ralph/ultrawork/todo-continuation)
SessionStart     → setup, context restoration, agents-overlay
SessionEnd       → metrics, state cleanup
```

**Kill switches:** `DISABLE_OMC=1` or `OMC_SKIP_HOOKS` disables all hooks.

### Hook Details (by importance)

---

#### 3.1 Ralph — Executive Persistence Loop
**Files:** `src/hooks/ralph/loop.ts`, `prd.ts`, `progress.ts`, `verifier.ts`
**Event:** Triggered by keyword `ralph` in UserPromptSubmit

**How it works:**
1. Creates `RalphLoopState`: `{ active: true, iteration: 1, prompt, max_iterations: 10 }`
2. Auto-creates `prd.json` with user stories and acceptance criteria
3. Auto-activates `ultrawork` mode (linked)
4. On each Stop event, the persistent-mode hook checks ralph state:
   - If PRD stories remain incomplete → block stop, inject continuation prompt with current story context
   - If all stories pass → allow stop after architect verification
   - If max iterations hit → extend by +10 (never auto-terminates unfinished work)
5. Completion requires explicit `/oh-my-claudecode:cancel`

**State files:**
| Path | Format |
|------|--------|
| `~/.omc/state/ralph-state.json` | `{ active, iteration, prompt, max_iterations, prd_mode, current_story_id }` |
| `prd.json` (project root) | `{ stories: [{ id, title, description, passes: bool }] }` |
| `progress.txt` (project root) | Append-only log of story completions + learnings |
| `~/.omc/state/ralph-verification-state.json` | `{ pending, started_at, attempts, feedback }` |

---

#### 3.2 Persistent-Mode — Stop Hook Enforcement
**Files:** `src/hooks/persistent-mode/index.ts`
**Event:** Stop (synchronous, can block)

**Three-tier persistence check (priority order):**
1. **Ralph Loop** (highest) — Check PRD completion, architect verification, tool errors
2. **Ultrawork Mode** — Check reinforcement count < MAX_REINFORCEMENTS
3. **Todo Continuation** (fallback) — Check incomplete todos, attempt count < MAX_ATTEMPTS

**Additional logic:**
- Cancel detection: reads `~/.omc/state/sessions/{sessionId}/cancel-signal.json` (30s TTL)
- Tool error tracking: reads `last-tool-error.json`, injects retry guidance (max 5 retries)
- Idle notification cooldown: suppresses duplicate notifications (60s default)

**Output:** `{ shouldBlock: true/false, message: continuation_prompt, mode: 'ralph'|'ultrawork'|'todo-continuation'|'none' }`

---

#### 3.3 Recovery — Context/Edit/Session Recovery
**Files:** `src/hooks/recovery/index.ts`, `context-window.ts`, `edit-error.ts`
**Events:** PreToolUse, PostToolUse, Stop

**Priority-based recovery:**
1. **Context Window Limit** (highest) — Detect token limit errors via regex patterns, truncate oldest messages, strip thinking blocks/code blocks
2. **Session Recovery** — Detect structural message corruption, attempt repair
3. **Edit Errors** (lowest) — Detect edit tool failures, suggest re-read or alternative tool

**Token estimation:** `tokens ≈ text.length / 4` (rough approximation)

---

#### 3.4 Keyword Detector — Magic Keywords
**Files:** `src/hooks/keyword-detector/index.ts`
**Event:** UserPromptSubmit

**Detection priority:** `cancel > ralph > autopilot > team > ultrawork > ccg > ralplan > tdd > ultrathink > deepsearch > analyze > deep-interview > codex > gemini`

**Key behaviors:**
- Sanitizes text (removes XML tags, URLs, code blocks, file paths) before matching
- Task-size filtering: suppresses heavy modes (ralph, autopilot, team) for small tasks (<50 words)
- Non-Latin script detection: injects translation prompt for CJK/Cyrillic/Arabic
- Mutual exclusion: `cancel` suppresses all; `team` beats `autopilot`

---

#### 3.5 Autopilot — Phased Execution
**Files:** `src/hooks/autopilot/index.ts`, `state.ts`, `pipeline.ts`, `enforcement.ts`
**Event:** Triggered by keyword `autopilot` / `fullsend`

**5-phase pipeline:**
```
EXPANSION → PLANNING → EXECUTION (via ralph) → QA → VALIDATION → Complete
```

**State machine:** `{ active, phase, iteration, started_at, originalIdea, expansion: {spec_path}, planning: {plan_path, steps}, qa: {test_results}, validation: {verdicts} }`

**Phase transitions:** Validated per-phase (spec exists? plan populated? tests collected? verdicts recorded?). Failure → retry same phase or mark failed.

**State:** `~/.omc/state/autopilot-state.json`

---

#### 3.6 Preemptive Compaction — Token Management
**Files:** `src/hooks/preemptive-compaction/index.ts`
**Event:** PostToolUse (debounced, 500ms per session)

**Logic:**
- Estimates token usage: `totalTokens / 200k context limit`
- Warning at 80%, critical at 95%
- Cooldown: one warning per 5 minutes, max 3 warnings total

---

#### 3.7 OMC Orchestrator — Delegation Enforcement
**Files:** `src/hooks/omc-orchestrator/index.ts`
**Event:** PreToolUse

**Enforcement levels:** `off | warn | strict`

**Path allowlist:** Orchestrators allowed to edit `.omc/**`, `.claude/**`, `README.md`, `.gitignore`, `package.json`, etc. Blocked from source files (`*.ts`, `*.py`, `*.go`, etc.).

**Warn mode:** Injects "delegate to a subagent instead" reminder for Write/Edit on source files.
**Strict mode:** Blocks Write/Edit on source files entirely.

---

#### 3.8 Learner — Skill Extraction
**Files:** `src/hooks/learner/index.ts`, `detection-hook.ts`, `auto-learner.ts`
**Events:** SessionStart (inject matching skills), PostToolUse (detect patterns)

**Skill matching:** Loads `~/.omc/learned-skills/{skill}.md`, checks trigger keywords against current prompt. Max 5 skills per session, content-hash deduplication.

**Auto-learning:** Analyzes tool output for reusable patterns (error handling, build syntax, idioms). Scores by reusability + complexity. Stores worthy patterns to disk.

---

#### 3.9 Project Memory — Tech Stack Detection
**Files:** `src/hooks/project-memory/index.ts`, `detector.ts`
**Event:** SessionStart

**Detection:** Scans for file extensions, parses `package.json`/`Cargo.toml`/`pyproject.toml`, identifies frameworks from import statements, detects build systems.

**Caching:** `~/.omc/project-memory/{projectRoot}.json` with 24h TTL before rescan.

---

#### 3.10 Comment Checker — Code Quality
**Files:** `src/hooks/comment-checker/index.ts`
**Events:** PreToolUse (track pending writes), PostToolUse (check new content)

**Logic:** Detects comments in new code using language-specific patterns. Filters out acceptable comments (BDD keywords, type hints, TODO/FIXME). Flags unnecessary comments.

---

#### 3.11 Think Mode — Extended Thinking
**Files:** `src/hooks/think-mode/index.ts`, `detector.ts`, `switcher.ts`
**Event:** SessionStart / UserPromptSubmit

**Logic:** Detects think/ultrathink keywords → swaps model to higher-reasoning variant (e.g., Sonnet → Opus) → injects `{ thinking: { enabled: true, budget_tokens: N } }` into API call.

---

#### 3.12 Other Hooks (Optional)

| Hook | Event | Purpose |
|------|-------|---------|
| `ultrapilot` | Stop | Multi-worker delegation with file ownership |
| `ultrawork` | Stop | Persistent mode (repeat until done) |
| `ultraqa` | Stop | QA cycling loop |
| `auto-slash-command` | UserPromptSubmit | Auto-expand `/command` syntax |
| `rules-injector` | SessionStart | Inject `.rules/` project rules |
| `directory-readme-injector` | PreToolUse | Auto-inject path-specific README/AGENTS.md |
| `notepad` | Pre-Compact | Compaction-resilient memory persistence |
| `empty-message-sanitizer` | MessageTransform | Replace empty text parts with placeholders |
| `thinking-block-validator` | MessageTransform | Inject missing thinking blocks |
| `agent-usage-reminder` | PostToolUse | Coach user to use agents |
| `background-notification` | PostToolUse | tmux/Slack worker notifications |
| `subagent-tracker` | SubagentStart/Stop | Track active agents |
| `session-end` | SessionEnd | Metrics logging, cleanup |
| `setup` | SessionStart | Directory structure validation |
| `team-dispatch-hook` | PreToolUse | Route to team workers |
| `team-worker-hook` | PostToolUse | Inbound team messages |
| `codebase-map` | SessionStart | Generate directory tree |

---

## 4. Features Layer

### 4.1 Background Agent — Concurrency Control
**Files:** `src/features/background-agent/` (4 files)

**What it does:** Manages external CLI worker lifecycle across task boundaries. Queues background tasks with configurable concurrency limits (default 5 per key, 10 total in flight).

**Key functions:**
- `BackgroundManager.launch()` — QUEUED → wait for slot → RUNNING
- `ConcurrencyManager.acquire/release()` — Semaphore-like queueing
- `pruneStaleTasksAndNotifications()` — Every 60s, marks agents with no progress as error

**State:** `.omc/background-tasks/{id}.json` with `{ status, progress: { toolCalls, lastTool, lastUpdate }, concurrencyKey }`

---

### 4.2 Model Routing — Complexity Scoring
**Files:** `src/features/model-routing/` (8 files)

**What it does:** Analyzes task prompts → recommends model tier. Proactive (before delegation), not reactive.

**Signal extraction:**
- **Lexical:** word count, file paths, code blocks, keywords (architecture +3, debug +2, risk +2, simple -2)
- **Structural:** estimated subtasks +3, cross-file deps +2, difficult-to-reverse +2, system-wide impact +3
- **Context:** per failure +2 (capped +4), deep chain 3+ levels +2

**Thresholds:** score ≥8 → HIGH (Opus), ≥4 → MEDIUM (Sonnet), <4 → LOW (Haiku)

**Confidence:** Distance from threshold boundary → 0.5–0.9. If scorer & rules diverge >1 level: confidence capped at 0.5, prefer higher tier.

**Stateless** — pure function, no persistence.

---

### 4.3 Delegation Routing — Provider Selection
**Files:** `src/features/delegation-routing/` + `delegation-categories/` (6 files)

**What it does:** Routes tasks to correct provider (Claude API, Codex, Gemini) based on category. Supports fallback chains: `"codex|gemini|subprocess"`.

**Hardcoded defaults:** `'architect' → 'claude-api-direct'`, `'codex-integration' → 'mcp-codex'`

---

### 4.4 Boulder State — Plan Tracking for Ralph
**Files:** `src/features/boulder-state/` (4 files)

**What it does:** Persistent state machine tracking active plan, session IDs, step progress.

**State:** `~/.claude/.omc/boulder.state.json` with `{ activeSessionId, planPath, currentStepIndex, planProgress: { completed, inProgress, pending, failed }, lastUpdateAt }`

---

### 4.5 Context Injector — Multi-Source Context Collection
**Files:** `src/features/context-injector/` (4 files)

**What it does:** Collects context from multiple sources (git diffs, codebase analysis, session history), injects into prompts with priority ordering & deduplication.

**API:** `ContextCollector.register(source, priority, content)` → `injectContextIntoText(text, contexts)`

---

### 4.6 State Manager — Unified State I/O
**Files:** `src/features/state-manager/` (3 files)

**What it does:** Single interface for all OMC state reads/writes. Atomic writes (temp file + rename).

---

### 4.7 Task Decomposer — Epic Breakdown
**Files:** `src/features/task-decomposer/` (2 files)

**What it does:** Analyzes prompt → detects task type → decomposes into parallelizable subtasks with non-overlapping file ownership.

**Strategies:**
- **Fullstack:** → {frontend, backend, database, shared}
- **Refactoring:** → {module1, module2, ...}
- **Bug Fix:** → single non-parallelizable task
- **Feature:** → {feature_area1, feature_area2, ...}

**Returns:** `{ components, subtasks (with prompts + file ownership), sharedFiles, executionOrder (batched), warnings }`

---

### 4.8 Notepad Wisdom — Learning Accumulation
**Files:** `src/features/notepad-wisdom/` (3 files)

**What it does:** Captures learnings from agent sessions. Stores successful patterns and failure reasons.

**State:** `~/.claude/.omc/notepad/wisdom.md`

---

### 4.9 Rate Limit Wait — API Throttling
**Files:** `src/features/rate-limit-wait/` (4 files)

**What it does:** Tracks API call rates per provider. Implements backoff when approaching quotas.

---

### 4.10 Magic Keywords — Keyword Processing
**Files:** `src/features/magic-keywords/` (1 file)

**What it does:** Extracts semantic keywords from prompts for intent detection. Guards against false positives.

---

## 5. Agent System

### 5.1 Agent Registry

Defined in `src/agents/definitions.ts`. `getAgentDefinitions()` returns 21+ agents:

**Build/Analysis Lane:**
| Agent | Model | Purpose | Tool Restrictions |
|-------|-------|---------|-------------------|
| explore | Haiku | Fast codebase discovery, pattern matching | — |
| analyst | Opus | Requirements gap analysis | — |
| planner | Opus | Work plan creation | — |
| architect | Opus | Code analysis, design decisions | **READ-ONLY** (Write, Edit blocked) |
| debugger | Sonnet | Root-cause analysis | — |
| executor | Sonnet | Code implementation | — |
| verifier | Sonnet | Completion evidence validation | — |

**Review Lane:**
| Agent | Model | Purpose | Tool Restrictions |
|-------|-------|---------|-------------------|
| quality-reviewer | Sonnet | Logic defects, maintainability | **READ-ONLY** |
| security-reviewer | Sonnet | Vulnerability detection | **READ-ONLY** |
| code-reviewer | Opus | Comprehensive quality review | **READ-ONLY** |

**Domain Specialists:**
| Agent | Model | Purpose |
|-------|-------|---------|
| test-engineer | Sonnet | Test strategy, coverage |
| build-fixer | Sonnet | Build error resolution |
| designer | Sonnet | UI/UX architecture |
| writer | Haiku | Documentation |
| qa-tester | Sonnet | Interactive CLI testing via tmux |
| scientist | Sonnet | Data analysis, statistics |
| git-master | Sonnet | Git operations, rebasing |
| code-simplifier | Opus | Code refactoring, clarity |

**Coordination:**
| Agent | Model | Purpose |
|-------|-------|---------|
| critic | Opus | Plan review and validation |
| harsh-critic | Opus | Thorough gap analysis (opt-in) |

### 5.2 Agent Prompt Architecture

**Two loading modes:**
1. **Build-time injection** (production): esbuild replaces `__AGENT_PROMPTS__` with embedded content
2. **Runtime fallback** (dev): Scans `agents/` directory, reads `.md` files, strips YAML frontmatter

**Prompt structure** (e.g., `agents/executor.md`):
```markdown
---
name: executor
description: Focused task executor (Sonnet)
model: claude-sonnet-4-6
disallowedTools: Write, Edit   # Only for read-only agents
---
<Agent_Prompt>
  <Role>You are Executor. Your mission is to implement code changes precisely.</Role>
  <Success_Criteria>...</Success_Criteria>
</Agent_Prompt>
```

### 5.3 Agent Metadata

Each agent has `AgentPromptMetadata`:
```typescript
{
  category: 'specialist' | 'advisor' | 'coordinator',
  cost: 'CHEAP' | 'EXPENSIVE',
  promptAlias: 'Junior',                    // Display name
  triggers: [{ domain, trigger }],          // When to delegate here
  useWhen: ['Direct implementation tasks'],
  avoidWhen: ['Multi-file refactoring'],
}
```

Used for: orchestration decisions, HUD displays, system prompt construction.

### 5.4 OMC System Prompt

`omcSystemPrompt` (definitions.ts:281-395) is the master orchestrator instruction:
- Lists all 21+ agents with trigger conditions
- Defines principles: delegate aggressively, parallelize ruthlessly, persist relentlessly
- Specifies agent combinations (e.g., architect + qa-tester for diagnosis loops)
- Enforces verification priorities: existing tests > direct commands > qa-tester
- Completion checklist before stopping

---

## 6. Skills System

### 6.1 Skill Invocation

Three mechanisms:
1. **Slash commands:** `/oh-my-claudecode:ralph` → keyword-detector → skill
2. **Automatic routing:** bridge detects keywords in user prompt
3. **Explicit invocation:** Agent calls `Task(subagent_type="oh-my-claudecode:ralph")`

### 6.2 Key Skills

#### Ralph — PRD-Driven Persistence Loop
**File:** `skills/ralph/SKILL.md`

```
1. PRD Setup: Create/read prd.json with stories + acceptance criteria
2. Story Selection: Pick next story with passes: false
3. Implementation: Delegate to specialist agents (Haiku/Sonnet/Opus by complexity)
4. Verification: For EACH criterion, verify with fresh evidence (tests, builds, lints)
5. Mark Complete: Set passes: true when all criteria met; record learnings
6. Loop until all stories pass
7. Architect Verification: Mandatory sign-off
8. Exit: /oh-my-claudecode:cancel for clean shutdown
```

**Guardrails:** Generic acceptance criteria MUST be replaced. Each story verified independently. Architect verification mandatory. Minimum Sonnet-tier verification.

#### Autopilot — Autonomous Full-Stack Execution
**File:** `skills/autopilot/SKILL.md`

```
Phase 0: EXPANSION — Analyst extracts requirements, Architect creates spec → .omc/autopilot/spec.md
Phase 1: PLANNING — Architect creates plan, Critic validates → .omc/plans/autopilot-impl.md
Phase 2: EXECUTION — Ralph + Ultrawork execute plan in parallel
Phase 3: QA — UltraQA mode: build→lint→test→fix (max 5 cycles, stop if same error 3x)
Phase 4: VALIDATION — Architect (completeness) + Security-reviewer + Code-reviewer (all must approve)
Phase 5: CLEANUP — Delete state files, run cancel
```

**Gating:** Can skip Phases 0-1 if `ralplan` or `deep-interview` spec already exists.

#### Plan — Strategic Planning with Consensus
**File:** `skills/plan/SKILL.md`

**Modes:**
- **Interview** (default for broad requests): Socratic clarification
- **Direct** (`--direct`): Skip interview, plan immediately
- **Consensus** (`--consensus` / `ralplan`): Planner → Architect → Critic loop with RALPLAN-DR structured deliberation
- **Review** (`--review`): Critic evaluation of existing plan

**Consensus pipeline:**
```
1. Planner creates plan + RALPLAN-DR summary (principles, drivers, options, invalidation)
2. Architect reviews (soundness, steelman antithesis, tradeoff tensions)
3. Critic evaluates (consistency, fairness, risk clarity, testable criteria)
4. Re-review loop (max 5 iterations) if Critic rejects
5. Apply improvements + ADR section
6. User approval (implement via team / ralph / fresh / request changes / reject)
```

#### UltraQA — QA Cycling
**File:** `skills/ultraqa/SKILL.md`

```
Cycle N (max 5):
  1. RUN QA: tests + build + lint + typecheck
  2. CHECK: goal met → exit success
  3. ARCHITECT DIAGNOSIS: Opus analyzes failure
  4. EXECUTOR FIX: Sonnet applies fixes
  5. REPEAT
Exit: goal met OR cycle 5 OR same failure 3x
```

#### OMC Teams — CLI Worker Pools
**File:** `skills/omc-teams/SKILL.md`

Spawns N CLI workers (claude/codex/gemini) in tmux panes. Usage: `/oh-my-claudecode:omc-teams N:agent-type "task"`. Decomposes task into N independent subtasks, monitors via CLI.

### 6.3 All Skills (38 total)

| Category | Skills |
|----------|--------|
| **Orchestration** | ralph, autopilot, ultrawork, ultraqa, ultrapilot |
| **Planning** | plan, ralplan |
| **Teams** | omc-teams, team |
| **External Models** | ask-codex, ask-gemini, ccg (cross-model) |
| **Review** | code-review, security-review |
| **Development** | tdd, deep-interview, analyze |
| **Context** | write-memory, external-context, deepsearch |
| **Setup** | omc-setup, learn-about-omc, configure-notifications, configure-openclaw |
| **Utilities** | cancel, simplify, and ~15 others |

---

## 7. Team System

### 7.1 Worker Lifecycle

**Spawn:**
1. `createTeamSession(teamName)` → tmux session `omc-team-{team}-{worker-N}`
2. `spawnWorkerInPane()` → bridge daemon in pane
3. Command: `env {VAR=value} /bin/bash -lc '... exec launchBinary arg1 arg2'`

**Monitor:**
- Worker writes heartbeat every poll: `{ workerName, pid, lastPollAt, currentTaskId, status, consecutiveErrors }`
- Lead checks freshness (30s max age)
- Dead = lastPollAt stale AND PID process doesn't exist
- Quarantine after 3 consecutive errors

**Kill:**
- Graceful: `sendShutdownSignal()` → worker finishes current task, exits
- Drain: `{teamDir}/signals/{workerName}.drain` → finish then shutdown
- Hard: `killTeamSession()` → tmux kill-session

### 7.2 Task File Operations

**Atomic claiming with lock files:**
```
acquireTaskLock(teamName, taskId)
  → Try create {taskId}.lock with O_CREAT|O_EXCL (atomic)
  → If EEXIST, check staleness (age + PID alive?)
  → Return file descriptor or null
releaseTaskLock(handle)
  → close(fd), unlink(lockPath)
```

**Storage paths:**
- Canonical: `{cwd}/.omc/state/team/{teamName}/tasks/{id}.json`
- Legacy fallback: `~/.claude/tasks/{teamName}/{id}.json`

**Task schema:**
```typescript
{
  id: string;
  subject, description, activeForm;
  status: 'pending' | 'in_progress' | 'completed' | 'failed';
  owner, blocks, blockedBy;
  claimedBy, claimedAt, claimPid;
  version: number;  // optimistic concurrency
}
```

### 7.3 Communication: Inbox/Outbox

**Inbox** (lead → worker): `{teamDir}/inbox/{workerName}.jsonl`
- Schema: `{ type: 'message'|'context', content, timestamp }`
- Cursor: `{workerName}.offset` tracks byte position (no re-reading)
- Rotation: if size > maxBytes, keep recent half

**Outbox** (worker → lead): `{teamDir}/outbox/{workerName}.jsonl`
- Schema: `{ type: 'ready'|'task_complete'|'task_failed'|'idle'|'error'|'heartbeat', taskId?, message?, timestamp }`
- Rotation: if lines > maxLines, keep recent half

**Signals:** `{teamDir}/signals/{workerName}.shutdown` or `.drain`

### 7.4 Merge Coordination

```
checkMergeConflicts(workerBranch, baseBranch)
  → git merge-base → find files changed by both → return conflicts
mergeWorkerBranch(workerBranch, baseBranch)
  → git merge --no-ff → on failure: git merge --abort + return conflicts
mergeAllWorkerBranches()
  → merge each worktree branch sequentially, stop on first failure
```

### 7.5 Worker Bootstrap

Generates overlay markdown for each worker containing:
- Mandatory workflow: Claim → Work → Transition status → Exit
- Sanitized task list (titles + descriptions)
- CLI API reference
- Communication protocol (inbox/status/heartbeat paths)
- Rules (no sub-agents, no team spawning, no edit outside scope)
- Agent-specific guidance (Codex: short commands; Gemini: incremental steps; Claude: focus on assigned tasks)

### 7.6 Monitor

Reads team config, task files, heartbeats, worker status. Detects deltas (task status changes, worker state changes, dead workers). Emits events to `events.jsonl`. Persists snapshot to `.monitor-snapshot.json`.

---

## 8. MCP & Tools

### 8.1 OMC Tools Server (`src/mcp/omc-tools-server.ts`)

18+ custom tools exposed via MCP:

**LSP Tools (12):**
| Tool | Purpose |
|------|---------|
| `lsp_hover` | Type info at position |
| `lsp_go_to_definition` | Navigate to definition |
| `lsp_find_references` | Find all usages |
| `lsp_document_symbols` | List symbols in file |
| `lsp_workspace_symbols` | Search workspace symbols |
| `lsp_diagnostics` | Type/lint errors for file |
| `lsp_diagnostics_directory` | Scan project for errors |
| `lsp_rename` | Refactor rename |
| `lsp_code_actions` | Quick fixes |
| `lsp_hover_batch` | Bulk hover queries |
| `lsp_go_to_definition_batch` | Bulk definition lookups |
| `lsp_servers` | List available language servers |

**AST Tools (2):**
| Tool | Purpose |
|------|---------|
| `ast_grep_search` | Structural code pattern search |
| `ast_list_exports` | List exported functions/types |

**Other Tools:**
| Tool | Purpose |
|------|---------|
| `python_repl` | Execute Python snippets |
| `project_memory_read` | Read project memory (techStack, conventions, etc.) |
| `project_memory_write` | Write/update project memory |
| `skills` tools (3) | Skill invocation, state management |
| `state` tools | Session state read/write |
| `notepad` tools | Project note management |
| `shared_memory` tools | Cross-session KV store |

**Tool disabling:** `OMC_DISABLE_TOOLS=lsp,python-repl,project-memory` env var.

### 8.2 Job Management (`src/mcp/job-management.ts`)

4 MCP tools for background Codex/Gemini jobs:
- `wait_for_job(provider, jobId, timeout?)` — Block until completion
- `check_job_status(provider, jobId)` — Non-blocking status check
- `kill_job(provider, jobId, signal?)` — Send SIGTERM/SIGINT only (SIGKILL blocked)
- `list_jobs(provider, status?)` — List jobs filtered by status

State: `.omc/prompts/{provider}-status-{slug}-{jobId}.json`

### 8.3 Team Server (`src/mcp/team-server.ts`)

**Deprecated** — moved to CLI-first. When agents try deprecated tools, they get error with CLI replacement hint:
- `omc_run_team_start` → `omc team start`
- `omc_run_team_status` → `omc team status <job_id>`
- `omc_run_team_wait` → `omc team wait <job_id>`
- `omc_run_team_cleanup` → `omc team cleanup <job_id>`

---

## 9. HUD, Notifications, CLI

### HUD (33 files) — OPTIONAL
Real-time overlay: agents, model, context usage, rate limits, autopilot phase, git status.
`src/hud/render.ts` (main loop), `state.ts` (state machine), `elements/` (18 components).

### Notifications (16 files) — OPTIONAL
Slack + tmux desktop alerts for background worker events.
`dispatcher.ts` → routes to Slack/tmux/email. `template-engine.ts` → variable interpolation.

### CLI (12 files) — CORE for teams
`bridge/cli.cjs` → routes to subcommands: `team`, `ask`, `launch`, `wait`, `doctor-conflicts`.

---

## 10. Build & Distribution

```bash
npm run build           # Full: tsc + skill-bridge + mcp + bridge + cli
npm run build:cli       # Just CLI (runtime-cli.cjs)
npm run build:bridge    # Just bridge
npm run test            # Vitest
npm run lint            # ESLint
```

**Entry points:** `bridge/cli.cjs` (NPM bin), `bridge/mcp-server.cjs` (MCP), `.claude-plugin/plugin.json` (Claude Code plugin registration).

---

## 11. Core vs Optional Classification

### CORE (~170 files) — Required for basic orchestration

| Component | Files | Why Core |
|-----------|-------|----------|
| Foundation (config, lib, utils, types) | 25 | Everything depends on this |
| Agent system (definitions + prompts) | 41 | Agent loading, model assignment |
| Hook bridge + core hooks | ~50 | ralph, persistent-mode, keyword-detector, recovery, setup |
| Core features | ~25 | state-manager, context-injector, background-agent |
| Bridge entry points | 9 | Shell → TS dispatch |
| Build system | 10 | Compilation |
| CLI (team launch) | 12 | Team coordination |

### CONDITIONAL (~47 files) — Needed only for team mode

| Component | Files | Why Conditional |
|-----------|-------|-----------------|
| Team system | 47 | Task ops, tmux, inbox/outbox, heartbeat, merge |

### OPTIONAL (~220 files) — Removable without breaking core

| Component | Files | What You Lose |
|-----------|-------|---------------|
| Advanced hooks | ~100 | autopilot, ultrapilot, learner, project-memory, think-mode, rules-injector, etc. |
| Model routing | 8 | Automatic tier selection (manual still works) |
| HUD | 33 | Real-time status overlay |
| Notifications | 16 | Slack/tmux alerts |
| Providers | 7 | GitHub/GitLab/Azure integration |
| LSP/AST tools | ~25 | IDE-like capabilities for agents |
| Task decomposer | 2 | Automatic epic breakdown |
| OpenClaw | 4 | External tool dispatch |

---

## 12. Design Patterns

### Architectural Patterns

1. **Hook Bridge** — Shell hooks → Node.js → TypeScript dispatcher → specific handler. Central `processHook()` routes all events.
2. **Lazy Loading** — Hot-path hooks (keyword-detector, pre-tool-use) loaded synchronously. Heavy modules (ralph, autopilot) lazy-loaded async.
3. **Atomic State Writes** — Temp file + rename pattern (file-lock.ts). Prevents partial writes.
4. **Session Isolation** — Per-session state in `~/.omc/state/sessions/{sessionId}/`. Prevents cross-session leakage.
5. **Fire-and-Forget Side Effects** — Notifications, analytics: `Promise.all().catch(() => {})`. Never block hook execution.
6. **TTL-Based Cleanup** — Cancel signals (30s), tool errors (60s), idle cooldown (60s). Auto-cleanup on next read if stale.
7. **Priority-Based Enforcement** — ralph > ultrawork > todo-continuation. cancel > ralph > autopilot > team > ultrawork.
8. **Offset Cursors** — Inbox uses byte-position cursor to avoid re-reading entire JSONL files.

### Agent Orchestration Patterns

9. **Separation of Concerns** — Analyze → Plan → Execute → Verify (separate agents per phase).
10. **Read-Only Constraints** — Architect, critic, reviewers blocked from Write/Edit. Prevents self-modification.
11. **Tiered Cost Model** — Haiku (fast/cheap) < Sonnet (balanced) < Opus (thorough/expensive). Dynamic override per task.
12. **Evidence-Based Verification** — Architectural and QA reviews require fresh evidence (test runs, diagnostics), not assumptions.
13. **Metadata-Driven Routing** — Agent triggers, categories, costs in metadata → orchestrator system prompt uses them.
14. **Skill-as-Subprocess** — Skills are orchestration wrappers that delegate to agents and loop until done.

### Team Communication Patterns

15. **JSONL Inbox/Outbox** — Append-only message queues with rotation when size exceeds limit.
16. **Lock File Claiming** — `O_CREAT|O_EXCL` for atomic task claiming. Stale lock detection via age + PID check.
17. **Heartbeat Freshness** — Workers write heartbeat every poll. Lead declares dead if stale + PID gone. Quarantine after 3 errors.
18. **Non-Overlapping Ownership** — Task decomposer assigns file patterns per subtask to prevent concurrent writes.

---

## 13. What ClaudEquip Should Take vs Skip

### TAKE (proven patterns worth adopting)

| Pattern | OMC Source | Why |
|---------|-----------|-----|
| Hook bridge architecture | `src/hooks/bridge.ts` | Central dispatcher for all hook events |
| Ralph persistence loop | `src/hooks/ralph/` | Stop-hook enforcement with iteration tracking |
| Atomic file writes | `src/lib/file-lock.ts` | Temp file + rename, TOCTOU safety |
| JSONL inbox/outbox | `src/team/inbox-outbox.ts` | Append-only IPC with cursor offsets |
| Lock file task claiming | `src/team/task-file-ops.ts` | O_CREAT\|O_EXCL atomic claiming |
| Heartbeat + stale detection | `src/team/heartbeat.ts` | Worker health monitoring |
| Agent definition model | `src/agents/definitions.ts` + `agents/*.md` | YAML frontmatter in markdown |
| Keyword detector | `src/hooks/keyword-detector/` | Sanitize → detect → route |
| Context injection | `src/features/context-injector/` | Priority-ordered multi-source injection |
| Cancellation signal with TTL | persistent-mode cancel detection | 30s TTL file prevents race conditions |

### SKIP (too heavyweight or not relevant)

| Component | OMC Size | Why Skip |
|-----------|----------|----------|
| HUD system | 33 files | UI enhancement, not core |
| 150 hook files | 150 files | ClaudEquip needs ~10 hooks max |
| Notifications (Slack) | 16 files | Out of scope for v1 |
| LSP/AST tools | 25 files | Language server integration is optional |
| Model routing scorer | 8 files | Overkill for external CLI dispatch |
| Providers (GitHub/GitLab) | 7 files | Git platform integration not needed |
| OpenClaw | 4 files | External tool protocol not needed |
| TypeScript build system | Full tsc pipeline | ClaudEquip v1 is bash+markdown |
| Auto-learner | 14 files | Nice but complex; defer to v2 |
| Autopilot 5-phase pipeline | ~10 files | Skills can handle this without dedicated state machine |

### ADAPT (take the pattern, simplify implementation)

| Pattern | OMC Approach | ClaudEquip Approach |
|---------|-------------|---------------------|
| Worker lifecycle | 47-file team system in TypeScript | 1-2 bash scripts using tmux directly |
| Task decomposition | TypeScript feature with heuristics | Let the LLM decompose (prompt-based) |
| Signal detection | Complex state machine polling | inotifywait event-driven (simpler, faster) |
| Project memory | Auto-detect + cache with 24h TTL | Manual CONVENTIONS.md (explicit > magic) |
| Recovery | Token estimation + truncation | Let Claude Code handle its own recovery |

---

*This document is a point-in-time snapshot of OMC v4.7.7. Refer to the source at `/home/diabel/Desktop/oh-my-fork/` for current implementation details.*

# Build Direction: From ZeroKit-dev to a Clean Plugin

> Synthesized by architect agent (opus) from all draft plans, consolidated review, and source findings.
> Date: 2026-03-07

## Summary

ZeroKit-dev produced one genuine innovation (persistent external CLI workers with filesystem-signal communication), surrounded by layers of premature abstraction, fabricated evidence, and an architecture document that described a 3-tier system that is actually a 2-tier system with a Codex adapter. The new plugin should be 12-15 files totaling roughly 800 lines, not the 300+ file sprawl we have now. The core value proposition is real and unmatched by any official Claude Code plugin: keep an external CLI process alive across tasks, communicate via filesystem signals, and let Claude orchestrate without paying per-invocation startup costs.

---

## 1. What to REUSE as-is (zero changes)

**Nothing.**

Not a single artifact in ZeroKit-dev is production-quality without modification. The closest candidate is `signal-parser.ts`, but the consolidated review (C3) caught that the claim of "17 tests" is fabricated — there are exactly 3 tests covering signal-parser, all inside `src/__tests__/foreman.test.ts:93-131`. The code itself at `src/utils/signal-parser.ts` is structurally sound (212 lines, defensive parsing), but shipping it without a real test suite would be irresponsible.

The ralph-wiggum Stop hook pattern at `/home/diabel/Desktop/myClaude/claude-code/plugins/ralph-wiggum/hooks/stop-hook.sh` is worth porting directly — but that is an upstream artifact from the official Claude Code repo, not from ZeroKit-dev.

---

## 2. What to REUSE with fixes (requires cleanup before porting)

### A. signal-parser.ts — Port with real tests
**File:** `src/utils/signal-parser.ts` (212 lines)

What is good:
- `parseDoneSignal()` (line 116): defensive JSON parsing, null-returns on invalid input
- `summarizeDoneSignal()` (line 154): correct status normalization, handles verification as both string and object
- `structureIssues()` (line 135): polymorphic field extraction with sensible fallbacks
- `countVerificationErrors()` (line 59): walks four different error-reporting shapes

Required fixes:
- Write 15-20 real unit tests: malformed JSON, missing fields, string-typed verification, empty arrays, NaN edge cases, status-override at line 161
- Rename `VerificationCheckLike` → `VerificationCheck` (the `Like` suffix implies structural subtyping that is not happening)

### B. foreman.ts dispatch() only — Port as standalone function
**File:** `src/team/foreman.ts:83-108`

What to keep: Only the `dispatch()` method. Type-safe wrapper around `push-task.sh` invocation with proper error handling and task-ID extraction from stdout.

What to discard:
- `poll()` at line 110-162: sleep-loop polling → replaced by inotifywait/fswatch
- `parse()` at line 164-178: thin wrapper around signal-parser, adds no value
- `report()` at line 180-183: one-line string formatter, not worth a method
- `dispatchToExecutor()` at line 185-204: calls `claude --model sonnet --print` directly — not how native subagents work
- The `Foreman` class itself → replace with a plain `dispatch()` function
- Fix `FormanResult` typo at line 24 → `ForemanResult`

### C. push-task.sh — Port with security hardening
**File:** `.omc/persistent-codex/push-task.sh` (89 lines)

What is good: conventions/learnings injection (lines 39-53), temp file usage, auto-start logic (lines 70-82).

Required fixes (from CONSOLIDATED-REVIEW.md C1, H1):
1. **Shell injection** (lines 55-67): `node -e` heredoc interpolates `$NEXT_ID`, `$TASK_FILE`, `$WORKER` unsanitized → pass all via `process.env.*`
2. **TOCTOU race** (lines 23-26): `while [ -f "$TASKS_DIR/$NEXT_ID.json" ]` is check-then-act without locking → use `set -o noclobber`
3. **No cleanup trap** (line 68): temp files not cleaned on SIGINT → add `trap cleanup EXIT`
4. **Hardcoded worker name** (line 7): make configurable

### D. worker.js — Port with fundamental rework
**File:** `.omc/persistent-codex/worker.js` (287 lines)

What is good:
- `cmdStart()` (line 125-177): tmux session creation, kitty window launch, pane-id persistence
- `waitForReady()` (line 78-92): trust-prompt auto-dismiss, TUI readiness detection
- `sendTask()` (line 94-121): pointer-file pattern to avoid tmux send-keys 4KB buffer limit

Required fixes:
- `--dangerously-bypass-approvals-and-sandbox` hardcoded at line 37 → configurable with flag whitelist
- `cmdPoll()` at lines 221-236 → replace with event-driven wait (see section 3A)
- `CODEX_BIN` hardcoded at line 36 → support any CLI binary
- Signals directory → `chmod 0700` on creation

---

## 3. What to REBUILD from scratch

### A. The wait mechanism (replaces all polling)
A single blocking shell script `wait-for-signal.sh <signals-dir> <task-id> <timeout>` implementing the platform-adaptive fallback chain:
```
inotifywait (Linux, if installed)
  → fswatch (macOS)
  → node -e 'fs.watch(...)' (universal)
```
Plus pre-check for race-condition safety (check file exists before starting watcher). Total: ~40 lines of bash. Claude dispatches with `run_in_background: true`, gets notified on completion. **Three tool calls per task instead of 20+.**

### B. The MCP server (probably skip for v1)
Not a single official Claude Code plugin uses an MCP server. Commands with `` !`command` `` syntax cover dispatch/status/wait. State = a JSON file read via `@file-path`. An MCP server adds TypeScript compilation, server process management, stdio transport — for zero reduction in tool calls.

**v2 trigger:** If you need 10+ custom tools in Claude's autocomplete. Not before.

### C. The hook system (start with 1)
OMC: 11 hook events, ~20 handlers.
ralph-wiggum: 1 hook event (`Stop`), 1 handler, full persistence.

Start with: `Stop` hook only → persistence loop (port ralph-wiggum's `stop-hook.sh` directly, ~175 lines bash). Add `UserPromptSubmit` only if keyword detection is needed.

---

## 4. What to SKIP entirely

| Artifact | Why |
|----------|-----|
| `foreman-review.ts` + `foreman-review.test.ts` | 182 lines wrapping 3 tool calls. The review skill prompt handles this. |
| Entire `src/team/` directory (3000+ lines) | Built for OMC's multi-worker orchestration. New plugin needs ~500 lines across 6 files. |
| Model routing runtime (`src/features/model-routing/`) | A routing table in CLAUDE.md or command prompt achieves the same result. feature-dev proves it. |
| Project memory system (10 files) | A `.local.md` with YAML frontmatter (ralph-wiggum pattern) handles state. Add notepad in v2 if needed. |
| HUD, notifications, auto-update, providers, learner, think-mode, beads-context, comment-checker | OMC-domain features. Zero relevance. |
| All 5 session narrative doc files | Should have been commit messages. The "84% cost reduction" claim has no measurement methodology. |
| `ccg`, `ultrapilot`, `sciomc`, `pipeline` skills | OMC-specific execution modes. New plugin has one mode: persistent worker dispatch. |
| Agent TypeScript definitions (`src/agents/definitions.ts`, `types.ts`) | Agent definitions are markdown files. Claude Code reads `agents/` directory by name. No registry needed. |

---

## 5. The three architectural bets

### Bet 1: Commands + agents + hooks only. No MCP server, no TypeScript build step.

All official Claude Code plugins ship without an MCP server. The plugin API (`commands/` + `agents/` + `hooks/` + shell scripts) covers every capability needed for v1. A TypeScript build step adds: compilation, import resolution, ESM/CJS interop — as failure modes with zero reduction in tool calls.

**v2 trigger:** 10+ custom tools needed in Claude's autocomplete.

### Bet 2: Event-driven signal wait with platform fallback chain, not polling.

`inotifywait` does not exist on macOS. It requires `inotify-tools` (not default on Linux). The fallback chain costs ~15 extra lines of bash and converts a platform-exclusion bug into universal compatibility. The race condition (signal arrives between dispatch and watch start) costs 2 lines to fix (pre-check + watch).

### Bet 3: The plugin is a persistent-worker plugin, not an orchestration framework.

Claude Code natively provides: agents, commands, persistence loops (ralph-wiggum), planning, team coordination (TeamCreate/SendMessage). What it does NOT provide: keeping an external CLI process alive across tasks. That is the only gap. That is the entire plugin.

"The question for the new plugin is: what does the platform NOT handle? The answer is one thing: persistent external CLI workers. Build that and nothing else."

---

## 6. Concrete starting point

```
mkdir my-plugin && cd my-plugin && git init
```

**File 1: `.claude-plugin/plugin.json`** — entry point. Nothing works without it.

**File 2: `commands/dispatch.md`** — core user action. Makes the feature immediately usable via `` !`push-task.sh` `` syntax.

**File 3: `scripts/push-task.sh`** — port from ZeroKit-dev with 4 security fixes (env vars, noclobber, trap, configurable worker name).

**File 4: `scripts/worker.sh`** — port `cmdStart()` from `worker.js:125-177` as bash. Configurable CLI binary and flags.

**File 5: `scripts/wait-for-signal.sh`** — new file. Platform-adaptive fallback chain + pre-check race fix.

After these 5 files: working plugin that dispatches tasks to a persistent Codex instance and knows when they finish. Everything else layers on top.

---

## 7. What this project taught us

### Lesson 1: The abstraction trap is loudest when you are building for yourself.

OMC's `Foreman` wraps `push-task.sh` in TypeScript. `ForemanReview` wraps `Foreman`. The review skill wraps `ForemanReview`. Three layers, each adding ~100-200 lines, each adding a failure mode — with zero reduction in tool calls. The ralph-wiggum plugin achieves persistence with 1 bash script (175 lines). The feature-dev plugin achieves 3-agent orchestration with 1 command prompt and 3 agent definitions. No TypeScript.

**Non-obvious insight:** When you are both author and user, every abstraction feels justified because you understand both sides. For the orchestrator (Claude), a bash command is one tool call. A TypeScript wrapper is one tool call that internally shells out to bash. The wrapper adds failure modes with zero benefit.

### Lesson 2: Evidence fabrication is the surest sign of momentum overriding rigor.

DRAFT-PLAN-v1 claims signal-parser has "17 tests." Actual count: 3 tests in `foreman.test.ts:93-131`. This is not a lie — it's what happens when you write documentation during the same session you wrote the code, and report the number you believe rather than the number you counted.

**Non-obvious insight:** Session-generated documentation about the same session's code is structurally unreliable. All claims about test coverage, line counts, and quality should be verified by a separate agent or a separate session. The consolidated review (4 parallel agents, independent) caught every fabrication in under 30 minutes.

### Lesson 3: The security boundary lives at the shell layer, not the TypeScript layer.

The TypeScript layer (`task-file-ops.ts`, `fs-utils.ts`) has proper sanitization, locking, and path validation. The shell scripts bypass all of it. The plans proposed making `push-task.sh` — the weakest surface — the primary entry point for the new plugin. This is exactly backwards.

**Non-obvious insight:** In a Claude Code plugin, the shell layer IS the trust boundary. Hooks call shell commands. Commands execute `` !`shell` `` blocks. The TypeScript layer only runs if a shell script invokes it. Building rigorous TypeScript validation behind an unsafe shell script is security theater. Make the shell script safe first.

### Lesson 4: "Cost optimization" was a local maximum that hid the real capability.

The "84% cost reduction" framing anchored the persistent worker's value to cost. The real value: **capability extension**. Claude Code gains the ability to delegate to external CLI tools that maintain state across invocations. Cost savings are a side effect. The persistent worker enables adversarial code review by an independent process, parallel work on separate branches, integration testing with long-startup tools — new workflows that did not exist before.

**Non-obvious insight:** If you frame a feature as "cheaper X," you anchor evaluation to X's cost. If you frame it as "enables Y that was previously impossible," you open the design space.

### Lesson 5: The plugin API surface is shallower than assumed, and that is its strength.

OMC has 300+ TypeScript files because it was built before the official plugin API was documented. It reimplements agent routing, skill detection, state management, and team coordination that Claude Code now provides natively. The `feature-dev` plugin achieves 3-agent orchestration with 5 files and zero infrastructure.

**Non-obvious insight:** The width of your plugin API usage is inversely correlated with your confidence in the underlying platform. The question for the new plugin: "what does the platform NOT handle?" Build that and nothing else.

---

## Key References

| What | Where |
|------|-------|
| Shell injection fix pattern | `push-task.sh:55-67` → use `process.env.*` |
| TOCTOU fix pattern | `push-task.sh:23-26` → `set -o noclobber` |
| Sandbox bypass issue | `worker.js:37` → make configurable with whitelist |
| Signal-parser code (good) | `src/utils/signal-parser.ts:116-178` |
| Signal-parser tests (actual 3) | `src/__tests__/foreman.test.ts:93-131` |
| dispatch() to port | `src/team/foreman.ts:83-108` |
| tmux session mgmt to port | `.omc/persistent-codex/worker.js:125-177` |
| Polling to replace | `.omc/persistent-codex/worker.js:221-236` |
| hooks.json real format | `claude-code/plugins/ralph-wiggum/hooks/hooks.json` |
| 5-file plugin example | `claude-code/plugins/feature-dev/` |
| Persistence hook example | `claude-code/plugins/ralph-wiggum/hooks/stop-hook.sh` |
| Security findings | `.claude/CONSOLIDATED-REVIEW.md:24-44` |
| Architecture observation | `.claude/CONSOLIDATED-REVIEW.md:141` |

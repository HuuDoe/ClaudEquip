# ClaudEquip — Handoff from ZeroKit-dev

> Written: 2026-03-07
> Source project: `/home/diabel/Desktop/ZeroKit-dev` (branch: `feat/persistent-worker`)
> Target project: `/home/diabel/Desktop/ClaudEquip`

---

## 1. What We're Building and Why

**ClaudEquip is a Claude Code plugin that keeps external CLI workers alive across tasks.**

Claude Code can orchestrate native subagents (via `Agent`, `TeamCreate`, `SendMessage`) — but it has no way to keep an *external* CLI process (Codex, Gemini, any binary) alive between tasks. Every invocation pays full startup cost, loses session context, and requires a new process.

ClaudEquip fills that single gap: persistent external CLI workers with filesystem-signal communication. That's the entire plugin. Not an orchestration framework, not a mini-OMC.

**The capability this enables (not a cost optimization):**
- Adversarial code review by an independent process that maintains context
- Parallel work on separate branches via long-lived workers
- Integration testing with tools that have expensive startup (Codex TUI: ~15s cold start)
- Any workflow where an external CLI needs to survive across multiple Claude tasks

---

## 2. What ZeroKit-dev Produced (Research Phase)

ZeroKit-dev was a research/experiment workspace. It produced ~300 files of which exactly 4 artifacts are worth porting — everything else was learning, over-abstraction, or session narrative.

### Git History (read with `git log --oneline` in ZeroKit-dev)

Key commits in chronological order:
```
30226b5 checkpoint: working CLAUDE.md with Claude+Codex dual-AI routing
2bedf58 feat: persistent Codex worker scripts (start/push-task/status)
acf2f8a feat: spawn codex bridge as visible split pane in current tmux session
55a6701 feat: open codex worker in separate kitty window instead of split pane
de5aa21 feat: persistent codex worker with full TUI, send-keys task delivery
c164fd1 fix: write task instruction to file instead of send-keys to bypass 4KB buffer limit
6b05990 feat: add context7 MCP + skills to Codex, update CONVENTIONS.md
35f5f05 feat: orchestrator write-block, wisdom accumulation, persistent worker routing
0362272 fix: use bash -c disown to properly detach kitty window from tmux environment
adc52bb feat: add formal planning gate (Momus loop) and orchestrator principles
f33b539 feat: fix hardcoded CWD, add AGENTS.md, add semantic task routing
b6c9de4 fix: enforce Codex-only implementation, color-code Codex window amber
b8d804a feat: implement 3-tier orchestration architecture for 84% cost reduction
30d4c2c checkpoint: research findings, consolidated review, and migration draft plans
f21bd76 checkpoint: add build direction document for clean plugin from scratch
```

### Planning Documents (in ZeroKit-dev `.claude/`)

| Document | What it contains | Reliability |
|----------|-----------------|-------------|
| `BUILD-DIRECTION.md` | **Canonical direction document.** Reuse/skip/rebuild decisions, 5-file starting point, 5 lessons. Written by architect agent after full review. | HIGH — use this |
| `CONSOLIDATED-REVIEW.md` | 23-issue review (4 critical, 6 high) from 4 parallel agents. Security + quality findings. | HIGH — verified |
| `CLAUDE-CODE-SOURCE-FINDINGS.md` | Reverse-engineered plugin API from official repo. Hook events, command frontmatter, patterns. | MEDIUM — has some format errors (hooks.json wrong, plugin count wrong) |
| `DRAFT-PLAN-v1.md` | Corrections to what we got wrong. Contains fabricated "17 tests" claim at line 111. | LOW — superseded by BUILD-DIRECTION.md |
| `DRAFT-PLAN.md` | Full OMC skeleton map. Unrealistic 4-day timeline. | LOW — superseded |

---

## 3. The Four Artifacts Worth Porting

### A. `push-task.sh` — Core dispatch script (89 lines)

**Location:** `ZeroKit-dev/.omc/persistent-codex/push-task.sh`

**What it does:** Takes a subject + description, injects CONVENTIONS.md + learnings.md context, writes a task JSON file, auto-starts the worker if not running, sends the task via `worker.js send`.

**What's good:** Conventions injection (lines 39-53), temp file pattern for shell escaping (lines 32-37), auto-start logic (lines 70-82).

**4 security fixes required before use:**
1. **Shell injection** (lines 55-67): `node -e` heredoc interpolates `$NEXT_ID`, `$TASK_FILE`, `$WORKER` unsanitized. A crafted worker name or CWD with quotes breaks out of JS string literals. **Fix:** Pass all values via `process.env.*` instead of string interpolation.
2. **TOCTOU race** (lines 23-26): `while [ -f "$TASKS_DIR/$NEXT_ID.json" ]` is check-then-act without locking. Two concurrent calls claim same ID. **Fix:** Use `set -o noclobber` with `>|` redirect for atomic create-or-fail.
3. **No cleanup trap** (line 68): Temp files not cleaned on SIGINT. **Fix:** Add `trap 'rm -f "$SUBJ_TMP" "$DESC_TMP" "$CTX_TMP"' EXIT`.
4. **Hardcoded worker name** (line 7): `WORKER="codex-worker"`. **Fix:** Make configurable via env var or argument.

### B. `worker.js` — Persistent worker manager (287 lines)

**Location:** `ZeroKit-dev/.omc/persistent-codex/worker.js`

**What it does:** Manages a tmux session running an external CLI. Four commands: `start` (create tmux session + kitty window), `send` (deliver task via pointer file), `poll` (sleep-loop wait for done.json), `status` (health check).

**What to keep:**
- `cmdStart()` (lines 125-177): tmux session creation, kitty window launch, pane-id persistence
- `waitForReady()` (lines 78-92): trust-prompt auto-dismiss, TUI readiness detection
- `sendTask()` (lines 94-121): pointer-file pattern to avoid tmux send-keys 4KB buffer limit

**What to replace/fix:**
- `cmdPoll()` (lines 221-236): **Delete entirely.** Replace with event-driven `wait-for-signal.sh` (see section 5).
- `--dangerously-bypass-approvals-and-sandbox` hardcoded at line 37: Make configurable with a flag whitelist, not passthrough.
- `CODEX_BIN` hardcoded at line 36: Support any CLI binary via config.
- Signals directory: Add `chmod 0700` on creation for integrity.

**Recommend rewriting as bash** (`worker.sh`) — the Node.js adds ESM import resolution as a failure mode for what is fundamentally shell scripting (tmux commands + file I/O).

### C. `signal-parser.ts` — Done-signal parser (212 lines)

**Location:** `ZeroKit-dev/src/utils/signal-parser.ts`

**What it does:** Parses `done.json` signal files from workers. Handles malformed JSON, missing fields, polymorphic verification shapes (string, object with checks, object with errorCount, object with errors array), status normalization, issue structuring.

**What's good:** Genuinely defensive — `parseDoneSignal()` returns null on any invalid input. `summarizeDoneSignal()` overrides "pass" to "fail" when errors > 0. `structureIssues()` handles 4 different field naming conventions.

**What needs fixing:**
- Has exactly 3 tests (in `foreman.test.ts:93-131`), NOT the claimed 17. Write 15-20 real tests before trusting it.
- Rename `VerificationCheckLike` → `VerificationCheck` (the `Like` suffix is misleading).

**Decision for v1:** This is the one artifact that *might* justify keeping TypeScript. If you go pure bash+markdown for v1, you can parse done.json with `jq` instead (~10 lines). Port signal-parser.ts to v2 when signal shapes get complex enough to need it.

### D. `foreman.ts` dispatch() only — (25 lines)

**Location:** `ZeroKit-dev/src/team/foreman.ts:83-108`

**What it does:** Type-safe wrapper around `push-task.sh` invocation with error handling and task-ID extraction from stdout.

**What to port:** Only the `dispatch()` method. Everything else (poll, parse, report, the class itself) is deleted.

**Decision for v1:** If going bash-only, this becomes unnecessary — the command prompt calls `push-task.sh` directly via `` !`command` `` syntax.

---

## 4. What NOT to Port (and why)

| Artifact | Lines | Why skip |
|----------|-------|----------|
| `foreman-review.ts` + test | 182 | Wraps 3 tool calls. A skill prompt does the same thing. |
| `src/team/` (entire directory) | 3000+ | OMC multi-worker orchestration infra. ClaudEquip needs ~500 lines across 5-6 files. |
| Model routing runtime | ~400 | A table in CLAUDE.md achieves the same result. `feature-dev` plugin proves it. |
| Project memory system (10 files) | ~800 | A `.local.md` with YAML frontmatter (ralph-wiggum pattern) handles state. |
| HUD, notifications, auto-update, providers, learner, think-mode | ~2000 | OMC-domain features. Zero relevance. |
| Session narrative docs (5 files) | 1400 | Should have been commit messages. "84% cost reduction" claim has no methodology. |
| `ccg`, `ultrapilot`, `sciomc`, `pipeline` skills | ~1500 | OMC-specific execution modes. |
| Agent TypeScript definitions | ~300 | Agent definitions are markdown files. Claude Code reads `agents/` by name. No registry needed. |

---

## 5. Architecture for ClaudEquip v1

### Three Architectural Bets

**Bet 1: Commands + agents + hooks only. No MCP server, no TypeScript build step.**
All official Claude Code plugins ship without an MCP server. The plugin API (`commands/` + `agents/` + `hooks/` + shell scripts) covers every v1 capability. A TypeScript build step adds compilation, import resolution, ESM/CJS interop — as failure modes with zero reduction in tool calls.
*v2 trigger:* 10+ custom tools needed in Claude's autocomplete.

**Bet 2: Event-driven signal wait, not polling.**
Replace the `sleep(3000)` poll loop with a platform-adaptive wait:
```
inotifywait (Linux, if installed) → fswatch (macOS) → node -e 'fs.watch(...)' (universal fallback)
```
Pre-check for race condition: check if done.json exists *before* starting watcher.
Result: 3 tool calls per task (dispatch, background wait, read result) vs 20+ with polling.

**Bet 3: The plugin is a persistent-worker plugin, not an orchestration framework.**
Claude Code natively provides: agents, commands, persistence loops (ralph-wiggum), planning, team coordination. What it does NOT provide: keeping an external CLI process alive across tasks. That is the only gap. That is the entire plugin.

### 5-File Starting Point

```
claudequip/
├── .claude-plugin/
│   └── plugin.json              # Makes it a plugin. Name, version, description.
├── commands/
│   └── dispatch.md              # /dispatch <task> — core user action
├── scripts/
│   ├── push-task.sh             # Dispatch with 4 security fixes
│   ├── worker.sh                # Start/manage persistent worker (any CLI)
│   └── wait-for-signal.sh       # Event-driven completion wait (platform-adaptive)
└── README.md
```

**After these 5 files:** working plugin that dispatches tasks to a persistent CLI instance and knows when they finish. Everything else layers on top.

### Growth Path (add only when needed)

**Phase 2 — Persistence + agents:**
```
├── hooks/
│   ├── hooks.json               # Stop hook only
│   └── stop-hook.sh             # Persistence loop (port ralph-wiggum pattern)
├── agents/
│   ├── explorer.md              # Codebase discovery (haiku)
│   ├── architect.md             # Design decisions (opus)
│   └── reviewer.md              # Code review (sonnet)
```

**Phase 3 — Skills + conventions:**
```
├── skills/
│   └── codex-review.md          # Adversarial review auto-trigger
├── templates/
│   └── CONVENTIONS.md           # Auto-injected worker context
```

**Phase 4 (maybe never) — MCP server:**
Only if 10+ custom tools are needed. Not before.

---

## 6. Key Technical Details

### How the Dispatch Flow Works

```
User says "/dispatch fix the auth bug"
  → Claude reads commands/dispatch.md
  → dispatch.md runs: !`bash ${CLAUDE_PLUGIN_ROOT}/scripts/push-task.sh "fix auth bug" "$ARGUMENTS"`
  → push-task.sh:
      1. Allocates task ID (atomic via noclobber)
      2. Injects CONVENTIONS.md + learnings.md into description
      3. Writes task JSON to tasks/{id}.json
      4. Auto-starts worker if not running (worker.sh start)
      5. Sends pointer file to worker via tmux send-keys
  → Claude runs: !`bash ${CLAUDE_PLUGIN_ROOT}/scripts/wait-for-signal.sh {id}` (background)
  → Worker reads task, executes, writes signals/{id}.done.json
  → wait-for-signal.sh detects done.json, returns content
  → Claude reads result, continues
```

### The Pointer-File Pattern (important — discovered by trial and error)

tmux `send-keys` has a ~4KB buffer limit. Task descriptions with conventions can exceed this.

**Solution:** Write full instruction to `signals/{id}.task.md`, send only a short pointer via send-keys:
```
"Please read and execute the task in /path/to/signals/{id}.task.md"
```

This was commit `c164fd1` — one of the key discoveries.

### Platform-Adaptive Wait (`wait-for-signal.sh`)

This file doesn't exist yet — it needs to be written from scratch.

```bash
#!/usr/bin/env bash
# wait-for-signal.sh <signals-dir> <task-id> [timeout-seconds]
# Blocks until signals/{task-id}.done.json appears.
# Platform fallback: inotifywait → fswatch → node fs.watch

SIGNALS_DIR="$1"
TASK_ID="$2"
TIMEOUT="${3:-600}"
DONE_FILE="$SIGNALS_DIR/$TASK_ID.done.json"

# Race condition fix: check BEFORE watching
if [ -f "$DONE_FILE" ]; then
  cat "$DONE_FILE"
  exit 0
fi

if command -v inotifywait &>/dev/null; then
  inotifywait -q -t "$TIMEOUT" -e create,modify "$SIGNALS_DIR" &>/dev/null
elif command -v fswatch &>/dev/null; then
  timeout "$TIMEOUT" fswatch -1 "$SIGNALS_DIR" &>/dev/null
else
  node -e "
    const fs = require('fs');
    const done = '${DONE_FILE}';
    if (fs.existsSync(done)) { process.exit(0); }
    const w = fs.watch('${SIGNALS_DIR}', (_, f) => {
      if (f === '${TASK_ID}.done.json') { w.close(); process.exit(0); }
    });
    setTimeout(() => { w.close(); process.exit(1); }, ${TIMEOUT}000);
  "
fi

# Read and output
if [ -f "$DONE_FILE" ]; then
  cat "$DONE_FILE"
else
  echo '{"status":"timeout","taskId":"'"$TASK_ID"'"}'
  exit 1
fi
```

~40 lines. Replaces the entire polling infrastructure.

### hooks.json Real Format (we got this wrong initially)

The correct format from official plugins:
```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "bash ${CLAUDE_PLUGIN_ROOT}/hooks/stop-hook.sh",
            "timeout": 10000
          }
        ]
      }
    ]
  }
}
```

NOT the flat array we had in SOURCE-FINDINGS.md. The nesting is: `hooks` → event name → array of hook groups → each group has a `hooks` array of handlers.

---

## 7. Security Findings (Must Address)

From the 4-agent consolidated review (CONSOLIDATED-REVIEW.md):

### Critical
1. **Shell injection in push-task.sh:55-67** — `node -e` heredoc with unsanitized vars
2. **Sandbox bypass hardcoded in worker.js:37** — `--dangerously-bypass-approvals-and-sandbox`
3. **Fabricated test claims** — signal-parser has 3 tests, not 17. Verify all claims independently.
4. **inotifywait not cross-platform** — needs fallback chain (solved by wait-for-signal.sh design above)

### High
5. **TOCTOU race in task ID** — `push-task.sh:23-26`, fix with `set -o noclobber`
6. **Signal forgery** — any local process can write done.json. Fix: `chmod 0700` on signals dir, add nonce
7. **tmux send-keys injection** — task subject embedded unsanitized into instruction file

### Architecture Observation
> "The plans propose making the weakest security surface (push-task.sh) the primary entry point for the new plugin. The highest-impact fix: make the shell script safe first."

The shell layer IS the trust boundary in a Claude Code plugin. Hooks call shell commands. Commands execute `` !`shell` `` blocks. Building rigorous validation behind an unsafe shell script is security theater.

---

## 8. Five Lessons Learned (Hard-Won)

1. **The abstraction trap is loudest when you are building for yourself.** ralph-wiggum does persistence in 175 lines of bash. feature-dev does 3-agent orchestration in 1 command + 3 agent definitions. No TypeScript needed. When you are both author and user, every abstraction feels justified — but for Claude, a bash command is one tool call whether or not it's wrapped in TypeScript.

2. **Evidence fabrication happens when you document during the same session you code.** DRAFT-PLAN-v1 claims "17 tests" — actual count: 3. This isn't lying; it's reporting what you *believe* rather than what you *counted*. All claims about test coverage, line counts, quality must be verified by a separate agent or session.

3. **The security boundary lives at the shell layer, not the TypeScript layer.** The TypeScript code (`task-file-ops.ts`, `fs-utils.ts`) has proper sanitization and locking. The shell scripts bypass all of it. Make the shell script safe first.

4. **Frame as capability extension, not cost optimization.** "84% cost reduction" anchors evaluation to cost. The real value: persistent workers enable workflows that *didn't exist before* — adversarial review, parallel branch work, long-startup tool integration.

5. **Platform API shallowness is a feature.** The `feature-dev` plugin achieves 3-agent orchestration with 5 files and zero infrastructure. Build only what the platform does NOT provide.

---

## 9. Reference Materials

### Official Plugin Examples (cloned)
**Location:** `/home/diabel/Desktop/myClaude/claude-code/plugins/`
- `ralph-wiggum/` — persistence loop in 1 Stop hook + 1 bash script (~175 lines). **Study this first.**
- `feature-dev/` — 3-agent orchestration in 5 files, no infrastructure. **Study this second.**
- `hookify/` — Python rule engine, most sophisticated hook example
- `plugin-dev/` — official plugin development guide with 7 skill prompts. Has the complete command frontmatter reference.

### ZeroKit-dev Source (read-only reference)
**Location:** `/home/diabel/Desktop/ZeroKit-dev/`
- `.omc/persistent-codex/push-task.sh` — dispatch script (port with fixes)
- `.omc/persistent-codex/worker.js` — worker manager (rewrite as bash)
- `src/utils/signal-parser.ts` — done-signal parser (port to v2 or use jq for v1)
- `src/team/foreman.ts:83-108` — dispatch() only (skip if going bash-only)
- `.claude/BUILD-DIRECTION.md` — canonical direction (the best single document)
- `.claude/CONSOLIDATED-REVIEW.md` — security + quality review findings

### The OMC Plugin (installed, running)
ClaudEquip is inspired by oh-my-claudecode but is NOT a fork or rewrite. OMC has 300+ files because it was built before the official plugin API was documented. It reimplements agent routing, skill detection, state management, and team coordination that Claude Code now provides natively. ClaudEquip builds only what the platform doesn't handle.

---

## 10. First Task for the New Session

Initialize the plugin with the 5-file scaffold:

1. `mkdir -p .claude-plugin commands scripts`
2. Write `.claude-plugin/plugin.json` — `{"name": "claudequip", "version": "0.1.0", "description": "Persistent external CLI workers for Claude Code"}`
3. Write `commands/dispatch.md` — command with frontmatter + `` !`push-task.sh` `` invocation
4. Write `scripts/push-task.sh` — port from ZeroKit-dev with all 4 security fixes applied
5. Write `scripts/worker.sh` — rewrite `worker.js cmdStart()` + `sendTask()` as bash
6. Write `scripts/wait-for-signal.sh` — new file, platform-adaptive event-driven wait

Study `ralph-wiggum` and `feature-dev` plugins first. Match their patterns. Don't invent new ones.

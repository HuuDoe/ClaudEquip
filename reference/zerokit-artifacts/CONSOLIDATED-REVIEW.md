# Consolidated Review — All Draft Plans & Research Docs

**Date:** 2026-03-07
**Reviewers:** 4 parallel agents (3 quality, 1 security)
**Files reviewed:** `DRAFT-PLAN-v1.md`, `DRAFT-PLAN.md`, `CLAUDE-CODE-SOURCE-FINDINGS.md`
**Also inspected:** `push-task.sh`, `worker.js`, `start.sh`, `status.sh`, `signal-parser.ts`, `task-file-ops.ts`, `fs-utils.ts`, `tmux-session.ts`

---

## Severity Summary

| Severity | Count | Key Themes |
|----------|-------|------------|
| CRITICAL | 4 | Shell injection, sandbox bypass, fabricated evidence, inotifywait unvalidated |
| HIGH | 6 | TOCTOU race, signal tampering, scope underestimation, missing build arch |
| MEDIUM | 8 | Redundancy across docs, stop-hook DoS, JSONL access control, hook trust model |
| LOW | 5 | Inflated numbers, hardcoded paths, temp file cleanup, cosmetic claims |

---

## CRITICAL Findings (fix before building)

### C1. Shell injection in push-task.sh (Security)
**File:** `.omc/persistent-codex/push-task.sh:55-67`
Shell variables (`$NEXT_ID`, `$SUBJ_TMP`, `$TASK_FILE`, `$WORKER`, `$TIMESTAMP`) are interpolated unsanitized into a `node -e` heredoc. A crafted worker name or CWD containing single quotes breaks out of JS string literals.
**Fix:** Pass all values via `process.env.*` instead of string interpolation.

### C2. Codex worker runs --dangerously-bypass-approvals-and-sandbox (Security)
**File:** `.omc/persistent-codex/worker.js:37`
Hardcoded full sandbox bypass. Any process that writes to `signals/*.task.md` gets arbitrary code execution. The plans propose making this configurable, which widens the attack surface.
**Fix:** Signals directory must be `0700`. Task instruction files need validation. Configurable worker flags need a whitelist, not passthrough.

### C3. Fabricated test count for signal-parser (Quality — DRAFT-PLAN-v1)
**File:** `DRAFT-PLAN-v1.md:111`
Claims signal-parser has "17 tests" and is "solid." No test file for signal-parser exists anywhere. The only test file is `persistent-worker.test.ts` (11 tests, none covering signal-parser).
**Fix:** Delete the "17 tests" claim. Add "needs tests before extraction" prerequisite.

### C4. inotifywait unvalidated as cross-platform solution (Quality — both plans)
**File:** `DRAFT-PLAN-v1.md:219`, `DRAFT-PLAN.md` sections 7-8
The core architectural bet (`inotifywait` replacing polling) has three problems:
1. **macOS has no inotifywait** — needs `fswatch` or `fs.watch` fallback
2. **Not installed by default on most Linux** — requires `inotify-tools` package
3. **Race condition:** if done signal arrives between dispatch and watcher start, watcher blocks forever
**Fix:** Add platform compatibility section. Define fallback chain. Use pre-check + watch pattern.

---

## HIGH Findings

### H1. TOCTOU race in task ID assignment (Security)
**File:** `push-task.sh:23-27`
Check-then-act pattern without locking. Two concurrent invocations claim same ID, second silently overwrites first.
**Fix:** Use `set -o noclobber` for atomic create-or-fail, matching the `O_CREAT|O_EXCL` pattern already in `task-file-ops.ts`.

### H2. Signal channel has no integrity verification (Security)
**File:** `worker.js:222-229`, `signal-parser.ts:116-133`
Any local process can forge a `{taskId}.done.json`. No HMAC, nonce, or process-ID check.
**Fix:** Include a nonce in dispatch, require it back in done signal. Set signals dir to `0700`.

### H3. tmux send-keys prompt injection (Security)
**File:** `worker.js:103, 212`
Task subject/description from untrusted JSON embedded directly into Codex instruction file. Crafted subject could override the completion protocol.
**Fix:** Validate task ID format (numeric only). Sanitize subject/description for control characters.

### H4. 4-day timeline is unrealistic (Quality — DRAFT-PLAN)
15-20 distinct implementation tasks for a solo developer on a new project with no build pipeline.
**Fix:** Revise to 7-8 days, or explicitly mark which phases can slip.

### H5. Missing build architecture (Quality — DRAFT-PLAN)
No definition of: where `tsc` outputs, how CJS entry points consume ESM/TS modules, dual CJS/ESM strategy.
**Fix:** Add "Build Architecture" subsection. This blocks Phase 1 scaffolding.

### H6. 500-line estimate is ~50% too low (Quality — DRAFT-PLAN)
Existing `worker.js` is 286 lines. Proposed replacement across 6 files totals 460 lines before tests, types, or error handling. Real number: 800-1200 lines.
**Fix:** Revise estimate upward or explicitly state what error handling is deferred.

---

## MEDIUM Findings

### M1. Three documents overlap with diverging prescriptive guidance
DRAFT-PLAN-v1, DRAFT-PLAN, and SOURCE-FINDINGS all cover "what to bring / what not to bring" with slightly different advice. COST-MEASUREMENT.md is "keep" in one section, "leave" in another.
**Fix:** Consolidate into one authoritative document. SOURCE-FINDINGS = factual reference. DRAFT-PLAN = prescriptive plan. Delete redundant sections.

### M2. DRAFT-PLAN-v1 has triple internal redundancy
Parts 2.2, 2.3, and Summary say the same thing. Part 4 ("What We Actually Learned") restates Parts 1-2.
**Fix:** Delete Part 4. Merge Part 2.3 table into Part 2.2. Cuts 311→~200 lines.

### M3. hooks.json format in SOURCE-FINDINGS is wrong
Shows flat `{event, command, timeout}` array. Real format is nested: `{"hooks": {"EventName": [{"hooks": [{"type": "command", "command": "...", "timeout": N}]}]}}`.
**Fix:** Replace example with actual format from official plugins.

### M4. "No foreman" claim contradicts proposed worker-dispatch agent
SOURCE-FINDINGS says "don't bring foreman tier" while proposing `worker-dispatch.md (haiku)` that does foreman duties.
**Fix:** Either genuinely remove the dispatch agent or acknowledge it's a lightweight foreman.

### M5. Stop hook persistence = DoS surface (Security)
No max iteration count in the hook itself. No kill switch documented in new plugin plans.
**Fix:** Hard max iterations in Stop hook. Filesystem kill switch (touch `.plugin/STOP`).

### M6. PreToolUse hook trust model undocumented (Security)
Hook scripts run with full user privileges. Output is trusted without verification.
**Fix:** Document trust model explicitly in the plugin's security section.

### M7. JSONL inbox/outbox files lack access controls (Security)
Default permissions, no file locking. Any local process can forge messages or corrupt files.
**Fix:** `0700` on communication directories. File-level locking for appends.

### M8. Agent definitions lack acceptance criteria (Quality — DRAFT-PLAN)
"Port 5 agents" has no definition of done. Is it copying markdown? Writing a definitions.ts entry? Testing resolution?
**Fix:** Define what "ported" means per agent.

---

## LOW Findings

- **L1.** Inflated line counts: "1,400+ lines" is actually ~1,080. `sleep(5000)` is actually `sleep(3000)`.
- **L2.** Plugin count wrong: "14 example plugins" is 12 + 1 guide + 1 README.
- **L3.** code-explorer model wrong: claimed haiku, actually sonnet.
- **L4.** Hardcoded paths in `start.sh`/`status.sh` leak username into version control.
- **L5.** Temp file cleanup not guaranteed on script interruption (needs `trap cleanup EXIT`).

---

## Top 5 Actions (Priority Order)

1. **Fix push-task.sh injection** — Switch `node -e` to use `process.env.*`. Add `set -o noclobber` for ID allocation. Add `trap cleanup EXIT`. This is the primary entry point and has 3 distinct vulnerabilities. (~30 min)

2. **Add platform compatibility for inotifywait** — Define fallback chain: `inotifywait` (Linux) → `fswatch` (macOS) → `fs.watch` (Node.js universal). Add pre-check + watch pattern to handle the start-before-signal race. (~1 hour)

3. **Lock down signals directory** — `chmod 0700` on signals/, inbox/, outbox/ directories. Add nonce to task dispatch and require it back in done signal. (~30 min)

4. **Consolidate documents** — Merge DRAFT-PLAN-v1 corrections into DRAFT-PLAN. Make SOURCE-FINDINGS purely factual (remove prescriptive sections). Fix all numerical inaccuracies. (~1 hour)

5. **Revise DRAFT-PLAN estimates** — Timeline: 4 days → 7-8 days. Line count: 500 → 800-1200. Add build architecture subsection. Define agent porting acceptance criteria. (~30 min)

---

## Architecture-Level Observation

> The TypeScript layer (`task-file-ops.ts`, `fs-utils.ts`, `team-server.ts`) has materially better security than the shell layer (`push-task.sh`, `start.sh`, `status.sh`). The shell scripts bypass all sanitization, locking, and path validation that the TS code provides. **The plans propose making the weakest security surface (push-task.sh) the primary entry point for the new plugin.** The highest-impact fix: rewrite push-task.sh to call the TS dispatch functions, or port the shell `node -e` to use env vars + add locking.

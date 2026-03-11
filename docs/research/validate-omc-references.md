---
date: 2026-02-27
author: Codex
agent_used: Codex
skills_used: []
tags:
  - reference-validation
  - OMC
  - OhMyOpenCode
  - codex_skill
  - Anthropic
  - agent-teams
source_scope:
  - public-web
  - github
  - docs
---
# Reference Validation for OMC Persistent Codex ReEvaluation

## Summary
I verified the four references named in the report (oh-my-claudecode v4.5.1, oh-my-opencode dev, codex_skill, and Anthropic Agent Teams). Most technical comparisons are directionally correct, but there are several concrete mismatches or over-assertions:

- **codex_skill versioning**: I could not find a v5.0.0 tag or release for `lploc94/codex_skill`. The repo shows no releases/tags in the GitHub UI. citeturn17view0
- **codex_skill PID safety**: `codex-runner.js` verifies target processes via command-line inspection using `ps`/Windows tools, not `/proc/{pid}/cmdline`. The report’s `/proc` phrasing is inaccurate. citeturn22view0
- **oh-my-opencode agent counts and “7‑element task()”**: docs describe named agents, an intent gate, and category routing, but do not state “11 agents across 5+ models” or a 7‑element task tool. Those details are unverified. citeturn11view0turn13view0turn14view0
- **OMC inbox/outbox format**: the OMC worker overlay specifies an `inbox.md` and a mailbox directory, but I did not find evidence in the inspected files that the inbox/outbox is JSONL. That claim is unverified. citeturn25view0

Everything below details validated items and corrections per reference.

---

## 1) oh-my-claudecode (v4.5.1) — Runtime/Team Bridge

### Verified claims from the report
- **Send‑keys limit and adaptive retry**: `sendToWorker` truncates messages to 200 chars and includes copy‑mode guards plus an adaptive retry path that uses `C-u` and re‑sends. citeturn27view3turn27view4
- **Pane readiness/trust/busy detection**: `paneLooksReady`, `paneHasTrustPrompt`, and `paneHasActiveTask` exist and are used in tmux session handling. citeturn27view0
- **Copy‑mode protection**: `paneInCopyMode` is used to avoid key injection when tmux is in copy mode. citeturn27view4
- **Worker overlay protocol**: overlay includes task claiming, inbox path, heartbeat path, done signal format, and shutdown protocol. citeturn25view0
- **Heartbeat and stall detection**: team monitor checks worker heartbeat timestamps; watchdog treats stale heartbeats as unresponsive. citeturn26view4turn26view5
- **Task locking and blockers**: file locking (`withTaskLock`, `acquireTaskLock`), blocked‑by resolution, and retry sidecar/limits are implemented in task-file operations. citeturn28view0turn29view0
- **Failure sidecars + retry exhaustion**: `writeTaskFailure` and `isTaskRetryExhausted` exist. citeturn29view0
- **Path sanitization / resolved‑path validation**: task file ops uses `sanitizeName` and `validateResolvedPath` for safe paths. citeturn29view0

### Corrections / overstatements
- **Inbox/Outbox JSONL**: The worker overlay uses `inbox.md` and a mailbox directory, but JSONL inbox/outbox is not shown in inspected files. The report’s “JSONL inbox/outbox” phrasing is not supported by the referenced sources. citeturn25view0
- **“runtime-cli.cjs” vs source**: Most behaviors cited in the report live in `src/team/*` (tmux‑session, runtime, task-file-ops, worker-bootstrap) and are compiled into `bridge/runtime-cli.cjs`. The core behavior is correct, but the exact file attribution is blurred. citeturn6view0turn8view2turn27view3turn29view0

---

## 2) oh-my-opencode (dev branch)

### Verified claims from the report
- **Intent Gate / intent classification**: The docs explicitly describe an “Intent Gate” that classifies user intent before action. citeturn13view0
- **Category-based delegation**: Sisyphus delegates by **category** (e.g., `visual-engineering`, `ultrabrain`, `quick`, `deep`) instead of model name. citeturn13view0turn14view0
- **Multi-layer orchestration (Prometheus/Atlas/Sisyphus)**: The orchestration guide and overview describe the layered system and roles. citeturn13view0turn14view0
- **Notepad system**: `.sisyphus/notepads/{plan-name}/` with `learnings.md`, `decisions.md`, `issues.md`, `verification.md`, and `problems.md` is documented. citeturn14view0
- **Session continuity / boulder.json**: `/start-work` checks `.sisyphus/boulder.json` for resume behavior. citeturn14view0

### Corrections / unverified points
- **“11 agents across 5+ models”**: The dev README and overview enumerate multiple agents and categories but do not state this count. This is not confirmed. citeturn11view0turn13view0
- **“task() tool with 7 elements”**: No explicit 7‑element task schema appears in the orchestration docs examined. This is unverified. citeturn14view0

---

## 3) codex_skill (lploc94)

### Verified claims from the report
- **Runner architecture**: `codex-runner.js` provides `start`, `poll`, `stop`, and `_watchdog`. citeturn22view0
- **Execution mode**: It runs `codex exec --json` with `--sandbox read-only` for non‑resume runs. citeturn22view0
- **Thread persistence**: Supports `--thread-id` resume mode and parses `thread_id` from JSONL. citeturn22view0
- **Watchdog + stall detection**: A watchdog process is spawned; poll detects stalls (~3 minutes) and marks stalled. citeturn22view0
- **PID safety**: It verifies codex/watchdog processes via command line before killing. citeturn22view0
- **Review output**: Extracts `agent_message` text and writes `review.txt`. citeturn22view0
- **Stalemate detection guidance in skills**: The `codex-think-about` skill explicitly instructs to detect stalemate when arguments repeat. citeturn23view3

### Corrections / unverified points
- **Version “v5.0.0”**: I could not find any releases/tags in the repository UI. The `v5.0.0` claim is not supported by the public repo metadata. citeturn17view0
- **“/proc/{pid}/cmdline”**: The runner verifies processes using `ps` (Unix) or PowerShell/WMIC (Windows), not `/proc`. The report’s wording is inaccurate. citeturn22view0
- **“completion detection = exit code + review.txt”**: The runner uses JSONL event parsing (`turn.completed` / `turn.failed`) and process‑alive checks; it does not rely solely on process exit. citeturn22view0

---

## 4) Anthropic Claude Code Agent Teams (experimental)

### Verified claims from the report
- **Experimental and disabled by default**: Requires `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS`. citeturn24view0
- **Display modes**: Supports in‑process and split‑pane (`tmux`/iTerm2) modes. citeturn24view0
- **Plan approval requirement**: Teammates can be required to plan; lead approves before implementation. citeturn24view0
- **Direct teammate messaging**: You can message teammates directly in both display modes. citeturn24view0
- **Shared task list + file locking**: Task claiming uses file locking and supports dependencies. citeturn24view0
- **Shutdown protocol**: Lead sends shutdown request; teammate can approve and exit. citeturn24view0
- **Cleanup**: Lead runs cleanup after teammates shut down. citeturn24view0
- **Quality gates**: Hooks `TeammateIdle` and `TaskCompleted` can enforce gates. citeturn24view0

### Corrections / unverified points
- **TeamCreate/TaskCreate/SendMessage/TeamDelete**: The agent‑teams doc does not expose or name these API calls. It describes behavior rather than named API methods. These explicit names are not documented on the referenced page. citeturn24view0

---

## Bottom Line
Claude’s report is **mostly accurate** on the big‑picture comparisons, but several **specific claims are either unverified or inaccurate**:

- codex_skill version `v5.0.0` appears unsupported by public tags/releases.
- codex_skill PID safety uses `ps`/PowerShell, not `/proc`.
- oh‑my‑opencode agent count and “7‑element task()” schema are not stated in the cited docs.
- OMC inbox/outbox “JSONL” format is not evidenced in the inspected sources (inbox is `inbox.md`).

If you want, I can cross‑validate any remaining sub‑claims (e.g., inbox/outbox formats) by pulling additional files or pinned versions.

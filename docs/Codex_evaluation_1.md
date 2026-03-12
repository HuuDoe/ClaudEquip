How It’s Managed

  - Spawning is handled by worker.sh:69. It creates .switchboard/* with 0700, reads .switchboard/
config.json,
  validates the binary, kills any old switchboard-worker session, starts a new detached tmux session in the
  repo root, stores the pane ID in pane-id.txt, and waits up to 30s for a prompt.
  - Dispatch is handled by dispatch.sh:45. It allocates a task-### ID, writes .switchboard/tasks/
<id>.task.md,
  stores last-task-id, auto-starts the worker if the pane is missing/dead, and then types Please read and
  execute the task in <task-file> into the pane with tmux send-keys via worker.sh:221.
  - Completion is entirely file-based. The worker is expected to write .switchboard/signals/<id>.done.json,
  and wait-for-signal.sh:19 waits for that file and prints it.
  - Shutdown is blunt: worker.sh:141 sends Ctrl-C, waits one second, kills the tmux session, and
deletes pane-
  id.txt.

  What Happens When Something Goes Wrong

  - If the tmux session dies mid-task, there is no watchdog, replay, or resume. wait-for-signal.sh keeps
  waiting until timeout; the next dispatch will notice the stale pane and start a fresh worker, but the in-
  flight task is not recovered. The task file stays pending and any in-memory Codex context is gone. See
  worker.sh:73, worker.sh:236, and wait-for-signal.sh:147.
  - If the worker made partial repo edits before dying, those edits remain on disk. There is no checkpoint,
  rollback, output journal, or “mark failed on crash” mechanism.
  - If the pane is alive but in the wrong UI state, send-keys still fires. That means the pointer can land
in
  the wrong prompt/context. The startup path also auto-presses Enter on a detected trust prompt in
  worker.sh:123.
  - If you stop the worker while it is busy, it is interrupted rather than drained. The PRD wants graceful
  shutdown later, but current code does not do that yet; compare worker.sh:150 with SWITCHBOARD-PRD.md:401.
  - Recovery today is manual: inspect status, restart the worker, re-send the pending task file, and wait on
  an explicit task ID rather than relying on last-task-id.

  Threat Model

  - The real trust boundary is local same-user processes, not the network. 0700 on .switchboard helps
against
  other OS users, but any process running as you can still tamper with config, task files, or signals.
  - The highest integrity risk is forged completion. wait-for-signal.sh trusts the existence of .done.json
  with no nonce, HMAC, PID, or schema verification, so a local process can fake task success. See wait-for-
  signal.sh:54 and CONSOLIDATED-REVIEW.md:55.
  - The highest execution risk is config abuse. worker.sh:85 quotes the binary, but it concatenates flags
into
  a bash -c string. So .switchboard/config.json is effectively trusted code. The safety fields in
  config.json.tmpl:13 are parsed, but the allowlist policy is not enforced in the current script.
  - There is still a task-ID/data-loss race. dispatch.sh:45 says “atomic,” but the current code is just if
[ !
  -f ] plus direct write to the final path. That is check-then-create, not atomic create-or-fail. Two
  concurrent dispatches can still collide.
  - Scope control is weak. The PRD expects owned_paths and acceptance_criteria in the task packet, but the
  shipped template only contains task ID, class, done path, timestamp, and a freeform objective in
  task.md.tmpl:1. So the worker is not actually constrained to declared file ownership today.
  - Status is heuristic, not authoritative. worker.sh:180 infers WORKING/IDLE by scraping terminal text, not
  by a heartbeat or worker protocol.

  Net: this should be treated as a trusted single-user convenience wrapper, not a durable or integrity-
  preserving job runner. If you want it to survive bad sessions safely, the first fixes are: signed/nonced
  done files, atomic task creation with temp+rename/locking, array-based command exec instead of bash -c,
  heartbeat + requeue for pending tasks, and real task scoping (owned_paths, acceptance criteria, durable
  failure states).

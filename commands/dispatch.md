---
name: dispatch
description: Dispatch a task to a persistent external CLI worker
argument-hint: <task description>
---

Dispatch a task to a persistent external CLI worker (Codex, Claude CLI, Gemini, or any configured binary).

The worker runs in a tmux session and survives across tasks. Task delivery uses the pointer-file pattern to avoid tmux send-keys buffer limits.

## Usage

Run this to dispatch:

```
!`bash ${CLAUDE_PLUGIN_ROOT}/scripts/dispatch.sh "$ARGUMENTS"`
```

Then wait for the result in the background:

```
!`bash ${CLAUDE_PLUGIN_ROOT}/scripts/wait-for-signal.sh`
```

The wait script reads the last dispatched task ID from `.switchboard/state/last-task-id` and blocks until the worker writes a `.done.json` signal file. When the signal arrives, it prints the JSON result.

## What happens

1. `dispatch.sh` allocates an atomic task ID, writes a `.task.md` file with YAML frontmatter, starts the worker if needed, and sends a pointer via tmux send-keys.
2. The worker reads the task file, executes it, and writes `.switchboard/signals/{id}.done.json` when complete.
3. `wait-for-signal.sh` detects the done file via inotifywait/fswatch/node and prints the result.

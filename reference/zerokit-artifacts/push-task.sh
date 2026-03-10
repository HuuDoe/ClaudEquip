#!/usr/bin/env bash
# Push a task to the persistent Codex worker.
# Auto-injects CONVENTIONS.md + learnings.md into every task description.
# Usage: push-task.sh <subject> <description>

CWD="$(git -C "$(dirname "$(readlink -f "$0")")" rev-parse --show-toplevel 2>/dev/null || echo "/home/diabel/Desktop/ZeroKit-dev")"
WORKER="codex-worker"
TASKS_DIR="$CWD/.omc/state/team/persistent-codex/tasks"
PANE_FILE="$CWD/.omc/persistent-codex/pane-id.txt"
CONVENTIONS="$CWD/.omc/persistent-codex/CONVENTIONS.md"
LEARNINGS="$CWD/.omc/persistent-codex/learnings.md"

SUBJECT="$1"
DESCRIPTION="$2"

if [ -z "$SUBJECT" ] || [ -z "$DESCRIPTION" ]; then
  echo "Usage: push-task.sh <subject> <description>"
  exit 1
fi

# Find next task ID
mkdir -p "$TASKS_DIR"
NEXT_ID=1
while [ -f "$TASKS_DIR/$NEXT_ID.json" ]; do
  NEXT_ID=$((NEXT_ID + 1))
done

TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
TASK_FILE="$TASKS_DIR/$NEXT_ID.json"

# Write subject/description/context to temp files (avoids shell escaping issues)
SUBJ_TMP=$(mktemp)
DESC_TMP=$(mktemp)
CTX_TMP=$(mktemp)

printf '%s' "$SUBJECT" > "$SUBJ_TMP"
printf '%s' "$DESCRIPTION" > "$DESC_TMP"

# Build enriched description: conventions + learnings + task body
{
  if [ -f "$CONVENTIONS" ]; then
    printf '## Project conventions\n\n'
    cat "$CONVENTIONS"
    printf '\n\n---\n\n'
  fi
  if [ -f "$LEARNINGS" ]; then
    printf '## Accumulated learnings from prior tasks\n\n'
    cat "$LEARNINGS"
    printf '\n\n---\n\n'
  fi
  printf '## Task\n\n'
  printf '%s' "$DESCRIPTION"
} > "$CTX_TMP"

node -e "
const fs = require('fs');
const task = {
  id: '$NEXT_ID',
  subject: fs.readFileSync('$SUBJ_TMP', 'utf8'),
  description: fs.readFileSync('$CTX_TMP', 'utf8'),
  status: 'pending',
  owner: '$WORKER',
  createdAt: '$TIMESTAMP'
};
fs.writeFileSync('$TASK_FILE', JSON.stringify(task, null, 2) + '\n');
console.log('Task written:', task.subject);
"
rm -f "$SUBJ_TMP" "$DESC_TMP" "$CTX_TMP"

# Auto-start worker if not running
BRIDGE_ALIVE=false
if [ -f "$PANE_FILE" ]; then
  PANE_ID=$(cat "$PANE_FILE")
  if tmux display-message -t "$PANE_ID" -p "#{pane_id}" 2>/dev/null | grep -q "%"; then
    BRIDGE_ALIVE=true
  fi
fi

if [ "$BRIDGE_ALIVE" = false ]; then
  echo "Starting Codex worker..."
  node "$CWD/.omc/persistent-codex/worker.js" start
fi

# Send the task
node "$CWD/.omc/persistent-codex/worker.js" send "$TASK_FILE"

echo ""
echo "Task $NEXT_ID queued. Poll: node .omc/persistent-codex/worker.js poll $NEXT_ID"
echo "Status:  bash .omc/persistent-codex/status.sh"

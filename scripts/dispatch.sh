#!/usr/bin/env bash
# dispatch.sh — Create a task file and deliver it to the persistent worker.
#
# Usage:
#   dispatch.sh <task description>
#
# Security:
#   - Atomic task IDs via set -o noclobber (no TOCTOU race)
#   - All values written via printf, never interpolated into node -e
#   - Temp file cleanup via trap EXIT
#   - Signals directory chmod 0700

set -euo pipefail

# Resolve paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
SWITCHBOARD_DIR="$PROJECT_ROOT/.switchboard"
TASKS_DIR="$SWITCHBOARD_DIR/tasks"
SIGNALS_DIR="$SWITCHBOARD_DIR/signals"
STATE_DIR="$SWITCHBOARD_DIR/state"
TEMPLATE="$PLUGIN_ROOT/templates/task.md.tmpl"

# Temp file tracking
TMPFILES=()
cleanup() {
  for f in "${TMPFILES[@]}"; do
    rm -f "$f"
  done
}
trap cleanup EXIT

# Validate input
DESCRIPTION="${*:1}"
if [ -z "$DESCRIPTION" ]; then
  echo "Usage: dispatch.sh <task description>" >&2
  exit 1
fi

# Ensure directories exist with restricted permissions
mkdir -p "$TASKS_DIR" "$SIGNALS_DIR" "$STATE_DIR"
chmod 0700 "$SWITCHBOARD_DIR" "$TASKS_DIR" "$SIGNALS_DIR" "$STATE_DIR"

# ── Atomic task ID allocation ─────────────────────────────────────────────────
# Check for existing task files (the durable record), not ephemeral lock files.
# noclobber on the task file itself prevents TOCTOU race between concurrent dispatches.

set -o noclobber
TASK_ID=""
TASK_FILE=""
for NEXT_NUM in $(seq 1 9999); do
  CANDIDATE="task-$(printf '%03d' "$NEXT_NUM")"
  CANDIDATE_FILE="$TASKS_DIR/${CANDIDATE}.task.md"
  { : > "$CANDIDATE_FILE"; } 2>/dev/null && { TASK_ID="$CANDIDATE"; TASK_FILE="$CANDIDATE_FILE"; break; }
done
[ -n "$TASK_ID" ] || { echo "ERROR: Could not allocate task ID (exceeded 9999)" >&2; exit 1; }
set +o noclobber

# ── Build task file from template ────────────────────────────────────────────

TIMESTAMP="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
DONE_PATH=".switchboard/signals/${TASK_ID}.done.json"
DONE_FILE_ABS="$SIGNALS_DIR/${TASK_ID}.done.json"

# Remove stale done signal if it exists
rm -f "$DONE_FILE_ABS"

if [ -f "$TEMPLATE" ]; then
  # Use awk for safe template substitution — no sed injection from user content
  awk \
    -v task_id="$TASK_ID" \
    -v done_path="$DONE_PATH" \
    -v timestamp="$TIMESTAMP" \
    -v description="$DESCRIPTION" \
    '{
      gsub(/TASK_ID_PLACEHOLDER/, task_id)
      gsub(/DONE_PATH_PLACEHOLDER/, done_path)
      gsub(/TIMESTAMP_PLACEHOLDER/, timestamp)
      gsub(/DESCRIPTION_PLACEHOLDER/, description)
      print
    }' "$TEMPLATE" > "$TASK_FILE"
else
  # Fallback: create task file directly
  cat > "$TASK_FILE" <<TASKEOF
---
task_id: "${TASK_ID}"
task_class: "external"
done_path: "${DONE_PATH}"
created_at: "${TIMESTAMP}"
---

## Objective

${DESCRIPTION}

## Completion Protocol

When fully done, write this exact JSON to \`${DONE_PATH}\`:

\`\`\`json
{
  "taskId": "${TASK_ID}",
  "status": "completed",
  "summary": "<brief summary of what was done>",
  "completedAt": "<ISO 8601 timestamp>"
}
\`\`\`

If the task fails, use \`"status": "failed"\` and include an \`"error"\` field.

Do not exit after writing the signal. Wait for the next task.
TASKEOF
fi

# Save last task ID for wait-for-signal.sh to pick up
printf '%s' "$TASK_ID" > "$STATE_DIR/last-task-id"
printf '%s' "$TASK_FILE" > "$STATE_DIR/last-task-file"

# ── Auto-start worker if not running ────────────────────────────────────────

PANE_FILE="$STATE_DIR/pane-id.txt"
WORKER_ALIVE=false

if [ -f "$PANE_FILE" ]; then
  PANE_ID="$(cat "$PANE_FILE")"
  if tmux display-message -t "$PANE_ID" -p '#{pane_id}' 2>/dev/null | grep -q '^%'; then
    WORKER_ALIVE=true
  fi
fi

if [ "$WORKER_ALIVE" = false ]; then
  echo "Starting worker..."
  bash "$SCRIPT_DIR/worker.sh" start
fi

# ── Deliver task via pointer-file pattern ────────────────────────────────────

bash "$SCRIPT_DIR/worker.sh" send "$TASK_FILE"

echo ""
echo "Dispatched: $TASK_ID"
echo "Task file:  $TASK_FILE"
echo "Done path:  $DONE_PATH"
echo ""
echo "Wait for result: bash $SCRIPT_DIR/wait-for-signal.sh"

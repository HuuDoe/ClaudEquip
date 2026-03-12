#!/usr/bin/env bash
# wait-for-signal.sh — Block until a worker writes a .done.json completion signal.
#
# Usage:
#   wait-for-signal.sh [task-id] [timeout-seconds]
#
# If task-id is omitted, reads from .switchboard/state/last-task-id.
# Platform-adaptive: inotifywait (Linux) → fswatch (macOS) → node fs.watch (fallback).
# Race condition fix: checks for existing done file BEFORE starting watcher.

set -euo pipefail

# Resolve paths
PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
SWITCHBOARD_DIR="$PROJECT_ROOT/.switchboard"
SIGNALS_DIR="$SWITCHBOARD_DIR/signals"
STATE_DIR="$SWITCHBOARD_DIR/state"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PANE_FILE="$STATE_DIR/pane-id.txt"

# Read task ID (from argument or last-task-id file)
TASK_ID="${1:-}"
if [ -z "$TASK_ID" ]; then
  LAST_ID_FILE="$STATE_DIR/last-task-id"
  if [ -f "$LAST_ID_FILE" ]; then
    TASK_ID="$(cat "$LAST_ID_FILE")"
  else
    echo "ERROR: No task ID provided and no last-task-id found." >&2
    echo "Usage: wait-for-signal.sh [task-id] [timeout-seconds]" >&2
    exit 1
  fi
fi

TASK_FILE=""
if [ -f "$STATE_DIR/last-task-file" ]; then
  TASK_FILE="$(cat "$STATE_DIR/last-task-file")"
fi

TIMEOUT="${2:-600}"

# Validate task ID — prevent path traversal
if [[ "$TASK_ID" =~ [^a-zA-Z0-9._-] ]]; then
  echo "ERROR: Invalid task ID (contains unsafe characters): $TASK_ID" >&2
  exit 1
fi

# Validate timeout is a positive integer
if ! [[ "$TIMEOUT" =~ ^[0-9]+$ ]] || [ "$TIMEOUT" -eq 0 ]; then
  echo "ERROR: Timeout must be a positive integer, got: $TIMEOUT" >&2
  exit 1
fi

DONE_FILE="$SIGNALS_DIR/${TASK_ID}.done.json"

# Verify taskId before accepting — prevents local forgery
accept_done() {
  jq -e --arg id "$TASK_ID" '.taskId == $id' "$1" > /dev/null 2>&1 || {
    echo "ERROR: done.json taskId mismatch or invalid JSON for $TASK_ID" >&2
    exit 1
  }
  cat "$1"
}

# Watchdog: check if worker pane is alive
pane_alive_check() {
  [ -f "$PANE_FILE" ] || return 1
  tmux display-message -t "$(cat "$PANE_FILE")" -p '#{pane_id}' 2>/dev/null | grep -q '^%'
}

# Restart worker and re-deliver pending task
restart_worker() {
  echo "WARNING: Worker died mid-task. Restarting..." >&2
  bash "$SCRIPT_DIR/worker.sh" start
  [ -n "$TASK_FILE" ] && [ -f "$TASK_FILE" ] && bash "$SCRIPT_DIR/worker.sh" send "$TASK_FILE"
}

# Ensure signals directory exists with restricted permissions
mkdir -p "$SIGNALS_DIR"
chmod 0700 "$SIGNALS_DIR"

# ── Race condition fix: check BEFORE watching ────────────────────────────────

if [ -f "$DONE_FILE" ]; then
  accept_done "$DONE_FILE"
  exit 0
fi

# ── Platform-adaptive event-driven wait ──────────────────────────────────────

echo "Waiting for $TASK_ID completion (timeout: ${TIMEOUT}s)..." >&2

if command -v inotifywait &>/dev/null; then
  # Linux: inotifywait is most efficient
  # Loop because inotifywait may fire for other files in the directory
  DEADLINE=$((SECONDS + TIMEOUT))
  while [ "$SECONDS" -lt "$DEADLINE" ]; do
    REMAINING=$((DEADLINE - SECONDS))
    [ "$REMAINING" -le 0 ] && break
    if [ -f "$DONE_FILE" ]; then
      accept_done "$DONE_FILE"
      exit 0
    fi
    INTERVAL=$(( REMAINING < 30 ? REMAINING : 30 ))
    inotifywait -q -t "$INTERVAL" -e create -e moved_to "$SIGNALS_DIR" &>/dev/null || true
    if [ -f "$DONE_FILE" ]; then
      accept_done "$DONE_FILE"
      exit 0
    fi
    pane_alive_check || restart_worker
  done

elif command -v fswatch &>/dev/null; then
  # macOS: fswatch
  DEADLINE=$((SECONDS + TIMEOUT))
  while [ "$SECONDS" -lt "$DEADLINE" ]; do
    if [ -f "$DONE_FILE" ]; then
      accept_done "$DONE_FILE"
      exit 0
    fi
    REMAINING=$((DEADLINE - SECONDS))
    [ "$REMAINING" -le 0 ] && break
    timeout "$REMAINING" fswatch -1 "$SIGNALS_DIR" &>/dev/null || true
    if [ -f "$DONE_FILE" ]; then
      accept_done "$DONE_FILE"
      exit 0
    fi
    pane_alive_check || restart_worker
  done

else
  # Universal fallback: node fs.watch
  # All variable values passed via environment to avoid shell injection
  DONE_FILE_ENV="$DONE_FILE" \
  SIGNALS_DIR_ENV="$SIGNALS_DIR" \
  TASK_ID_ENV="$TASK_ID" \
  TIMEOUT_ENV="$TIMEOUT" \
  node -e '
    const fs = require("fs");
    const doneFile = process.env.DONE_FILE_ENV;
    const signalsDir = process.env.SIGNALS_DIR_ENV;
    const taskId = process.env.TASK_ID_ENV;
    const timeout = parseInt(process.env.TIMEOUT_ENV, 10) * 1000;

    if (fs.existsSync(doneFile)) {
      process.stdout.write(fs.readFileSync(doneFile, "utf8"));
      process.exit(0);
    }

    const watcher = fs.watch(signalsDir, (eventType, filename) => {
      if (filename === taskId + ".done.json" && fs.existsSync(doneFile)) {
        watcher.close();
        clearTimeout(timer);
        process.stdout.write(fs.readFileSync(doneFile, "utf8"));
        process.exit(0);
      }
    });

    const timer = setTimeout(() => {
      watcher.close();
      process.exit(1);
    }, timeout);
  '

  # If node exited with 0, it already printed the result
  if [ $? -eq 0 ]; then
    exit 0
  fi
fi

# ── Timeout ──────────────────────────────────────────────────────────────────

# Final check in case signal arrived right at deadline
if [ -f "$DONE_FILE" ]; then
  accept_done "$DONE_FILE"
  exit 0
fi

printf '{"taskId":"%s","status":"timeout","error":"Timed out after %ss"}' "$TASK_ID" "$TIMEOUT" >&2
exit 1

#!/usr/bin/env bash
# worker.sh — Start, stop, and manage a persistent external CLI worker in tmux.
#
# Usage:
#   worker.sh start [config-path]   — Start worker in a tmux session
#   worker.sh stop                  — Gracefully stop the worker
#   worker.sh status                — Check worker health
#   worker.sh send <task-file>      — Deliver a task via pointer-file pattern
#
# Security: chmod 0700 on state dirs, no hardcoded binaries, trap cleanup.

set -euo pipefail

# Resolve plugin root (directory containing scripts/)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Project root = git root or current directory
PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
SWITCHBOARD_DIR="$PROJECT_ROOT/.switchboard"
STATE_DIR="$SWITCHBOARD_DIR/state"
CONFIG_FILE="$SWITCHBOARD_DIR/config.json"
PANE_FILE="$STATE_DIR/pane-id.txt"
PID_FILE="$STATE_DIR/worker.pid"
TMUX_SESSION="switchboard-worker"

# Temp file tracking for cleanup
TMPFILES=()
cleanup() {
  for f in "${TMPFILES[@]}"; do
    rm -f "$f"
  done
}
trap cleanup EXIT

# Ensure state directories exist with restricted permissions
init_dirs() {
  mkdir -p "$SWITCHBOARD_DIR/tasks" "$SWITCHBOARD_DIR/signals" "$STATE_DIR"
  chmod 0700 "$SWITCHBOARD_DIR" "$SWITCHBOARD_DIR/tasks" "$SWITCHBOARD_DIR/signals" "$STATE_DIR"
}

# Read provider config; fall back to defaults if no config
read_config() {
  if [ -f "$CONFIG_FILE" ]; then
    WORKER_BIN="$(jq -r '.provider.binary // "codex"' "$CONFIG_FILE")"
    WORKER_FLAGS="$(jq -r '(.provider.flags // []) | join(" ")' "$CONFIG_FILE")"
    SANDBOX_BYPASS="$(jq -r '.safety.sandbox_bypass // false' "$CONFIG_FILE")"
  else
    WORKER_BIN="codex"
    WORKER_FLAGS="--full-auto"
    SANDBOX_BYPASS="false"
  fi

  # Validate binary exists
  if ! command -v "$WORKER_BIN" &>/dev/null; then
    echo "ERROR: Worker binary '$WORKER_BIN' not found in PATH" >&2
    exit 1
  fi
}

# Check if the tmux pane is alive
pane_alive() {
  local pane_id="$1"
  tmux display-message -t "$pane_id" -p '#{pane_id}' 2>/dev/null | grep -q '^%' 2>/dev/null
}

# ── start ────────────────────────────────────────────────────────────────────

cmd_start() {
  init_dirs
  read_config

  # Already running?
  if [ -f "$PANE_FILE" ]; then
    local existing
    existing="$(cat "$PANE_FILE")"
    if pane_alive "$existing"; then
      echo "Worker already running in pane $existing"
      return 0
    fi
    echo "Stale pane file found, restarting..."
    rm -f "$PANE_FILE"
  fi

  # Build command — shell-quote the binary to handle paths with spaces
  local cmd
  cmd="$(printf '%q' "$WORKER_BIN")"
  if [ -n "$WORKER_FLAGS" ]; then
    cmd="$cmd $WORKER_FLAGS"
  fi

  # Kill stale tmux session if it exists
  tmux kill-session -t "$TMUX_SESSION" 2>/dev/null || true

  # Create new detached tmux session running the worker
  tmux new-session -d -s "$TMUX_SESSION" -c "$PROJECT_ROOT" \
    -- bash -c "$cmd; echo '[worker exited — press any key]'; read"

  # Capture the pane ID
  local pane_id
  pane_id="$(tmux display-message -t "$TMUX_SESSION" -p '#{pane_id}')"
  printf '%s' "$pane_id" > "$PANE_FILE"

  # Try to open a visible terminal window (kitty preferred)
  if command -v kitty &>/dev/null; then
    bash -c "kitty --title 'ClaudEquip Worker ($WORKER_BIN)' \
      --override 'foreground=#FFB347' \
      --override 'background=#1a1200' \
      -- tmux attach -t \"$TMUX_SESSION\" &disown" 2>/dev/null || true
    echo "Opened worker in kitty window."
  else
    echo "Attach manually: tmux attach -t $TMUX_SESSION"
  fi

  echo "Worker started: pane=$pane_id session=$TMUX_SESSION binary=$WORKER_BIN"

  # Wait for TUI readiness (up to 30s)
  printf 'Waiting for worker TUI...'
  local deadline=$((SECONDS + 30))
  while [ "$SECONDS" -lt "$deadline" ]; do
    local captured
    captured="$(tmux capture-pane -t "$pane_id" -p -S -40 2>/dev/null || true)"
    # Check for trust/approval prompts and auto-dismiss
    if echo "$captured" | grep -qi 'Do you trust the contents'; then
      tmux send-keys -t "$pane_id" Enter 2>/dev/null || true
      sleep 0.3
      continue
    fi
    # Check for ready prompt indicators
    if echo "$captured" | grep -qP '[›>❯]\s*$'; then
      echo ' ready.'
      return 0
    fi
    sleep 0.5
  done
  echo ' timed out (worker may still be starting).'
}

# ── stop ─────────────────────────────────────────────────────────────────────

cmd_stop() {
  if [ ! -f "$PANE_FILE" ]; then
    echo "No worker running."
    return 0
  fi

  local pane_id
  pane_id="$(cat "$PANE_FILE")"

  if pane_alive "$pane_id"; then
    # Send Ctrl-C then wait briefly
    tmux send-keys -t "$pane_id" C-c 2>/dev/null || true
    sleep 1
    # Kill the tmux session
    tmux kill-session -t "$TMUX_SESSION" 2>/dev/null || true
    echo "Worker stopped."
  else
    echo "Worker was not running (stale pane)."
  fi

  rm -f "$PANE_FILE"
}

# ── status ───────────────────────────────────────────────────────────────────

cmd_status() {
  init_dirs
  read_config

  echo "=== ClaudEquip Worker Status ==="
  echo ""
  echo "Binary:  $WORKER_BIN"
  echo "Session: $TMUX_SESSION"

  if [ ! -f "$PANE_FILE" ]; then
    echo "State:   NOT RUNNING"
  else
    local pane_id
    pane_id="$(cat "$PANE_FILE")"
    if pane_alive "$pane_id"; then
      local captured
      captured="$(tmux capture-pane -t "$pane_id" -p -S -40 2>/dev/null || true)"
      if echo "$captured" | grep -qi 'esc to interrupt\|background terminal'; then
        echo "State:   WORKING (pane $pane_id)"
      elif echo "$captured" | grep -qP '[›>❯]\s*$'; then
        echo "State:   IDLE (pane $pane_id)"
      else
        echo "State:   ALIVE (pane $pane_id)"
      fi
    else
      echo "State:   DEAD (stale pane $pane_id)"
    fi
  fi

  # Task summary
  echo ""
  echo "--- Tasks ---"
  local tasks_dir="$SWITCHBOARD_DIR/tasks"
  local signals_dir="$SWITCHBOARD_DIR/signals"
  if [ ! -d "$tasks_dir" ] || [ -z "$(ls -A "$tasks_dir" 2>/dev/null)" ]; then
    echo "No tasks dispatched yet."
  else
    for task_file in "$tasks_dir"/*.task.md; do
      [ -f "$task_file" ] || continue
      local task_id
      task_id="$(basename "$task_file" .task.md)"
      local done_file="$signals_dir/${task_id}.done.json"
      if [ -f "$done_file" ]; then
        local status
        status="$(jq -r '.status // "unknown"' "$done_file" 2>/dev/null || echo "unknown")"
        echo "  ✓ [$task_id] $status"
      else
        echo "  ○ [$task_id] pending"
      fi
    done
  fi
}

# ── send ─────────────────────────────────────────────────────────────────────

cmd_send() {
  local task_file="$1"

  if [ ! -f "$task_file" ]; then
    echo "ERROR: Task file not found: $task_file" >&2
    exit 1
  fi

  if [ ! -f "$PANE_FILE" ]; then
    echo "ERROR: No worker running. Start one with: worker.sh start" >&2
    exit 1
  fi

  local pane_id
  pane_id="$(cat "$PANE_FILE")"
  if ! pane_alive "$pane_id"; then
    echo "ERROR: Worker pane $pane_id is dead. Restart with: worker.sh start" >&2
    exit 1
  fi

  # Send pointer message via tmux send-keys (well within 4KB limit)
  local pointer="Please read and execute the task in $task_file"
  tmux send-keys -t "$pane_id" -l -- "$pointer" 2>/dev/null
  sleep 0.15
  tmux send-keys -t "$pane_id" Enter 2>/dev/null
  sleep 0.2
  tmux send-keys -t "$pane_id" Enter 2>/dev/null

  echo "Task delivered to pane $pane_id"
}

# ── main ─────────────────────────────────────────────────────────────────────

case "${1:-}" in
  start)  cmd_start ;;
  stop)   cmd_stop ;;
  status) cmd_status ;;
  send)
    if [ -z "${2:-}" ]; then
      echo "Usage: worker.sh send <task-file>" >&2
      exit 1
    fi
    cmd_send "$2"
    ;;
  *)
    echo "Usage: worker.sh <start|stop|status|send <task-file>>" >&2
    exit 1
    ;;
esac

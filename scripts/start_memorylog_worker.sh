#!/usr/bin/bash
# start_memorylog_worker.sh — Start (or restart) the memorylog sync worker
# as a detached setsid process that survives session resets.
#
# Idempotent: if a worker is already running, this script does nothing.
#
# Usage:
#   bash /home/z/my-project/scripts/start_memorylog_worker.sh

set -eu

WORKER="/home/z/my-project/scripts/memorylog_sync_worker.sh"
STATE_DIR="/home/z/my-project/scripts/.memorylog_sync"
PID_FILE="$STATE_DIR/worker.pid"

mkdir -p "$STATE_DIR"

# Check if worker already running
if [ -f "$PID_FILE" ]; then
  PID=$(cat "$PID_FILE" 2>/dev/null || echo "")
  if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
    echo "memorylog worker already running as PID $PID"
    exit 0
  fi
fi

# Make sure worker is executable
chmod +x "$WORKER" 2>/dev/null || true

# Start detached via setsid → survives session reset (becomes child of PID 1)
setsid /usr/bin/bash "$WORKER" </dev/null >"$STATE_DIR/worker.out" 2>&1 &
NEW_PID=$!
disown 2>/dev/null || true

# Wait briefly, then write PID file (setsid child, not the shell PID)
sleep 1
# The actual worker PID is the setsid child. We capture the most recent child.
ACTUAL_PID=$(pgrep -f "memorylog_sync_worker.sh" | tail -1 || echo "$NEW_PID")
echo "$ACTUAL_PID" > "$PID_FILE"

echo "memorylog worker started (setsid PID: $ACTUAL_PID)"
echo "  stdout/stderr: $STATE_DIR/worker.out"
echo "  log:           $STATE_DIR/worker.log"

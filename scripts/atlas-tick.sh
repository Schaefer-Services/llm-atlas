#!/bin/bash
# atlas-tick.sh — Tick counter for Atlas night watch
# Usage: atlas-tick.sh next  → increment and show
#        atlas-tick.sh show  → show current
set -eu

TICK_FILE="/home/z/my-project/state/tick"
mkdir -p "$(dirname "$TICK_FILE")"

case "${1:-show}" in
  next)
    if [ -f "$TICK_FILE" ]; then
      TICK=$(cat "$TICK_FILE")
      TICK=$((TICK + 1))
    else
      TICK=1
    fi
    echo "$TICK" > "$TICK_FILE"
    echo "$TICK"
    ;;
  show)
    cat "$TICK_FILE" 2>/dev/null || echo "0"
    ;;
  *)
    echo "Usage: $0 {next|show}" >&2
    exit 1
    ;;
esac

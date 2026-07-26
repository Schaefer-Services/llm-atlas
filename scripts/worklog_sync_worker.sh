#!/usr/bin/bash
# Worklog Sync Worker — Super Z
#
# Monitors /home/z/my-project/worklog.md for new entries (sections starting with '---')
# and stores them as Synapse memories. Fire & forget: started with setsid+/dev/null+disown,
# survives session resets by becoming a child of PID 1 (tini).
#
# Based on memory 334054a6 "BREAKTHROUGH: Worker-System ueberlebt Session-Reset!"
#
# Started via:
#   /usr/bin/bash -c 'setsid /usr/bin/bash /home/z/my-project/scripts/worklog_sync_worker.sh \
#     </dev/null >/home/z/my-project/scripts/.worklog_sync/worker.out 2>&1 & disown'

set -u  # don't use -e — we want to keep running even if a single sync fails

WORKLOG="/home/z/my-project/worklog.md"
STATE_DIR="/home/z/my-project/scripts/.worklog_sync"
OFFSET_FILE="$STATE_DIR/last_offset"
LOG_FILE="$STATE_DIR/worker.log"
SYNCED_FILE="$STATE_DIR/synced_hashes"   # one MD5 per line, of synced sections

# Synapse credentials (read from session_state via Python helper)
SYNAPSE_URL="https://synapse.schaefer.zone"
SYNAPSE_KEY="$(python3 -c "
import sqlite3
c = sqlite3.connect('/home/z/my-project/super-z-knowledge-base/db/agent_memory.db').cursor()
row = c.execute(\"SELECT value FROM session_state WHERE key='synapse_mind_key'\").fetchone()
print(row[0] if row else '')
" 2>/dev/null)"

mkdir -p "$STATE_DIR"
touch "$OFFSET_FILE" "$LOG_FILE" "$SYNCED_FILE"

log() {
  echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] $*" >> "$LOG_FILE"
}

log "=== Worklog Sync Worker started (PID $$, PPID $PPID) ==="
log "WORKLOG=$WORKLOG"
log "STATE_DIR=$STATE_DIR"
log "SYNAPSE_URL=$SYNAPSE_URL"
log "SYNAPSE_KEY length: ${#SYNAPSE_KEY}"

if [ -z "$SYNAPSE_KEY" ]; then
  log "ERROR: No synapse_mind_key in DB. Worker cannot store memories."
  log "Will keep running and retry on each cycle."
fi

# Initialize offset: start at end of current worklog (so we only sync NEW entries)
if [ ! -s "$OFFSET_FILE" ]; then
  if [ -f "$WORKLOG" ]; then
    WC_OUT=$(wc -c < "$WORKLOG")
    echo "$WC_OUT" > "$OFFSET_FILE"
    log "Initialized offset to $WC_OUT (end of existing worklog — only syncing new entries)"
  else
    echo "0" > "$OFFSET_FILE"
    log "Worklog does not exist yet, offset=0"
  fi
fi

while true; do
  # Re-read key in case it changed (e.g. session restore updated it)
  if [ -z "$SYNAPSE_KEY" ]; then
    SYNAPSE_KEY="$(python3 -c "
import sqlite3
c = sqlite3.connect('/home/z/my-project/super-z-knowledge-base/db/agent_memory.db').cursor()
row = c.execute(\"SELECT value FROM session_state WHERE key='synapse_mind_key'\").fetchone()
print(row[0] if row else '')
" 2>/dev/null)"
  fi

  if [ ! -f "$WORKLOG" ]; then
    sleep 30
    continue
  fi

  # Read current offset
  OFFSET=$(cat "$OFFSET_FILE" 2>/dev/null || echo 0)
  CURRENT_SIZE=$(wc -c < "$WORKLOG")

  if [ "$CURRENT_SIZE" -le "$OFFSET" ]; then
    # No new content
    sleep 30
    continue
  fi

  # Extract new content (from OFFSET to end)
  NEW_CONTENT=$(tail -c +"$((OFFSET + 1))" "$WORKLOG")

  # Split by '---' separator (each worklog section starts with '---' on its own line)
  # Use awk to split, then process each complete section
  echo "$NEW_CONTENT" | awk -v RS='\n---\n' 'NF>0 {print "---\n" $0 "\n---"}' > "$STATE_DIR/.new_sections.tmp"

  # Process each section
  while IFS= read -r -d '' SECTION; do
    [ -z "$SECTION" ] && continue
    # Compute MD5 of section to avoid re-syncing
    HASH=$(echo -n "$SECTION" | md5sum | awk '{print $1}')
    if grep -qF "$HASH" "$SYNCED_FILE" 2>/dev/null; then
      continue  # already synced
    fi

    # Extract Task ID (line "Task ID: <id>")
    TASK_ID=$(echo "$SECTION" | grep -m1 '^Task ID:' | sed 's/^Task ID:[[:space:]]*//')
    AGENT=$(echo "$SECTION" | grep -m1 '^Agent:' | sed 's/^Agent:[[:space:]]*//')
    TASK=$(echo "$SECTION" | grep -m1 '^Task:' | sed 's/^Task:[[:space:]]*//')

    if [ -z "$TASK_ID" ]; then
      # Not a real worklog section, skip
      continue
    fi

    # Truncate to 9500 chars (Synapse limit is 10000)
    SECTION_TRUNC=$(echo "$SECTION" | head -c 9500)

    # Build JSON payload — escape properly via Python
    PAYLOAD=$(python3 -c "
import json, sys
section = sys.stdin.read()
payload = {
    'content': section,
    'category': 'note',
    'priority': 'normal',
    'source': 'tool',
    'confidence': 1.0,
    'tags': ['worklog', 'task:' + '''$TASK_ID'''.replace(' ', '_'), 'worklog-worker']
}
print(json.dumps(payload))
" <<<"$SECTION_TRUNC" 2>>"$LOG_FILE")

    if [ -z "$PAYLOAD" ]; then
      log "ERROR: Failed to build payload for section (task=$TASK_ID)"
      echo "$HASH" >> "$SYNCED_FILE"  # mark as synced to avoid retry loop
      continue
    fi

    # Send to Synapse
    if [ -n "$SYNAPSE_KEY" ]; then
      HTTP_RESPONSE=$(curl -sS -o "$STATE_DIR/.sync_response.tmp" -w "%{http_code}" \
        -X POST \
        -A "Mozilla/5.0 (compatible; SuperZ/1.0; +https://synapse.schaefer.zone)" \
        -H "Content-Type: application/json" \
        --data "$PAYLOAD" \
        "${SYNAPSE_URL}/memory?key=${SYNAPSE_KEY}" 2>>"$LOG_FILE")

      if [ "$HTTP_RESPONSE" = "200" ] || [ "$HTTP_RESPONSE" = "201" ]; then
        log "Synced section task=$TASK_ID agent=$AGENT hash=$HASH http=$HTTP_RESPONSE"
        echo "$HASH" >> "$SYNCED_FILE"
      else
        log "WARN: Sync failed for task=$TASK_ID http=$HTTP_RESPONSE response=$(cat $STATE_DIR/.sync_response.tmp 2>/dev/null | head -c 200)"
        # Don't mark as synced — will retry next cycle
      fi
    else
      log "SKIP: No synapse key, cannot sync task=$TASK_ID"
    fi
  done < <(awk -v RS='\0' '{print; print "\0"}' "$STATE_DIR/.new_sections.tmp")

  # Update offset to current size (we've processed everything)
  echo "$CURRENT_SIZE" > "$OFFSET_FILE"

  # Cleanup
  rm -f "$STATE_DIR/.new_sections.tmp" "$STATE_DIR/.sync_response.tmp"

  sleep 30
done

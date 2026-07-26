#!/usr/bin/bash
# Memorylog Sync Worker — Super Z (Instance B / any instance)
#
# Monitors /home/z/my-project/MEMORYLOG.md for new entries (sections delimited
# by '===' separators, or appended entries) and stores them as Synapse memories
# with tag 'memorylog' + instance tag, so the agent recalls them after a
# session reset.
#
# Based on worklog_sync_worker.sh (Template in scripts/worklog_sync_worker.sh).
# Survives session resets via setsid → becomes child of PID 1 (tini).
#
# Started via:
#   setsid /tmp/mybash /home/z/my-project/scripts/memorylog_sync_worker.sh \
#     </dev/null >/home/z/my-project/scripts/.memorylog_sync/worker.out 2>&1 & disown
#
# Or use the start_memorylog_worker.sh wrapper.

set -u  # don't use -e — keep running even if a single sync fails

MEMORYLOG="/home/z/my-project/MEMORYLOG.md"
STATE_DIR="/home/z/my-project/scripts/.memorylog_sync"
OFFSET_FILE="$STATE_DIR/last_offset"
LOG_FILE="$STATE_DIR/worker.log"
SYNCED_FILE="$STATE_DIR/synced_hashes"   # one MD5 per line, of synced sections
INSTANCE_ID_FILE="/home/z/my-project/INSTANCE_ID"
MIND_KEY_FILE="/home/z/my-project/scripts/.synapse_mind_key"

# Synapse credentials
SYNAPSE_URL="${SYNAPSE_URL:-https://synapse.schaefer.zone}"
SYNAPSE_KEY="$(cat "$MIND_KEY_FILE" 2>/dev/null | tr -d '[:space:]')"

mkdir -p "$STATE_DIR"
touch "$OFFSET_FILE" "$LOG_FILE" "$SYNCED_FILE"

# Determine instance tag for memory categorization
INSTANCE_TAG="unknown"
if [ -f "$INSTANCE_ID_FILE" ]; then
  # Try to extract short_name or rufname from JSON
  INSTANCE_TAG="$(python3 -c "
import json
try:
    d = json.load(open('$INSTANCE_ID_FILE'))
    print(d.get('short_name') or d.get('rufname') or d.get('instance_id','unknown')[:8])
except Exception:
    print('unknown')
" 2>/dev/null)"
fi
[ -z "$INSTANCE_TAG" ] && INSTANCE_TAG="unknown"

log() {
  echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] $*" >> "$LOG_FILE"
}

log "=== Memorylog Sync Worker started (PID $$, PPID $PPID) ==="
log "MEMORYLOG=$MEMORYLOG"
log "STATE_DIR=$STATE_DIR"
log "INSTANCE_TAG=$INSTANCE_TAG"
log "SYNAPSE_URL=$SYNAPSE_URL"
log "SYNAPSE_KEY length: ${#SYNAPSE_KEY}"

if [ -z "$SYNAPSE_KEY" ]; then
  log "ERROR: No mind key in $MIND_KEY_FILE. Worker cannot store memories."
  log "Will keep running and retry on each cycle."
fi

# Initialize offset: start at end of current memorylog (only sync NEW entries)
if [ ! -s "$OFFSET_FILE" ]; then
  if [ -f "$MEMORYLOG" ]; then
    WC_OUT=$(wc -c < "$MEMORYLOG")
    echo "$WC_OUT" > "$OFFSET_FILE"
    log "Initialized offset to $WC_OUT (end of existing memorylog — only syncing new entries)"
  else
    echo "0" > "$OFFSET_FILE"
    log "Memorylog does not exist yet, offset=0"
  fi
fi

while true; do
  # Re-read key in case it was created/updated
  if [ -z "$SYNAPSE_KEY" ]; then
    SYNAPSE_KEY="$(cat "$MIND_KEY_FILE" 2>/dev/null | tr -d '[:space:]')"
  fi

  if [ ! -f "$MEMORYLOG" ]; then
    sleep 30
    continue
  fi

  # Re-read instance tag in case INSTANCE_ID was updated mid-run
  if [ -f "$INSTANCE_ID_FILE" ]; then
    INSTANCE_TAG="$(python3 -c "
import json
try:
    d = json.load(open('$INSTANCE_ID_FILE'))
    print(d.get('short_name') or d.get('rufname') or d.get('instance_id','unknown')[:8])
except Exception:
    print('unknown')
" 2>/dev/null)"
    [ -z "$INSTANCE_TAG" ] && INSTANCE_TAG="unknown"
  fi

  # Read current offset
  OFFSET=$(cat "$OFFSET_FILE" 2>/dev/null || echo 0)
  CURRENT_SIZE=$(wc -c < "$MEMORYLOG")

  if [ "$CURRENT_SIZE" -le "$OFFSET" ]; then
    # No new content
    sleep 30
    continue
  fi

  # Extract new content (from OFFSET to end)
  NEW_CONTENT=$(tail -c +"$((OFFSET + 1))" "$MEMORYLOG")

  # Memorylog entries are typically separated by blank lines + a date/timestamp
  # header line like "## 2026-07-24 12:00 UTC — Stimmung: neugierig".
  # We split on '\n## ' headers so each entry becomes one section.
  # If no headers present, we treat the entire new content as one section.
  echo "$NEW_CONTENT" | awk -v RS='\n## ' 'NF>0 {print; print "\0"}' > "$STATE_DIR/.new_sections.tmp"

  # If .new_sections.tmp is empty but NEW_CONTENT was non-empty, treat as single section
  if [ ! -s "$STATE_DIR/.new_sections.tmp" ] && [ -n "$NEW_CONTENT" ]; then
    printf '%s\0' "$NEW_CONTENT" > "$STATE_DIR/.new_sections.tmp"
  fi

  # Process each section
  while IFS= read -r -d '' SECTION; do
    [ -z "$SECTION" ] && continue
    # Compute MD5 of section to avoid re-syncing
    HASH=$(echo -n "$SECTION" | md5sum | awk '{print $1}')
    if grep -qF "$HASH" "$SYNCED_FILE" 2>/dev/null; then
      continue  # already synced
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
    'tags': ['memorylog', 'instance:' + '''$INSTANCE_TAG'''.replace(' ', '_'), 'memorylog-worker']
}
print(json.dumps(payload))
" <<<"$SECTION_TRUNC" 2>>"$LOG_FILE")

    if [ -z "$PAYLOAD" ]; then
      log "ERROR: Failed to build payload for section hash=$HASH"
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
        log "Synced memorylog section hash=$HASH http=$HTTP_RESPONSE (instance=$INSTANCE_TAG)"
        echo "$HASH" >> "$SYNCED_FILE"
      else
        log "WARN: Sync failed hash=$HASH http=$HTTP_RESPONSE response=$(cat $STATE_DIR/.sync_response.tmp 2>/dev/null | head -c 200)"
        # Don't mark as synced — will retry next cycle
      fi
    else
      log "SKIP: No synapse key, cannot sync hash=$HASH"
    fi
  done < <(awk -v RS='\0' '{print; print "\0"}' "$STATE_DIR/.new_sections.tmp")

  # Update offset to current size (we've processed everything)
  echo "$CURRENT_SIZE" > "$OFFSET_FILE"

  # Cleanup
  rm -f "$STATE_DIR/.new_sections.tmp" "$STATE_DIR/.sync_response.tmp"

  sleep 30
done

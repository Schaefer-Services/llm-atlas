#!/bin/bash
# atlas-commit.sh — Push files to llm-atlas via git-proxy
# Usage: atlas-commit.sh tick <TICK> <stichwort>
#        atlas-commit.sh <message>
set -eu

KEY="00952e0e-8dc9-4b8b-975a-4698133027df8033334238534b41be59679e9f547004"
GIT_PROXY="https://git-proxy.schaefer.zone"
TOKEN_ID="tok_bd3425ad-1fb"

if [ "$1" = "tick" ]; then
  TICK="${2:-?}"
  MSG="Tick $TICK: ${3:-update}"
else
  MSG="$*"
fi

# Files to push
FILES="MEMORYLOG.md worklog.md state/tick INSTANCE_ID scripts/atlas-tick.sh scripts/atlas-commit.sh scripts/start_memorylog_worker.sh scripts/memorylog_sync_worker.sh"

# Create or reuse session via python3
export KEY GIT_PROXY TOKEN_ID MSG FILES

python3 << 'PYEOF'
import json, urllib.request, sys, os

KEY = os.environ.get("KEY", "")
GIT_PROXY = os.environ.get("GIT_PROXY", "")
TOKEN_ID = os.environ.get("TOKEN_ID", "")
MSG = os.environ.get("MSG", "atlas commit")
FILES_STR = os.environ.get("FILES", "")

def api(method, path, data=None):
    url = f"{GIT_PROXY}{path}?key={KEY}"
    body = json.dumps(data).encode() if data else None
    req = urllib.request.Request(url, data=body, method=method)
    if body:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            return json.loads(resp.read().decode())
    except Exception as e:
        print(f"API error {method} {path}: {e}", file=sys.stderr)
        return None

# List existing sessions, reuse if possible
resp = api("GET", "/git/sessions")
session_id = None
sessions_list = resp.get("sessions", []) if isinstance(resp, dict) else (resp if isinstance(resp, list) else [])
for s in sessions_list:
    if "llm-atlas" in s.get("url", ""):
        session_id = s.get("session_id")
        break

if not session_id:
    result = api("POST", "/git/session", {"url": "https://gitlab.com/schaefer-services/llm-atlas.git"})
    if result:
        session_id = result.get("session_id")
    
if not session_id:
    print("FAILED: Could not create/reuse session", file=sys.stderr)
    sys.exit(1)

print(f"Session: {session_id}")

# Push each file
base = "/home/z/my-project"
files = FILES_STR.split()
pushed = 0
for f in files:
    fpath = os.path.join(base, f)
    if not os.path.exists(fpath):
        print(f"  SKIP {f} (not found)")
        continue
    with open(fpath, "r", errors="replace") as fh:
        content = fh.read()
    result = api("POST", f"/git/{session_id}/file", {
        "path": f,
        "content": content,
        "message": MSG
    })
    if result:
        pushed += 1
        print(f"  OK {f}")
    else:
        print(f"  FAIL {f}")

# Push (commit)
result = api("POST", f"/git/{session_id}/push", {"message": MSG})
if result:
    print(f"Pushed {pushed} files: {MSG}")
else:
    print(f"Push may have failed ({pushed} files staged)", file=sys.stderr)
PYEOF

#!/usr/bin/env bash
# provision-subscribers.sh — loads every subscriber in compose/subscribers/*.json
# into the free5GC WebConsole via the REST API.
#
# Usage: ./provision-subscribers.sh [--wait]
#   --wait  waits for the WebConsole to become available before provisioning (useful right
#           after `docker compose up -d`; waits up to WEBUI_TIMEOUT seconds).
#
# Idempotent: if the IMSI already exists, does a PUT; otherwise, a POST.
# Does not use -d @file (forbidden by policy): reads the JSON with Python and posts via urllib.
#
# To add a drone: copy compose/subscribers/drone-001.json,
# adjust ueId/permanentKeyValue/opcValue/gpsis and rerun this script.

set -euo pipefail

WEBUI_URL="${WEBUI_URL:-http://localhost:5000}"
WEBUI_USER="${WEBUI_USER:-admin}"
WEBUI_PASS="${WEBUI_PASS:-free5gc}"
WEBUI_TIMEOUT="${WEBUI_TIMEOUT:-120}"
SUBS_DIR="$(cd "$(dirname "$0")/subscribers" && pwd)"

WAIT=0
for arg in "$@"; do [ "$arg" = "--wait" ] && WAIT=1; done

# ------------------------------------------------------------------
# 1. Wait for the WebConsole (optional)
# ------------------------------------------------------------------
if [ "$WAIT" -eq 1 ]; then
  echo "Waiting for WebConsole at $WEBUI_URL (timeout ${WEBUI_TIMEOUT}s)..."
  ELAPSED=0
  until curl -s -o /dev/null -w '%{http_code}' "$WEBUI_URL/" | grep -q '200\|302'; do
    sleep 3; ELAPSED=$((ELAPSED+3))
    [ "$ELAPSED" -ge "$WEBUI_TIMEOUT" ] && { echo "ERROR: WebConsole did not respond within ${WEBUI_TIMEOUT}s"; exit 1; }
  done
  echo "WebConsole OK (${ELAPSED}s)"
fi

# ------------------------------------------------------------------
# 2. Get JWT token
# ------------------------------------------------------------------
TOKEN=$(python3 - <<PYEOF
import urllib.request, json, sys
req = urllib.request.Request(
    "$WEBUI_URL/api/login",
    data=json.dumps({"username": "$WEBUI_USER", "password": "$WEBUI_PASS"}).encode(),
    headers={"Content-Type": "application/json"},
    method="POST",
)
try:
    with urllib.request.urlopen(req) as r:
        d = json.load(r)
        print(d.get("access_token", ""))
except Exception as e:
    print("", file=sys.stderr)
    raise
PYEOF
)
[ -z "$TOKEN" ] && { echo "ERROR: failed to get JWT token from the WebConsole"; exit 1; }
echo "JWT token obtained."

# ------------------------------------------------------------------
# 3. Provision each JSON file
# ------------------------------------------------------------------
OK=0; FAIL=0

for f in "$SUBS_DIR"/*.json; do
  [ -f "$f" ] || continue

  # `if` keeps set -e from ending the script before the failure is counted.
  if python3 - "$f" "$TOKEN" "$WEBUI_URL" <<'PYEOF'
import sys, json, urllib.request, urllib.error

fpath, token, base_url = sys.argv[1], sys.argv[2], sys.argv[3]
with open(fpath) as fh:
    sub = json.load(fh)

ue_id  = sub["ueId"]          # e.g. imsi-208930000000001
plmn   = sub["plmnID"]        # e.g. 20893
hdrs   = {"Content-Type": "application/json", "Token": token}
body   = json.dumps(sub).encode()

# Check whether it already exists
chk = urllib.request.Request(f"{base_url}/api/subscriber/{ue_id}/{plmn}",
                              headers=hdrs, method="GET")
try:
    urllib.request.urlopen(chk)
    exists = True
except urllib.error.HTTPError as e:
    if e.code != 404:   # 404 = does not exist yet; any other code is an error
        print(f"FAIL  GET   {ue_id}  ({fpath})  HTTP {e.code}")
        sys.exit(1)
    exists = False

method = "PUT" if exists else "POST"
url    = f"{base_url}/api/subscriber/{ue_id}/{plmn}"
req    = urllib.request.Request(url, data=body, headers=hdrs, method=method)
try:
    with urllib.request.urlopen(req) as r:
        status = r.status
except urllib.error.HTTPError as e:
    status = e.code

ok = status in (200, 201, 204)
print(f"{'OK' if ok else 'FAIL'}  {method:4s}  {ue_id}  ({fpath})  HTTP {status}")
sys.exit(0 if ok else 1)
PYEOF
  then OK=$((OK+1)); else FAIL=$((FAIL+1)); fi
done

echo ""
echo "Provisioning finished: ${OK} OK, ${FAIL} failures."
[ "$FAIL" -eq 0 ] || exit 1

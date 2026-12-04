#!/usr/bin/env bash
# down.sh — mirror of up.sh: saves the run logs and removes containers and networks.
#
# Usage: ./compose/down.sh            # saves logs, removes containers and networks (the MongoDB volume stays)
#        ./compose/down.sh --purge    # same, and deletes the MongoDB volume (needs reprovisioning: up.sh does it)
#        RUN_NAME=exp01 ./compose/down.sh   # log folder name (default: host date/time)
#
# Logs in results/<RUN_NAME>/: logs.txt (all services, timestamped), ps.txt, images.txt.
# `docker compose down` deletes the container logs, so they are saved first.

set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

PURGE=0
case "${1:-}" in
  "")      ;;
  --purge) PURGE=1 ;;
  *)       echo "usage: $0 [--purge]"; exit 2 ;;
esac

RUN_NAME="${RUN_NAME:-$(date +%Y%m%d-%H%M%S)}"
OUT="$C2_ROOT/results/$RUN_NAME"

if [ -n "$(dc ps -a -q 2>/dev/null)" ]; then
  mkdir -p "$OUT"
  dc logs --no-color --timestamps >"$OUT/logs.txt" 2>&1 || true
  dc ps -a >"$OUT/ps.txt" 2>&1 || true
  dc images >"$OUT/images.txt" 2>&1 || true
  echo "Logs saved to $OUT ($(wc -l <"$OUT/logs.txt") lines)"
else
  echo "No testbed container; nothing to save."
fi

ARGS=(--remove-orphans)
if [ "$PURGE" -eq 1 ]; then
  ARGS+=(--volumes)
  echo "--purge: the MongoDB volume will be deleted (reprovision with up.sh)."
fi
dc down "${ARGS[@]}"

# The free5GC NRF regenerates cert/nrf.pem inside the submodule at every start (the only file it
# touches there). Restore it so that `git -C third_party/free5gc-compose status --short` is empty
# between runs; the testbed does not depend on the regenerated copy (logbook, 2026-12-04).
git -C "$F5GC" checkout -- cert/nrf.pem 2>/dev/null || true
LEFT_SUB=$(git -C "$F5GC" status --short 2>/dev/null || true)
[ -z "$LEFT_SUB" ] || echo "WARNING: local changes inside the submodule: $LEFT_SUB"

LEFT=$(docker ps -a --format '{{.Names}}' | grep -x -E 'ue|drone|gcs|cell|upf|amf|smf|ueransim' || true)
[ -z "$LEFT" ] && echo "OK: no testbed container left." || { echo "WARNING, left over: $LEFT"; exit 1; }

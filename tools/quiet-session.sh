#!/usr/bin/env bash
# quiet-session.sh — measurement session meant to run ALONE on the host (no browser, no agent UI).
#
# 1. CPU-isolation test: step test (tools/m3-step.sh via m3-repeat.sh), interleaved in the same boot:
#    off, on, off, on, ...  (on = C2_CPUSET pins gNB, cell, UE, drone, GCS and UPF to $CORES).
# 2. CPU power mode: tools/perf-ab.sh, blocks A, B, A, B, ... in the same session.
# 3. Aggregates each condition with tools/m3-aggregate.py.
# Decision rule (fixed before running): if "not explained" + "probable: host load" per run fall with
# pinning, pinning becomes the default.
#
# Start it from a plain terminal, close everything else, and leave the machine alone:
#   nohup tools/quiet-session.sh 3 8-11 > results/quiet-session.log 2>&1 &
# Usage: tools/quiet-session.sh [pairs] [cores]     (default: 3 pairs, cores 8-11)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAIRS="${1:-3}"
CORES="${2:-8-11}"
DAY="$(date +%Y-%m-%d)"
"$ROOT/tools/run-meta.sh" --check-ac

echo "### $(date -Is) isolation test: $PAIRS pairs, cores $CORES"
for k in $(seq 1 "$PAIRS"); do
  C2_CPUSET='' "$ROOT/tools/m3-repeat.sh" "$k" "$k" "iso_${DAY}_off" || true
  C2_CPUSET="$CORES" "$ROOT/tools/m3-repeat.sh" "$k" "$k" "iso_${DAY}_on" || true
done

echo "### $(date -Is) power-mode blocks"
"$ROOT/compose/up.sh" >/dev/null 2>&1
for _ in $(seq 1 120); do docker logs drone 2>&1 | grep -q "Startup script returned successfully" && break; sleep 1; done
sleep 10
"$ROOT/tools/perf-ab.sh" "perf_ab_blocks_${DAY}" "$PAIRS" 200 || true
RUN_NAME="perf_ab_blocks_${DAY}_down" "$ROOT/compose/down.sh" >/dev/null 2>&1 || true

echo "### $(date -Is) aggregates"
cd "$ROOT/results"
for c in off on; do
  mapfile -t runs < <(ls -d "iso_${DAY}_${c}"_[0-9]* 2>/dev/null)
  if [ "${#runs[@]}" -gt 0 ]; then
    python3 -W ignore "$ROOT/tools/m3-aggregate.py" "${runs[@]}" || true
  fi
done
echo "### $(date -Is) done"

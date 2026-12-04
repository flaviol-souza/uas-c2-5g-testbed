#!/usr/bin/env bash
# perf-ab.sh — measures the 100 B baseline under the two CPU power conditions, in INTERLEAVED BLOCKS.
#   A: perf-mode restored (as the host was)      B: host/perf-mode.sh set
# Order: A B A B ... (N pairs, default 3), all in the same boot. Never all the A runs followed by all the B runs:
# the variation between runs (~0.1 ms at p50) is larger than several of the effects to measure (logbook, 2026-12-04).
# Each measurement: loopback calibration + probe over 5G, 25 Hz x DUR s (self-checked).
# The original state is ALWAYS restored at the end (trap), even on error.
# Requires the stack up (compose/up.sh). Changes the host /sys through a privileged container.
#
# Usage: tools/perf-ab.sh [run] [pairs] [duration_s]      (default: perf_ab_<date>, 3, 200)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:-perf_ab_$(date +%Y-%m-%d)}"
PAIRS="${2:-3}"
DUR="${3:-200}"
OUT="$ROOT/results/$RUN"
mkdir -p "$OUT"
"$ROOT/tools/run-meta.sh" --check-ac   # rule: always measure on AC power

C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
DRONE_IP=$(docker exec ue ip -4 -o addr show "$C2_IF" | awk '{print $4}' | cut -d/ -f1)
[ -n "$DRONE_IP" ] || { echo "C2 session not found"; exit 1; }

RESTORE=0
cleanup() { [ "$RESTORE" -eq 1 ] && "$ROOT/host/perf-mode.sh" restore || true; }
trap cleanup EXIT

docker exec drone pgrep -f "c2probe.py server" >/dev/null || docker exec -d drone python3 /tools/c2probe.py server
docker exec gcs pgrep -f "c2probe.py server --port 14998" >/dev/null || docker exec -d gcs python3 /tools/c2probe.py server --port 14998
sleep 1

measure() { # label (e.g. A_1)
  local c="$1"
  "$ROOT/tools/run-meta.sh" > "$OUT/meta_$c.txt"
  {
    echo "== $c: loopback (instrument noise)"
    docker exec gcs python3 /tools/c2probe.py client --dst 127.0.0.1 --port 14998 --rate 25 --size 100 \
      --duration "$DUR" --out "/results/$RUN/calib_$c.csv"
    echo "== $c: 5G, 100 B"
    docker exec gcs python3 /tools/c2probe.py client --dst "$DRONE_IP" --rate 25 --size 100 \
      --duration "$DUR" --out "/results/$RUN/probe_$c.csv"
    "$ROOT/tools/run-meta.sh" --thermal > "$OUT/meta_fim_$c.txt"
    echo "== real-time factor: $(docker exec drone bash -c 'timeout 5 gz topic -e -n 1 -t /stats 2>&1 | grep real_time_factor' || echo n/a)"
  } 2>&1 | tee "$OUT/summary_$c.txt"
}

for k in $(seq 1 "$PAIRS"); do
  if [ "$RESTORE" -eq 1 ]; then "$ROOT/host/perf-mode.sh" restore; RESTORE=0; fi
  measure "A_$k"
  RESTORE=1
  "$ROOT/host/perf-mode.sh" set
  measure "B_$k"
done
"$ROOT/host/perf-mode.sh" restore
RESTORE=0

echo; echo "=== Probe RTT over 5G, per block (A = as it was, B = performance) ==="
for k in $(seq 1 "$PAIRS"); do
  for c in "A_$k" "B_$k"; do
    printf '%-4s ' "$c"; grep -E "^RTT" "$OUT/summary_$c.txt" | tail -1
  done
done
"$ROOT/tools/hash-results.sh" "$RUN"

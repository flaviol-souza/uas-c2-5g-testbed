#!/usr/bin/env bash
# quiet-session.sh — measurement session meant to run ALONE on the host (no browser, no agent UI).
#
# 1. CPU-isolation test: step test (tools/m3-step.sh via m3-repeat.sh), interleaved in the same boot:
#    off, on, off, on, ...  on = two CPU sets: C2_CPUSET_NET (gNB, cell, UE, UPF, GCS) and
#    C2_CPUSET_SIM (drone: PX4 + Gazebo), whole physical cores each (see compose/cpuset.override.yaml).
# 2. CPU power mode: tools/perf-ab.sh, blocks A, B, A, B, ... in the same session.
# 3. Aggregates (invalid runs are excluded and listed by tools/m3-aggregate.py) and the pinning verdict
#    (tools/isolation-verdict.py: decision rule fixed before running, see its docstring).
# A failed run does not stop the session, but its exit code is logged and invalid runs never enter a
# statistic or the verdict.
#
# Start it from a plain terminal, close everything else, and leave the machine alone:
#   nohup tools/quiet-session.sh 3 4,5,10,11 2,3,8,9 > results/quiet-session.log 2>&1 &
# Usage: tools/quiet-session.sh [pairs] [net_cpus] [sim_cpus]   (default: 3, 4,5,10,11, 2,3,8,9)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAIRS="${1:-3}"
NET="${2:-4,5,10,11}"
SIM="${3:-2,3,8,9}"
DAY="$(date +%Y-%m-%d)"
"$ROOT/tools/run-meta.sh" --check-ac
# Refuse bad CPU sets BEFORE starting (overlap, missing CPU, physical core split between the sets):
# otherwise every pinned run would fail and the session would end INCONCLUSIVE after an hour.
C2_CPUSET_NET="$NET" C2_CPUSET_SIM="$SIM" bash -c "source '$ROOT/compose/env.sh'" \
  || { echo "### invalid CPU sets (net=$NET sim=$SIM); nothing was run"; exit 1; }
LSCPU="quiet-session_${DAY}_lscpu.txt"
lscpu -e > "$ROOT/results/$LSCPU"

log_rc() { echo "### $(date -Is) $1: rc=$2"; }

echo "### $(date -Is) isolation test: $PAIRS pairs, net cpus $NET, sim cpus $SIM"
for k in $(seq 1 "$PAIRS"); do
  rc=0; C2_CPUSET_NET='' C2_CPUSET_SIM='' "$ROOT/tools/m3-repeat.sh" "$k" "$k" "iso_${DAY}_off" || rc=$?
  log_rc "iso_${DAY}_off_$k" "$rc"
  rc=0; C2_CPUSET_NET="$NET" C2_CPUSET_SIM="$SIM" "$ROOT/tools/m3-repeat.sh" "$k" "$k" "iso_${DAY}_on" || rc=$?
  log_rc "iso_${DAY}_on_$k" "$rc"
done

echo "### $(date -Is) power-mode blocks"
"$ROOT/compose/up.sh" >/dev/null 2>&1
for _ in $(seq 1 120); do docker logs drone 2>&1 | grep -q "Startup script returned successfully" && break; sleep 1; done
sleep 10
rc=0; "$ROOT/tools/perf-ab.sh" "perf_ab_blocks_${DAY}" "$PAIRS" 200 || rc=$?
log_rc "perf_ab_blocks_${DAY}" "$rc"
RUN_NAME="perf_ab_blocks_${DAY}_down" "$ROOT/compose/down.sh" >/dev/null 2>&1 || true

echo "### $(date -Is) aggregates"
cd "$ROOT/results"
for c in off on; do
  mapfile -t runs < <(ls -d "iso_${DAY}_${c}"_[0-9]* 2>/dev/null)
  if [ "${#runs[@]}" -gt 0 ]; then
    python3 -W ignore "$ROOT/tools/m3-aggregate.py" "${runs[@]}" || true
  fi
done
echo "### $(date -Is) pinning verdict"
rc=0; python3 "$ROOT/tools/isolation-verdict.py" "$ROOT/results" "iso_${DAY}_off" "iso_${DAY}_on" \
  | tee "iso_${DAY}_verdict.txt" || rc=$?
log_rc "verdict" "$rc"

# Small outputs that the logbook and the paper cite go to git (data/manifests/); raw data stay in results/.
MAN="$ROOT/data/manifests"
for f in "iso_${DAY}_off_aggregate.md" "iso_${DAY}_on_aggregate.md" "iso_${DAY}_verdict.txt" "$LSCPU"; do
  if [ -f "$f" ]; then cp "$f" "$MAN/" && echo "### copied $f to data/manifests/"; else echo "### missing $f"; fi
done
for r in iso_"${DAY}"_off_[0-9]* iso_"${DAY}"_on_[0-9]* "perf_ab_blocks_${DAY}"; do
  [ -d "$r" ] && "$ROOT/tools/hash-results.sh" "$r" >/dev/null && echo "### manifest for $r"
done
echo "### $(date -Is) done"

#!/usr/bin/env bash
# m3-repeat.sh <i_start> <i_end> [prefix] — repeats the M3 step test, one SESSION per run.
#
# Session = stack torn down with --purge and brought up again (new containers, networks, MongoDB, PDU sessions and
# PX4 process). A fresh host boot is a different thing: this script does not reboot the host.
# For runs in different boots, run it once per boot (the boot_id goes into the metadata).
#
# Usage: tools/m3-repeat.sh 1 5                 # creates results/m3_rep_<date>_1 .. _5
#      tools/m3-aggregate.py results/m3_rep_<data>_*
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
I0="${1:?usage: m3-repeat.sh <i_start> <i_end> [prefix]}"
I1="${2:?usage: m3-repeat.sh <i_start> <i_end> [prefix]}"
PFX="${3:-m3_rep_$(date +%Y-%m-%d)}"

"$ROOT/tools/run-meta.sh" --check-ac
for i in $(seq "$I0" "$I1"); do
  RUN="${PFX}_$i"
  echo "########## run $i ($RUN): new session"
  RUN_NAME="${RUN}_down_before" "$ROOT/compose/down.sh" --purge >/dev/null 2>&1 || true
  "$ROOT/compose/up.sh" >/dev/null 2>&1
  # wait for PX4 to come up (the probe server runs in the drone namespace)
  for _ in $(seq 1 120); do
    docker logs drone 2>&1 | grep -q "Startup script returned successfully" && break
    sleep 1
  done
  sleep 10
  mkdir -p "$ROOT/results/$RUN"
  echo "boot_id=$(cat /proc/sys/kernel/random/boot_id)" > "$ROOT/results/$RUN/session.txt"
  echo "session_index=$i" >> "$ROOT/results/$RUN/session.txt"
  RC=0
  "$ROOT/tools/m3-step.sh" "$RUN" || RC=$?
  echo "rc=$RC" >> "$ROOT/results/$RUN/session.txt"
  echo "run $i: rc=$RC"
done
RUN_NAME="${PFX}_down_final" "$ROOT/compose/down.sh" >/dev/null 2>&1 || true

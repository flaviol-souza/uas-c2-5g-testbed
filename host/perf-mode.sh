#!/usr/bin/env bash
# perf-mode.sh — CPU power mode for latency measurement (governor and C-states).
#
# Power-saving states (C-states) wake the CPU between packets and add tens of µs
# to the delay; when measuring delays of ~0.3 ms this matters. This script:
#   status   shows governor, driver, turbo, platform profile and C-states (read-only)
#   verify   exits 0 if governor = performance and the deep C-states are disabled
#   set      applies the performance governor and disables C-states with latency > C_STATE_MAX_LATENCY_US
#            (default 10 µs: keeps POLL and C1). Saves the previous state for `restore`.
#   restore  goes back to the state saved by `set`
#
# `set` and `restore` write to /sys through a privileged container (no sudo; the same
# path as host/load-modules.sh, with the same security caveat as in VERSIONS.md).
# The change lasts until reboot. It is NOT applied by default: see C2_PERF_MODE in compose/up.sh.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CPU=/sys/devices/system/cpu
MAXLAT="${C_STATE_MAX_LATENCY_US:-10}"
SAVED="$HERE/.perf-mode.saved"   # git-ignored

read_file() { cat "$1" 2>/dev/null || echo "n/a"; }

status() {
  local gov_summary idle_driver
  gov_summary=$(cat "$CPU"/cpu*/cpufreq/scaling_governor 2>/dev/null | sort | uniq -c | awk '{printf "%s x%s ", $2, $1}')
  idle_driver=$(read_file "$CPU/cpuidle/current_driver")
  echo "cpu_model=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//')"
  echo "scaling_driver=$(read_file "$CPU/cpu0/cpufreq/scaling_driver")"
  echo "governor=${gov_summary:-n/a}"
  echo "intel_pstate_status=$(read_file "$CPU/intel_pstate/status")"
  echo "no_turbo=$(read_file "$CPU/intel_pstate/no_turbo")"
  echo "platform_profile=$(read_file /sys/firmware/acpi/platform_profile)"
  echo "cpuidle_driver=$idle_driver cpuidle_governor=$(read_file "$CPU/cpuidle/current_governor")"
  local s
  for s in "$CPU"/cpu0/cpuidle/state*; do
    [ -d "$s" ] || continue
    echo "cstate_$(basename "$s")=$(read_file "$s/name") latency_us=$(read_file "$s/latency") disabled=$(read_file "$s/disable")"
  done
}

# Prints "path value" lines that implement performance mode.
plan_set() {
  local g d lat
  for g in "$CPU"/cpu*/cpufreq/scaling_governor; do
    [ -w "$g" ] || [ -f "$g" ] || continue
    echo "$g performance"
  done
  for d in "$CPU"/cpu*/cpuidle/state*; do
    [ -f "$d/latency" ] || continue
    lat=$(cat "$d/latency")
    if [ "$lat" -gt "$MAXLAT" ]; then echo "$d/disable 1"; fi
  done
}

# Prints "path value" lines with the CURRENT value of the same paths.
snapshot() {
  local p
  plan_set | while read -r p _; do echo "$p $(cat "$p")"; done
}

apply() { # reads "path value" from stdin
  docker run --rm -i --privileged "$HOST_TOOLS_IMAGE" \
    sh -c 'while read -r p v; do echo "$v" > "$p" || echo "failed: $p" >&2; done'
}

verify() {
  local bad=0 g d lat
  for g in "$CPU"/cpu*/cpufreq/scaling_governor; do
    [ -f "$g" ] || continue
    [ "$(cat "$g")" = "performance" ] || { bad=1; break; }
  done
  for d in "$CPU"/cpu*/cpuidle/state*; do
    [ -f "$d/latency" ] || continue
    lat=$(cat "$d/latency")
    if [ "$lat" -gt "$MAXLAT" ] && [ "$(cat "$d/disable")" != "1" ]; then bad=1; break; fi
  done
  return $bad
}

case "${1:-status}" in
  status) status ;;
  verify) verify && echo "perf-mode: OK (performance, C-states > ${MAXLAT} µs disabled)" \
                  || { echo "perf-mode: NOT applied"; exit 1; } ;;
  set|restore)
    command -v docker >/dev/null || { echo "docker not found"; exit 1; }
    # shellcheck source=common.sh
    source "$HERE/common.sh"
    ensure_host_tools_image
    if [ "$1" = "set" ]; then
      [ -f "$SAVED" ] || snapshot > "$SAVED"      # saves the original state only once
      plan_set | apply
      verify && echo "perf-mode: applied (original state in $SAVED)" || { echo "perf-mode: failed to apply"; exit 1; }
    else
      [ -f "$SAVED" ] || { echo "nothing to restore ($SAVED does not exist)"; exit 1; }
      apply < "$SAVED"
      rm -f "$SAVED"
      echo "perf-mode: original state restored"
    fi ;;
  *) echo "usage: $0 status|verify|set|restore"; exit 2 ;;
esac

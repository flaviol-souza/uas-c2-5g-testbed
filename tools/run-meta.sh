#!/usr/bin/env bash
# run-meta.sh — metadata that EVERY measurement run records.
#
#   tools/run-meta.sh            full metadata (record at the START of the run)
#   tools/run-meta.sh --thermal  only temperature and actual frequency (record at the END and compare)
#   tools/run-meta.sh --check-ac exits 1 if the laptop is on BATTERY (rule: always measure on AC power)
#
# On a laptop, AC/battery and thermal throttling change the result as much as the C-states.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PS=/sys/class/power_supply

# "online" | "battery" | "n/a"  (no registered Mains-type source = n/a)
ac_state() {
  local f any=0 online=0
  for f in "$PS"/*/type; do
    [ -f "$f" ] || continue
    if [ "$(cat "$f")" = "Mains" ]; then
      any=1
      [ "$(cat "$(dirname "$f")/online" 2>/dev/null || echo 0)" = "1" ] && online=1
    fi
  done
  if [ "$any" -eq 0 ]; then echo "n/a"; elif [ "$online" -eq 1 ]; then echo "online"; else echo "battery"; fi
}

thermal() {
  local z c n=0 sum=0 max=0 f
  for z in /sys/class/thermal/thermal_zone*; do
    [ -f "$z/temp" ] || continue
    echo "thermal_$(basename "$z")_$(cat "$z/type" 2>/dev/null || echo ?)_mC=$(cat "$z/temp")"
  done
  for c in /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq; do
    [ -f "$c" ] || continue
    f=$(cat "$c"); n=$((n + 1)); sum=$((sum + f)); [ "$f" -gt "$max" ] && max=$f
  done
  [ "$n" -gt 0 ] && echo "cpu_cur_freq_kHz mean=$((sum / n)) max=$max cpus=$n"
  echo "ac_power=$(ac_state)"
}

case "${1:-}" in
  --check-ac)
    s=$(ac_state)
    if [ "$s" = "battery" ]; then
      echo "ERROR: the laptop is on BATTERY. Plug it in: the firmware throttles the CPU and invalidates the measurement." >&2
      exit 1
    fi
    exit 0 ;;
  --thermal)
    echo "date=$(date -Is)"; thermal; exit 0 ;;
  "") ;;
  *) echo "usage: $0 [--thermal|--check-ac]" >&2; exit 2 ;;
esac

echo "date=$(date -Is)"
echo "uptime=$(uptime)"
echo "git_commit=$(git -C "$ROOT" rev-parse HEAD)"
echo "git_dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
echo "kernel=$(uname -r)"
for img in free5gc-compose-drone free5gc-compose-gcs; do
  echo "image_$img=$(docker image inspect -f '{{.Id}}' "$img" 2>/dev/null || echo n/a)"
done
echo "--- C2 telemetry profile (drone)"
docker exec drone cat /tmp/telemetry_profile.txt 2>/dev/null || echo "telemetry_profile=n/a (drone is down)"
echo "--- testbed containers (id, cpuset)"
echo "c2_cpuset_net=${C2_CPUSET_NET:-none} c2_cpuset_sim=${C2_CPUSET_SIM:-none}"
for c in $(docker ps -q --no-trunc --filter label=com.docker.compose.project=free5gc-compose 2>/dev/null); do
  echo "testbed_container=$c $(docker inspect -f '{{.Name}} cpuset={{.HostConfig.CpusetCpus}}' "$c")"
done
echo "--- power / thermal (start)"
thermal
echo "--- cpu power"
"$ROOT/host/perf-mode.sh" status
if "$ROOT/host/perf-mode.sh" verify >/dev/null 2>&1; then echo "perf_mode=applied"; else echo "perf_mode=not_applied"; fi

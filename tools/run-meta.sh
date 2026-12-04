#!/usr/bin/env bash
# run-meta.sh — metadados que TODA execução de medição grava.
#
#   tools/run-meta.sh            metadados completos (grave no INÍCIO da execução)
#   tools/run-meta.sh --thermal  só temperatura e frequência real (grave no FIM e compare)
#   tools/run-meta.sh --check-ac sai com 1 se o laptop estiver na BATERIA (regra: medir sempre na tomada)
#
# Num laptop, tomada/bateria e limitação térmica mudam o resultado tanto quanto os C-states.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PS=/sys/class/power_supply

# "online" | "battery" | "n/d"  (sem fonte do tipo Mains registrada = n/d)
ac_state() {
  local f any=0 online=0
  for f in "$PS"/*/type; do
    [ -f "$f" ] || continue
    if [ "$(cat "$f")" = "Mains" ]; then
      any=1
      [ "$(cat "$(dirname "$f")/online" 2>/dev/null || echo 0)" = "1" ] && online=1
    fi
  done
  if [ "$any" -eq 0 ]; then echo "n/d"; elif [ "$online" -eq 1 ]; then echo "online"; else echo "battery"; fi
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
      echo "ERRO: o laptop está na BATERIA. Ligue na tomada: o firmware limita a CPU e invalida a medição." >&2
      exit 1
    fi
    exit 0 ;;
  --thermal)
    echo "date=$(date -Is)"; thermal; exit 0 ;;
  "") ;;
  *) echo "uso: $0 [--thermal|--check-ac]" >&2; exit 2 ;;
esac

echo "date=$(date -Is)"
echo "uptime=$(uptime)"
echo "git_commit=$(git -C "$ROOT" rev-parse HEAD)"
echo "git_dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
echo "kernel=$(uname -r)"
for img in free5gc-compose-drone free5gc-compose-gcs; do
  echo "image_$img=$(docker image inspect -f '{{.Id}}' "$img" 2>/dev/null || echo n/d)"
done
echo "--- perfil de telemetria do C2 (drone)"
docker exec drone cat /tmp/telemetry_profile.txt 2>/dev/null || echo "telemetry_profile=n/d (drone fora do ar)"
echo "--- testbed containers (id, cpuset)"
echo "c2_cpuset=${C2_CPUSET:-none}"
for c in $(docker ps -q --no-trunc --filter label=com.docker.compose.project=free5gc-compose 2>/dev/null); do
  echo "testbed_container=$c $(docker inspect -f '{{.Name}} cpuset={{.HostConfig.CpusetCpus}}' "$c")"
done
echo "--- power / thermal (início)"
thermal
echo "--- cpu power"
"$ROOT/host/perf-mode.sh" status
if "$ROOT/host/perf-mode.sh" verify >/dev/null 2>&1; then echo "perf_mode=applied"; else echo "perf_mode=not_applied"; fi

#!/usr/bin/env bash
# perf-mode.sh — modo de energia da CPU para medir latência (governador e C-states).
#
# Estados de economia (C-states) acordam a CPU entre pacotes e somam dezenas de µs
# ao atraso; para medir atrasos de ~0,3 ms isso importa. Este script:
#   status   mostra governador, driver, turbo, perfil de plataforma e C-states (só leitura)
#   verify   sai com 0 se governador = performance e os C-states profundos estão desligados
#   set      aplica governador performance e desliga C-states com latência > C_STATE_MAX_LATENCY_US
#            (padrão 10 µs: mantém POLL e C1). Salva o estado anterior para `restore`.
#   restore  volta ao estado salvo por `set`
#
# `set` e `restore` escrevem em /sys por um contêiner privilegiado (sem sudo; o mesmo
# caminho de host/load-modules.sh, com a mesma ressalva de segurança do VERSIONS.md).
# A mudança vale até o reboot. NÃO é aplicada por padrão: ver C2_PERF_MODE em compose/up.sh.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CPU=/sys/devices/system/cpu
MAXLAT="${C_STATE_MAX_LATENCY_US:-10}"
SAVED="$HERE/.perf-mode.saved"   # git-ignored

read_file() { cat "$1" 2>/dev/null || echo "n/d"; }

status() {
  local gov_summary idle_driver
  gov_summary=$(cat "$CPU"/cpu*/cpufreq/scaling_governor 2>/dev/null | sort | uniq -c | awk '{printf "%s x%s ", $2, $1}')
  idle_driver=$(read_file "$CPU/cpuidle/current_driver")
  echo "cpu_model=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//')"
  echo "scaling_driver=$(read_file "$CPU/cpu0/cpufreq/scaling_driver")"
  echo "governor=${gov_summary:-n/d}"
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

# Imprime linhas "caminho valor" que realizam o modo performance.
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

# Imprime linhas "caminho valor" com o valor ATUAL dos mesmos caminhos.
snapshot() {
  local p
  plan_set | while read -r p _; do echo "$p $(cat "$p")"; done
}

apply() { # lê "caminho valor" do stdin
  docker run --rm -i --privileged "$HOST_TOOLS_IMAGE" \
    sh -c 'while read -r p v; do echo "$v" > "$p" || echo "falhou: $p" >&2; done'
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
  verify) verify && echo "perf-mode: OK (performance, C-states > ${MAXLAT} µs desligados)" \
                  || { echo "perf-mode: NÃO aplicado"; exit 1; } ;;
  set|restore)
    command -v docker >/dev/null || { echo "docker não encontrado"; exit 1; }
    # shellcheck source=common.sh
    source "$HERE/common.sh"
    ensure_host_tools_image
    if [ "$1" = "set" ]; then
      [ -f "$SAVED" ] || snapshot > "$SAVED"      # guarda o estado original uma única vez
      plan_set | apply
      verify && echo "perf-mode: aplicado (estado original em $SAVED)" || { echo "perf-mode: falhou ao aplicar"; exit 1; }
    else
      [ -f "$SAVED" ] || { echo "nada a restaurar ($SAVED não existe)"; exit 1; }
      apply < "$SAVED"
      rm -f "$SAVED"
      echo "perf-mode: estado original restaurado"
    fi ;;
  *) echo "uso: $0 status|verify|set|restore"; exit 2 ;;
esac

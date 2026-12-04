#!/usr/bin/env bash
# up.sh — sobe o núcleo free5GC (versões fixadas), provisiona assinantes e sobe UE + drone + GCS.
# Requer: submódulo third_party/free5gc-compose e gtp5g carregado (host/load-modules.sh).
# Fases: 1) núcleo + gNB; 2) provisionamento; 3) ue, drone, gcs.
# (o assinante precisa existir antes de o UE se registrar)
#
# Uso: ./compose/up.sh
# Só o núcleo, sem UE/drone/GCS: C2_CORE_ONLY=1 ./compose/up.sh
# Sem provisionar:              FREE5GC_SKIP_PROVISION=1 ./compose/up.sh
# Modo performance da CPU:      C2_PERF_MODE=1 ./compose/up.sh   (desfazer: host/perf-mode.sh restore)

set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

lsmod | grep '^gtp5g' >/dev/null || { echo "gtp5g não carregado: rode host/load-modules.sh antes"; exit 1; }
mkdir -p "$C2_ROOT/results"

# Modo de energia da CPU (opcional): C2_PERF_MODE=1 aplica governador performance e
# desliga C-states profundos (host/perf-mode.sh). Padrão: não altera o host.
if [ "${C2_PERF_MODE:-0}" = "1" ]; then "$C2_ROOT/host/perf-mode.sh" set; fi

# Fase 1: núcleo + gNB. Lista EXPLÍCITA: n3iwf, tngf, n3iwue (acesso não-3GPP) e nef
# não participam do experimento e só gastariam CPU durante as medições.
CORE_SERVICES="db free5gc-nrf free5gc-udr free5gc-udm free5gc-ausf free5gc-nssf free5gc-pcf free5gc-chf free5gc-amf free5gc-smf free5gc-upf free5gc-webui ueransim"
# shellcheck disable=SC2086
dc up -d $CORE_SERVICES

# Fase 2: assinantes. (A isenção de NAT pool->dn está no comando da UPF, no override.)
if [ "${FREE5GC_SKIP_PROVISION:-0}" != "1" ]; then
  echo "Provisionando assinantes..."
  "$C2_ROOT/compose/provision-subscribers.sh" --wait
fi

# Fase 3: UE, drone, GCS
if [ "${C2_CORE_ONLY:-0}" != "1" ]; then
  dc up -d --build cell ue drone gcs
fi
dc ps

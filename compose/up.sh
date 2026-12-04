#!/usr/bin/env bash
# up.sh — sobe o núcleo free5GC (versões fixadas), provisiona assinantes e sobe UE + drone + GCS.
# Requer: submódulo third_party/free5gc-compose e gtp5g carregado (host/load-modules.sh).
# Fases: 1) núcleo + gNB; 2) NAT da UPF e provisionamento; 3) ue, drone, gcs.
# (o assinante precisa existir antes de o UE se registrar)
#
# Uso: ./compose/up.sh
# Só o núcleo, sem UE/drone/GCS: C2_CORE_ONLY=1 ./compose/up.sh
# Sem provisionar:              FREE5GC_SKIP_PROVISION=1 ./compose/up.sh

set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

lsmod | grep '^gtp5g' >/dev/null || { echo "gtp5g não carregado: rode host/load-modules.sh antes"; exit 1; }
mkdir -p "$C2_ROOT/results"

# Fase 1: núcleo + gNB (sem ue/drone/gcs)
CORE_SERVICES=$(dc config --services | grep -v -x -E 'ue|drone|gcs')
# shellcheck disable=SC2086
dc up -d $CORE_SERVICES

# Fase 2: NAT e assinantes
# Sem NAT entre o pool dos UEs e a rede N6 (dn): a GCS enxerga o IP real do drone.
# (a UPF perde a regra a cada recriação; por isso fica aqui, idempotente)
for i in $(seq 1 30); do docker exec upf iptables -t nat -L POSTROUTING >/dev/null 2>&1 && break; sleep 1; done
docker exec upf iptables -t nat -C POSTROUTING -s 10.60.0.0/15 -d 10.100.201.0/24 -j ACCEPT 2>/dev/null \
  || docker exec upf iptables -t nat -I POSTROUTING -s 10.60.0.0/15 -d 10.100.201.0/24 -j ACCEPT

if [ "${FREE5GC_SKIP_PROVISION:-0}" != "1" ]; then
  echo "Provisionando assinantes..."
  "$C2_ROOT/compose/provision-subscribers.sh" --wait
fi

# Fase 3: UE, drone, GCS
if [ "${C2_CORE_ONLY:-0}" != "1" ]; then
  dc up -d --build ue drone gcs
fi
dc ps

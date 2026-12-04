#!/usr/bin/env bash
# up.sh — sobe o núcleo free5GC (versões fixadas), provisiona assinantes e sobe UE + drone + GCS.
# Requer: gtp5g carregado (host/load-modules.sh).
# Fases: 1) núcleo + gNB; 2) NAT da UPF e provisionamento; 3) ue, drone, gcs.
# (o assinante precisa existir antes de o UE se registrar)
#
# Uso: ./up.sh
# Só o núcleo, sem UE/drone/GCS: C2_CORE_ONLY=1 ./up.sh
# Sem provisionar:              FREE5GC_SKIP_PROVISION=1 ./up.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
COMPOSE_DIR="${FREE5GC_COMPOSE_DIR:-$HOME/workspace/ita/uas-c2-5g-testbed/free5gc-compose}"
export C2_TESTBED_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export GCS_IP="${GCS_IP:-10.100.201.18}"
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"

lsmod | grep '^gtp5g' >/dev/null || { echo "gtp5g não carregado: rode host/load-modules.sh antes"; exit 1; }

# Copia configs gerenciados pelo c2-testbed para o free5gc-compose
cp "$SCRIPT_DIR/docker-compose.override.yaml" "$COMPOSE_DIR/docker-compose.override.yaml"
cp "$SCRIPT_DIR/gnbcfg.yaml"                  "$COMPOSE_DIR/config/gnbcfg.yaml"
cp "$SCRIPT_DIR/uecfg.yaml"                   "$COMPOSE_DIR/config/uecfg.yaml"
mkdir -p "$C2_TESTBED_DIR/results"

cd "$COMPOSE_DIR"

# Fase 1: núcleo + gNB (sem ue/drone/gcs)
CORE_SERVICES=$(docker compose config --services | grep -v -x -E 'ue|drone|gcs')
# shellcheck disable=SC2086
docker compose up -d $CORE_SERVICES

# Fase 2: NAT e assinantes
# Sem NAT entre o pool dos UEs e a rede N6 (dn): a GCS enxerga o IP real do drone.
# (a UPF perde a regra a cada recriação; por isso fica aqui, idempotente)
for i in $(seq 1 30); do docker exec upf iptables -t nat -L POSTROUTING >/dev/null 2>&1 && break; sleep 1; done
docker exec upf iptables -t nat -C POSTROUTING -s 10.60.0.0/15 -d 10.100.201.0/24 -j ACCEPT 2>/dev/null \
  || docker exec upf iptables -t nat -I POSTROUTING -s 10.60.0.0/15 -d 10.100.201.0/24 -j ACCEPT

if [ "${FREE5GC_SKIP_PROVISION:-0}" != "1" ]; then
  echo "Provisionando assinantes..."
  "$SCRIPT_DIR/provision-subscribers.sh" --wait
fi

# Fase 3: UE, drone, GCS
if [ "${C2_CORE_ONLY:-0}" != "1" ]; then
  docker compose up -d --build ue drone gcs
fi
docker compose ps

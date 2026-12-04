#!/usr/bin/env bash
# up.sh — sobe o núcleo free5GC com versões fixadas e provisiona assinantes.
# Requer: gtp5g carregado (host/load-modules.sh).
# O override (docker-compose.override.yaml) separa o UE do gNB.
#
# Uso: ./up.sh
# Para subir sem provisionar: FREE5GC_SKIP_PROVISION=1 ./up.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
COMPOSE_DIR="${FREE5GC_COMPOSE_DIR:-$HOME/workspace/ita/uas-c2-5g-testbed/free5gc-compose}"
export C2_TESTBED_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export GCS_IP="${GCS_IP:-10.100.200.18}"
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"

lsmod | grep '^gtp5g' >/dev/null || { echo "gtp5g não carregado: rode host/load-modules.sh antes"; exit 1; }

# Copia configs gerenciados pelo c2-testbed para o free5gc-compose
cp "$SCRIPT_DIR/docker-compose.override.yaml" "$COMPOSE_DIR/docker-compose.override.yaml"
cp "$SCRIPT_DIR/gnbcfg.yaml"                  "$COMPOSE_DIR/config/gnbcfg.yaml"

cd "$COMPOSE_DIR"
docker compose up -d --build

# Sem NAT entre o pool dos UEs e a rede da GCS: a GCS enxerga o IP real do drone.
# (a UPF perde a regra a cada recriação; por isso fica aqui, idempotente)
for i in $(seq 1 30); do docker exec upf iptables -t nat -L POSTROUTING >/dev/null 2>&1 && break; sleep 1; done
docker exec upf iptables -t nat -C POSTROUTING -s 10.60.0.0/15 -d 10.100.200.0/24 -j ACCEPT 2>/dev/null \
  || docker exec upf iptables -t nat -I POSTROUTING -s 10.60.0.0/15 -d 10.100.200.0/24 -j ACCEPT
docker compose ps

if [ "${FREE5GC_SKIP_PROVISION:-0}" != "1" ]; then
  echo ""
  echo "Provisionando assinantes..."
  "$SCRIPT_DIR/provision-subscribers.sh" --wait
fi

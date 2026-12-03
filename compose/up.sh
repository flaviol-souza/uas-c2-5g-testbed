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
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"

lsmod | grep -q '^gtp5g' || { echo "gtp5g não carregado: rode host/load-modules.sh antes"; exit 1; }

# Copia configs gerenciados pelo c2-testbed para o free5gc-compose
cp "$SCRIPT_DIR/docker-compose.override.yaml" "$COMPOSE_DIR/docker-compose.override.yaml"
cp "$SCRIPT_DIR/gnbcfg.yaml"                  "$COMPOSE_DIR/config/gnbcfg.yaml"

cd "$COMPOSE_DIR"
docker compose up -d
docker compose ps

if [ "${FREE5GC_SKIP_PROVISION:-0}" != "1" ]; then
  echo ""
  echo "Provisionando assinantes..."
  "$SCRIPT_DIR/provision-subscribers.sh" --wait
fi

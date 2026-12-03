#!/usr/bin/env bash
# up.sh — sobe o núcleo free5GC (Etapa 1) com versões fixadas.
# Requer: gtp5g carregado (host/load-modules.sh).
# O override (docker-compose.override.yaml) separa o UE do gNB.
set -euo pipefail

COMPOSE_DIR="${FREE5GC_COMPOSE_DIR:-$HOME/workspace/ita/uas-c2-5g-testbed/free5gc-compose}"
OVERRIDE_SRC="$(cd "$(dirname "$0")" && pwd)/docker-compose.override.yaml"
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"

lsmod | grep -q '^gtp5g' || { echo "gtp5g não carregado: rode host/load-modules.sh antes"; exit 1; }

# Copia o override para o diretório do compose
cp "$OVERRIDE_SRC" "$COMPOSE_DIR/docker-compose.override.yaml"
# Copia o gnbcfg com linkIp corrigido
cp "$(dirname "$0")/gnbcfg.yaml" "$COMPOSE_DIR/config/gnbcfg.yaml"

cd "$COMPOSE_DIR"
docker compose up -d
docker compose ps

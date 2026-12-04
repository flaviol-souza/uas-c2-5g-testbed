#!/usr/bin/env bash
# down.sh — desliga e REMOVE todos os contêineres e redes do testbed.
# Volumes (MongoDB, com os assinantes) são mantidos, salvo com --volumes.
# Os assinantes são recriados por provision-subscribers.sh, então --volumes é seguro.
#
# Uso: ./down.sh            # remove contêineres e redes
#      ./down.sh --volumes  # remove também o volume do MongoDB

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
COMPOSE_DIR="${FREE5GC_COMPOSE_DIR:-$HOME/workspace/ita/uas-c2-5g-testbed/free5gc-compose}"
export C2_TESTBED_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"

cd "$COMPOSE_DIR"
ARGS=(--remove-orphans)
[ "${1:-}" = "--volumes" ] && ARGS+=(--volumes)
docker compose down "${ARGS[@]}"

echo "Contêineres restantes do testbed (deve estar vazio):"
docker ps -a --format '{{.Names}}' | grep -x -E 'ue|drone|gcs|upf|amf|smf|ueransim' || true

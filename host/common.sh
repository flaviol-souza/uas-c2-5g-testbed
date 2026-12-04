#!/usr/bin/env bash
# common.sh — carregado (source) pelos scripts de host/.
# Garante a imagem local c2-host-tools:1 (ver host/Dockerfile). Só a primeira
# construção precisa de rede.

HOST_TOOLS_IMAGE="c2-host-tools:1"

ensure_host_tools_image() {
  if ! docker image inspect "$HOST_TOOLS_IMAGE" >/dev/null 2>&1; then
    echo "Construindo $HOST_TOOLS_IMAGE (uma vez; precisa de rede)..."
    docker build -q -t "$HOST_TOOLS_IMAGE" -f "$(dirname "${BASH_SOURCE[0]}")/Dockerfile" \
      "$(dirname "${BASH_SOURCE[0]}")" >/dev/null
  fi
}

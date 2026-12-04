#!/usr/bin/env bash
# common.sh — sourced by the host/ scripts.
# Ensures the local image c2-host-tools:1 (see host/Dockerfile). Only the first
# build needs network access.

HOST_TOOLS_IMAGE="c2-host-tools:1"

ensure_host_tools_image() {
  if ! docker image inspect "$HOST_TOOLS_IMAGE" >/dev/null 2>&1; then
    echo "Building $HOST_TOOLS_IMAGE (once; needs network)..."
    docker build -q -t "$HOST_TOOLS_IMAGE" -f "$(dirname "${BASH_SOURCE[0]}")/Dockerfile" \
      "$(dirname "${BASH_SOURCE[0]}")" >/dev/null
  fi
}

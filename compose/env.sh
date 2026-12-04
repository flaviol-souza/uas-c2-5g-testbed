#!/usr/bin/env bash
# env.sh — common paths and variables; sourced by up.sh, down.sh and check.sh.
# Everything is relative to the repository root: nothing depends on where the repository was cloned.
#
# free5gc-compose is a submodule (third_party/free5gc-compose) and is NEVER edited:
# this repository's override (compose/docker-compose.override.yaml) overrides
# what it needs, including gnbcfg.yaml and uecfg.yaml.

C2_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
F5GC="${FREE5GC_COMPOSE_DIR:-$C2_ROOT/third_party/free5gc-compose}"

[ -f "$F5GC/docker-compose.yaml" ] || {
  echo "free5gc-compose missing at $F5GC. Run: git submodule update --init --recursive" >&2
  exit 1
}

export C2_TESTBED_DIR="$C2_ROOT"
export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-free5gc-compose}"   # stable network/image names
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"
export GCS_IP="${GCS_IP:-10.100.201.18}"

# docker compose with the submodule base compose + this repository's override
export C2_CPUSET="${C2_CPUSET:-}"   # optional CPU pinning of the measurement containers (e.g. 8-11)

dc() {
  local files=(-f "$F5GC/docker-compose.yaml" -f "$C2_ROOT/compose/docker-compose.override.yaml")
  if [ -n "$C2_CPUSET" ]; then files+=(-f "$C2_ROOT/compose/cpuset.override.yaml"); fi
  docker compose --project-directory "$F5GC" "${files[@]}" "$@"
}

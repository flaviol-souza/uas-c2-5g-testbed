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

# Optional CPU pinning in two sets (see compose/cpuset.override.yaml); both or neither.
export C2_CPUSET_NET="${C2_CPUSET_NET:-}"   # gNB, cell, UE, UPF, GCS (lab host: 4,5,10,11)
export C2_CPUSET_SIM="${C2_CPUSET_SIM:-}"   # drone: PX4 + Gazebo (lab host: 2,3,8,9)
if [ -n "$C2_CPUSET_NET$C2_CPUSET_SIM" ] && { [ -z "$C2_CPUSET_NET" ] || [ -z "$C2_CPUSET_SIM" ]; }; then
  echo "set both C2_CPUSET_NET and C2_CPUSET_SIM, or neither" >&2
  exit 1
fi

# docker compose with the submodule base compose + this repository's override (+ optional cpuset)
dc() {
  local files=(-f "$F5GC/docker-compose.yaml" -f "$C2_ROOT/compose/docker-compose.override.yaml")
  if [ -n "$C2_CPUSET_NET" ]; then files+=(-f "$C2_ROOT/compose/cpuset.override.yaml"); fi
  docker compose --project-directory "$F5GC" "${files[@]}" "$@"
}

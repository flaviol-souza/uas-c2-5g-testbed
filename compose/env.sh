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

# Expand a cpuset list ("4,5,10-11") into one CPU number per line.
cpu_list_expand() {
  local part a b
  for part in ${1//,/ }; do
    if [[ $part == *-* ]]; then a=${part%-*}; b=${part#*-}; seq "$a" "$b"; else echo "$part"; fi
  done
}
# Refuse sets that overlap, name a missing CPU, or split a physical core (SMT siblings) between them.
if [ -n "$C2_CPUSET_NET" ]; then
  _net=$(cpu_list_expand "$C2_CPUSET_NET" | sort -n -u); _sim=$(cpu_list_expand "$C2_CPUSET_SIM" | sort -n -u)
  _both=$(comm -12 <(echo "$_net" | sort) <(echo "$_sim" | sort) | tr '\n' ' ')
  [ -z "$_both" ] || { echo "C2_CPUSET_NET and C2_CPUSET_SIM overlap on CPU(s): $_both" >&2; exit 1; }
  for _c in $_net $_sim; do
    [ -d "/sys/devices/system/cpu/cpu$_c" ] || { echo "CPU $_c does not exist on this host" >&2; exit 1; }
  done
  for _c in $_net; do
    for _s in $(cpu_list_expand "$(cat "/sys/devices/system/cpu/cpu$_c/topology/thread_siblings_list")"); do
      if echo "$_sim" | grep -qx "$_s"; then
        echo "CPU $_c (net) and its SMT sibling $_s (sim) share a physical core; use whole cores per set" >&2; exit 1
      fi
    done
  done
fi

# docker compose with the submodule base compose + this repository's override (+ optional cpuset)
dc() {
  local files=(-f "$F5GC/docker-compose.yaml" -f "$C2_ROOT/compose/docker-compose.override.yaml")
  if [ -n "$C2_CPUSET_NET" ]; then files+=(-f "$C2_ROOT/compose/cpuset.override.yaml"); fi
  docker compose --project-directory "$F5GC" "${files[@]}" "$@"
}

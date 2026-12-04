#!/usr/bin/env bash
# up.sh — brings up the free5GC core (pinned versions), provisions subscribers and brings up UE + drone + GCS.
# Requires: submodule third_party/free5gc-compose and gtp5g loaded (host/load-modules.sh).
# Phases: 1) core + gNB; 2) provisioning; 3) ue, drone, gcs.
# (the subscriber must exist before the UE registers)
#
# Usage: ./compose/up.sh
# Core only, without UE/drone/GCS: C2_CORE_ONLY=1 ./compose/up.sh
# Without provisioning:            FREE5GC_SKIP_PROVISION=1 ./compose/up.sh
# CPU performance mode:            C2_PERF_MODE=1 ./compose/up.sh   (undo: host/perf-mode.sh restore)

set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

lsmod | grep '^gtp5g' >/dev/null || { echo "gtp5g not loaded: run host/load-modules.sh first"; exit 1; }
mkdir -p "$C2_ROOT/results"

# CPU power mode (optional): C2_PERF_MODE=1 applies the performance governor and
# disables deep C-states (host/perf-mode.sh). Default: does not change the host.
if [ "${C2_PERF_MODE:-0}" = "1" ]; then "$C2_ROOT/host/perf-mode.sh" set; fi

# Phase 1: core + gNB. EXPLICIT list: n3iwf, tngf, n3iwue (non-3GPP access) and nef
# do not take part in the experiment and would only spend CPU during measurements.
CORE_SERVICES="db free5gc-nrf free5gc-udr free5gc-udm free5gc-ausf free5gc-nssf free5gc-pcf free5gc-chf free5gc-amf free5gc-smf free5gc-upf free5gc-webui ueransim"
# shellcheck disable=SC2086
dc up -d $CORE_SERVICES

# Phase 2: subscribers. (The pool->dn NAT exemption is in the UPF command, in the override.)
if [ "${FREE5GC_SKIP_PROVISION:-0}" != "1" ]; then
  echo "Provisioning subscribers..."
  "$C2_ROOT/compose/provision-subscribers.sh" --wait
fi

# Phase 3: UE, drone, GCS
if [ "${C2_CORE_ONLY:-0}" != "1" ]; then
  dc up -d --build cell ue drone gcs
fi
dc ps

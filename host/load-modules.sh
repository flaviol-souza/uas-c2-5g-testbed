#!/usr/bin/env bash
# load-modules.sh — loads SCTP and gtp5g into the host kernel.
#
# Usage: ./load-modules.sh
#
# gtp5g is managed by DKMS (see host/dkms-register-gtp5g.sh): new kernels
# should get the module automatically. This script covers the cases where
# DKMS has not run yet (reboot without headers for the new kernel, for example) and
# ABORTS with a clear message if the available module was built for another
# kernel — otherwise the UPF would fail without an obvious message.

set -euo pipefail

KREL="$(uname -r)"
GTP5G_KO="/lib/modules/$KREL/updates/dkms/gtp5g.ko"

command -v docker >/dev/null || { echo "ERROR: docker not found."; exit 1; }
docker info >/dev/null 2>&1 || { echo "ERROR: no access to the Docker daemon."; exit 1; }
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
ensure_host_tools_image

# --- SCTP (in-tree module; always exists for the running kernel) ---
if lsmod | grep '^sctp' >/dev/null; then
  echo "sctp: already loaded"
else
  docker run --rm --privileged -v /lib/modules:/lib/modules "$HOST_TOOLS_IMAGE" modprobe sctp
  echo "sctp: $(lsmod | grep '^sctp' | awk '{print $1, $2}')"
fi

# --- tc modules used by the abstract radio (M3): ifb, htb, netem, u32, mirred, ingress ---
TC_MODULES="ifb sch_htb sch_netem cls_u32 act_mirred sch_ingress"
for m in $TC_MODULES; do
  if lsmod | grep "^$m " >/dev/null; then
    echo "$m: already loaded"
  else
    docker run --rm --privileged -v /lib/modules:/lib/modules "$HOST_TOOLS_IMAGE" modprobe "$m"
    echo "$m: loaded"
  fi
done

# --- gtp5g ---
if lsmod | grep '^gtp5g' >/dev/null; then
  echo "gtp5g: already loaded"
  exit 0
fi

if [ ! -f "$GTP5G_KO" ]; then
  echo "ERROR: $GTP5G_KO does not exist."
  echo "The running kernel ($KREL) does not have the DKMS gtp5g yet."
  echo "Probable cause: new kernel without headers, or DKMS did not register it."
  echo "Fix with: sudo apt install linux-headers-$KREL && sudo dkms install -m gtp5g -v 0.9.5 -k $KREL"
  echo "(or, without sudo: rerun host/dkms-register-gtp5g.sh after installing the headers)"
  exit 1
fi

VERMAGIC="$(modinfo -F vermagic "$GTP5G_KO" 2>/dev/null || echo 'unknown')"
if [ "${VERMAGIC%% *}" != "$KREL" ]; then
  echo "ERROR: module version does not match the running kernel."
  echo "  running kernel:       $KREL"
  echo "  gtp5g built for:      ${VERMAGIC%% *}"
  echo "The UPF would fail without an obvious message if it carried on."
  echo "Fix with: sudo apt install linux-headers-$KREL && sudo dkms install -m gtp5g -v 0.9.5 -k $KREL"
  exit 1
fi

docker run --rm --privileged -v /lib/modules:/lib/modules "$HOST_TOOLS_IMAGE" modprobe gtp5g

echo "gtp5g: $(lsmod | grep '^gtp5g' | awk '{print $1, $2}')"
echo "OK: SCTP and gtp5g loaded in kernel $KREL (DKMS module, vermagic $VERMAGIC)."

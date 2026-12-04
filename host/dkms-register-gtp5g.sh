#!/usr/bin/env bash
# dkms-register-gtp5g.sh — registers gtp5g v0.9.5 in the host DKMS.
#
# Usage: ./dkms-register-gtp5g.sh
# Requires: access to the Docker daemon (docker group). The registration itself needs
# root, so it runs inside a privileged container mounting the host /usr/src,
# /var/lib/dkms and /lib/modules.
#
# What it does:
#   1. Clones gtp5g (tag v0.9.5, commit 973d001b) into a staging directory.
#   2. Copies it to /usr/src/gtp5g-0.9.5 together with the dkms.conf from this directory.
#   3. dkms add / build / install for the running kernel.
#   4. Removes the old manual copy in /lib/modules/$KREL/updates/gtp5g.
#
# Once registered, every new kernel installs gtp5g automatically
# (AUTOINSTALL=yes) as long as the new kernel headers are present.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GTP5G_VERSION="v0.9.5"
GTP5G_COMMIT="973d001b25832c5a8e8d34f6381eb0c705fb523d"
KREL="$(uname -r)"
STAGE="${DKMS_STAGE:-${TMPDIR:-/tmp}/gtp5g-dkms-$$}"

command -v docker >/dev/null || { echo "docker not found"; exit 1; }
# shellcheck source=common.sh
source "$REPO_DIR/host/common.sh"
ensure_host_tools_image

mkdir -p "$STAGE"
git clone --branch "$GTP5G_VERSION" --depth 1 https://github.com/free5gc/gtp5g.git "$STAGE/gtp5g-0.9.5"
ACTUAL_COMMIT="$(git -C "$STAGE/gtp5g-0.9.5" rev-parse HEAD)"
if [ "$ACTUAL_COMMIT" != "$GTP5G_COMMIT" ]; then
  echo "ERROR: tag commit changed (expected $GTP5G_COMMIT, got $ACTUAL_COMMIT)."
  echo "Investigate; if it is legitimate, update GTP5G_COMMIT in this script, VERSIONS.md and the logbook."
  rm -rf "$STAGE"; exit 1
fi
cp "$REPO_DIR/host/dkms.conf" "$STAGE/gtp5g-0.9.5/dkms.conf"

docker run --rm --privileged \
  -v "$STAGE/gtp5g-0.9.5":/staging \
  -v /usr/src:/usr/src \
  -v /var/lib/dkms:/var/lib/dkms \
  -v /lib/modules:/lib/modules \
  "$HOST_TOOLS_IMAGE" bash -c "
    set -e
    rm -rf /usr/src/gtp5g-0.9.5
    cp -a /staging /usr/src/gtp5g-0.9.5
    # remove the manual copy from Stage 0 so there is no duplicate module
    rm -rf /lib/modules/$KREL/updates/gtp5g
    depmod -a $KREL
    dkms add -m gtp5g -v 0.9.5
    dkms build -m gtp5g -v 0.9.5 -k $KREL
    dkms install -m gtp5g -v 0.9.5 -k $KREL
    # unload the manually loaded module and reload it via DKMS
    (rmmod gtp5g 2>/dev/null || true)
    modprobe gtp5g
    dkms status
    lsmod | grep gtp5g
  "

rm -rf "$STAGE"
echo "OK: gtp5g registered in DKMS and loaded for kernel $KREL."

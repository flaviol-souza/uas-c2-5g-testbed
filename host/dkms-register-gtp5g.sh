#!/usr/bin/env bash
# dkms-register-gtp5g.sh — registra o gtp5g v0.9.5 no DKMS do host.
#
# Uso: ./dkms-register-gtp5g.sh
# Requer: acesso ao daemon Docker (grupo docker). O registro em si precisa de
# root, então roda dentro de um contêiner privilegiado montando /usr/src,
# /var/lib/dkms e /lib/modules do host.
#
# O que faz:
#   1. Clona gtp5g (tag v0.9.5, commit 973d001b) para um diretório de estágio.
#   2. Copia para /usr/src/gtp5g-0.9.5 junto do dkms.conf deste diretório.
#   3. dkms add / build / install para o kernel em uso.
#   4. Remove a cópia manual antiga em /lib/modules/$KREL/updates/gtp5g.
#
# Depois de registrado, cada kernel novo instala o gtp5g automaticamente
# (AUTOINSTALL=yes) enquanto os headers do novo kernel estiverem presentes.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GTP5G_VERSION="v0.9.5"
GTP5G_COMMIT="973d001b25832c5a8e8d34f6381eb0c705fb523d"
KREL="$(uname -r)"
STAGE="${DKMS_STAGE:-${TMPDIR:-/tmp}/gtp5g-dkms-$$}"

command -v docker >/dev/null || { echo "docker não encontrado"; exit 1; }
# shellcheck source=common.sh
source "$REPO_DIR/host/common.sh"
ensure_host_tools_image

mkdir -p "$STAGE"
git clone --branch "$GTP5G_VERSION" --depth 1 https://github.com/free5gc/gtp5g.git "$STAGE/gtp5g-0.9.5"
ACTUAL_COMMIT="$(git -C "$STAGE/gtp5g-0.9.5" rev-parse HEAD)"
if [ "$ACTUAL_COMMIT" != "$GTP5G_COMMIT" ]; then
  echo "ERRO: commit da tag mudou (esperado $GTP5G_COMMIT, obtido $ACTUAL_COMMIT)."
  echo "Investigue; se for legítimo, atualize GTP5G_COMMIT neste script, o VERSIONS.md e o logbook."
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
    # remove a cópia manual da Etapa 0 para não haver módulo duplicado
    rm -rf /lib/modules/$KREL/updates/gtp5g
    depmod -a $KREL
    dkms add -m gtp5g -v 0.9.5
    dkms build -m gtp5g -v 0.9.5 -k $KREL
    dkms install -m gtp5g -v 0.9.5 -k $KREL
    # descarrega o módulo carregado manualmente e recarrega via DKMS
    (rmmod gtp5g 2>/dev/null || true)
    modprobe gtp5g
    dkms status
    lsmod | grep gtp5g
  "

rm -rf "$STAGE"
echo "OK: gtp5g registrado no DKMS e carregado para o kernel $KREL."

#!/usr/bin/env bash
# load-modules.sh — carrega SCTP e gtp5g no kernel do host.
#
# Uso: ./load-modules.sh [KERNEL_RELEASE]
#   KERNEL_RELEASE padrão: $(uname -r)
#
# Por que um contêiner: a sessão de automação roda sem sudo (no-new-privileges).
# Um contêiner privilegiado consegue insmod/depmod no kernel do host, que é
# compartilhado por todos os contêineres Docker. Requer acesso ao daemon Docker.
#
# O que faz:
#   1. modprobe sctp (módulo in-tree).
#   2. Se gtp5g.ko ainda não está instalado em /lib/modules/$KREL/updates/gtp5g,
#      clona gtp5g v0.9.5 (para o scratch), compila com gcc-12 e instala.
#   3. modprobe gtp5g.
# Rodar a cada REBOOT, antes de `docker compose up` da Etapa 1.

set -euo pipefail

KREL="${1:-$(uname -r)}"
GTP5G_VERSION="v0.9.5"
WORK="${GTP5G_WORK:-${TMPDIR:-/tmp}/gtp5g-build-$$}"

need_root_hint() {
  echo "Se você tem sudo no host, o caminho direto é:" >&2
  echo "  sudo modprobe sctp" >&2
  echo "  git clone --branch ${GTP5G_VERSION} --depth 1 https://github.com/free5gc/gtp5g.git" >&2
  echo "  cd gtp5g && make clean && make && sudo make install && sudo modprobe gtp5g" >&2
}

command -v docker >/dev/null || { echo "docker não encontrado"; need_root_hint; exit 1; }
docker info >/dev/null 2>&1 || { echo "sem acesso ao daemon Docker"; need_root_hint; exit 1; }

if lsmod | grep -q '^sctp'; then
  echo "sctp: já carregado"
else
  docker run --rm --privileged -v /lib/modules:/lib/modules "ubuntu:22.04" \
    bash -c "apt-get update -qq >/dev/null && apt-get install -y -qq kmod >/dev/null 2>&1 && modprobe sctp"
  echo "sctp: $(lsmod | grep '^sctp' | awk '{print $1, $2}')"
fi

if lsmod | grep -q '^gtp5g'; then
  echo "gtp5g: já carregado"
  exit 0
fi

if [ ! -f "/lib/modules/$KREL/updates/gtp5g/gtp5g.ko" ]; then
  echo "gtp5g.ko ausente; compilando $GTP5G_VERSION para o kernel $KREL..."
  mkdir -p "$WORK"
  git clone --branch "$GTP5G_VERSION" --depth 1 https://github.com/free5gc/gtp5g.git "$WORK/gtp5g"
  docker run --rm --privileged \
    -v /lib/modules:/lib/modules -v /usr/src:/usr/src -v "$WORK/gtp5g":/src \
    "ubuntu:22.04" bash -c "
      set -e
      apt-get update -qq >/dev/null
      apt-get install -y -qq kmod make gcc-12 libelf-dev git >/dev/null 2>&1
      cd /src && make clean >/dev/null 2>&1 || true
      make CC=gcc-12
      mkdir -p /lib/modules/$KREL/updates/gtp5g
      cp gtp5g.ko /lib/modules/$KREL/updates/gtp5g/
      depmod -a $KREL
      modprobe gtp5g
    "
  rm -rf "$WORK"
else
  docker run --rm --privileged -v /lib/modules:/lib/modules "ubuntu:22.04" \
    bash -c "apt-get update -qq >/dev/null && apt-get install -y -qq kmod >/dev/null 2>&1 && modprobe gtp5g"
fi

echo "gtp5g: $(lsmod | grep '^gtp5g' | awk '{print $1, $2}')"
echo "OK: SCTP e gtp5g carregados no kernel $KREL."

#!/usr/bin/env bash
# load-modules.sh — carrega SCTP e gtp5g no kernel do host.
#
# Uso: ./load-modules.sh
#
# O gtp5g é gerido pelo DKMS (ver host/dkms-register-gtp5g.sh): kernels novos
# devem ganhar o módulo automaticamente. Este script cobre os casos em que o
# DKMS ainda não rodou (reboot sem headers do kernel novo, por exemplo) e
# ABORTA com mensagem clara se o módulo disponível foi compilado para outro
# kernel — caso contrário a UPF falharia sem mensagem óbvia.

set -euo pipefail

KREL="$(uname -r)"
GTP5G_KO="/lib/modules/$KREL/updates/dkms/gtp5g.ko"

command -v docker >/dev/null || { echo "ERRO: docker não encontrado."; exit 1; }
docker info >/dev/null 2>&1 || { echo "ERRO: sem acesso ao daemon Docker."; exit 1; }

# --- SCTP (módulo in-tree; sempre existe para o kernel em uso) ---
if lsmod | grep -q '^sctp'; then
  echo "sctp: já carregado"
else
  docker run --rm --privileged -v /lib/modules:/lib/modules ubuntu:22.04 \
    bash -c "apt-get update -qq >/dev/null && apt-get install -y -qq kmod >/dev/null 2>&1 && modprobe sctp"
  echo "sctp: $(lsmod | grep '^sctp' | awk '{print $1, $2}')"
fi

# --- gtp5g ---
if lsmod | grep -q '^gtp5g'; then
  echo "gtp5g: já carregado"
  exit 0
fi

if [ ! -f "$GTP5G_KO" ]; then
  echo "ERRO: $GTP5G_KO não existe."
  echo "O kernel em uso ($KREL) ainda não tem o gtp5g do DKMS."
  echo "Provável causa: kernel novo sem headers, ou DKMS não registrou."
  echo "Corrija com: sudo apt install linux-headers-$KREL && sudo dkms install -m gtp5g -v 0.9.5 -k $KREL"
  echo "(ou, sem sudo: reexecute host/dkms-register-gtp5g.sh após instalar os headers)"
  exit 1
fi

VERMAGIC="$(modinfo -F vermagic "$GTP5G_KO" 2>/dev/null || echo 'desconhecida')"
if [ "${VERMAGIC%% *}" != "$KREL" ]; then
  echo "ERRO: versão do módulo não bate com o kernel em uso."
  echo "  kernel em uso:        $KREL"
  echo "  gtp5g compilado para: ${VERMAGIC%% *}"
  echo "A UPF falharia sem mensagem óbvia se continuasse."
  echo "Corrija com: sudo apt install linux-headers-$KREL && sudo dkms install -m gtp5g -v 0.9.5 -k $KREL"
  exit 1
fi

docker run --rm --privileged -v /lib/modules:/lib/modules ubuntu:22.04 \
  bash -c "apt-get update -qq >/dev/null && apt-get install -y -qq kmod >/dev/null 2>&1 && modprobe gtp5g"

echo "gtp5g: $(lsmod | grep '^gtp5g' | awk '{print $1, $2}')"
echo "OK: SCTP e gtp5g carregados no kernel $KREL (módulo DKMS, vermagic $VERMAGIC)."

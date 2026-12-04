#!/usr/bin/env bash
# env.sh — caminhos e variáveis comuns; carregado (source) por up.sh, down.sh e check.sh.
# Tudo é relativo à raiz do repositório: nada depende de onde o repositório foi clonado.
#
# O free5gc-compose é um submódulo (third_party/free5gc-compose) e NUNCA é editado:
# o override deste repositório (compose/docker-compose.override.yaml) sobrepõe
# o que precisa, inclusive gnbcfg.yaml e uecfg.yaml.

C2_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
F5GC="${FREE5GC_COMPOSE_DIR:-$C2_ROOT/third_party/free5gc-compose}"

[ -f "$F5GC/docker-compose.yaml" ] || {
  echo "free5gc-compose ausente em $F5GC. Rode: git submodule update --init --recursive" >&2
  exit 1
}

export C2_TESTBED_DIR="$C2_ROOT"
export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-free5gc-compose}"   # nomes de rede/imagem estáveis
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"
export GCS_IP="${GCS_IP:-10.100.201.18}"

# docker compose com o compose base do submódulo + o override deste repositório
export C2_CPUSET="${C2_CPUSET:-}"   # optional CPU pinning of the measurement containers (e.g. 8-11)

dc() {
  local files=(-f "$F5GC/docker-compose.yaml" -f "$C2_ROOT/compose/docker-compose.override.yaml")
  if [ -n "$C2_CPUSET" ]; then files+=(-f "$C2_ROOT/compose/cpuset.override.yaml"); fi
  docker compose --project-directory "$F5GC" "${files[@]}" "$@"
}

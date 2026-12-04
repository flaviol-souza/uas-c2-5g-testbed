#!/usr/bin/env bash
# image-manifest.sh — registra o que cada imagem construída localmente contém.
#
# Os digests das imagens base estão fixados nos Dockerfiles; o que pode variar entre
# builds é o que o apt/pip instala. Este script grava, por imagem, o ID, o dpkg e o
# pip freeze, para comparar se um dia algo mudar. Rode depois de (re)construir as imagens.
# Saída: data/manifests/images/<imagem>.txt
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/data/manifests/images"
mkdir -p "$OUT"

for img in free5gc-compose-drone free5gc-compose-gcs c2-host-tools:1; do
  docker image inspect "$img" >/dev/null 2>&1 || { echo "pulando $img (não construída)"; continue; }
  f="$OUT/${img//[:\/]/_}.txt"
  {
    echo "# $img"
    echo "# id: $(docker image inspect -f '{{.Id}}' "$img")"
    echo "# created: $(docker image inspect -f '{{.Created}}' "$img")"
    echo "## dpkg-query -W"
    docker run --rm --entrypoint dpkg-query "$img" -W
    echo "## pip freeze"
    docker run --rm --entrypoint sh "$img" -c 'python3 -m pip freeze 2>/dev/null || true'
  } > "$f"
  echo "$f: $(grep -c . "$f") linhas"
done

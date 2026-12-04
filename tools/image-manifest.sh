#!/usr/bin/env bash
# image-manifest.sh — records what each locally built image contains.
#
# The base image digests are pinned in the Dockerfiles; what can vary between
# builds is what apt/pip installs. This script records, per image, the ID, dpkg and
# pip freeze, to compare if anything ever changes. Run it after (re)building the images.
# Output: data/manifests/images/<image>.txt
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/data/manifests/images"
mkdir -p "$OUT"

for img in free5gc-compose-drone free5gc-compose-gcs c2-host-tools:1; do
  docker image inspect "$img" >/dev/null 2>&1 || { echo "skipping $img (not built)"; continue; }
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
  echo "$f: $(grep -c . "$f") lines"
done

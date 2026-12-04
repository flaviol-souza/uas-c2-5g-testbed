#!/usr/bin/env bash
# run-meta.sh — metadados que TODA execução de medição grava (item (b) da decisão de modo de energia).
# Uso: tools/run-meta.sh > results/<run>/meta.txt
# Inclui: data, uptime, commit, ids das imagens, governador/C-states da CPU e se o perf-mode está aplicado.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "date=$(date -Is)"
echo "uptime=$(uptime)"
echo "git_commit=$(git -C "$ROOT" rev-parse HEAD)"
echo "git_dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
echo "kernel=$(uname -r)"
for img in free5gc-compose-drone free5gc-compose-gcs; do
  echo "image_$img=$(docker image inspect -f '{{.Id}}' "$img" 2>/dev/null || echo n/d)"
done
echo "--- cpu power"
"$ROOT/host/perf-mode.sh" status
if "$ROOT/host/perf-mode.sh" verify >/dev/null 2>&1; then echo "perf_mode=applied"; else echo "perf_mode=not_applied"; fi

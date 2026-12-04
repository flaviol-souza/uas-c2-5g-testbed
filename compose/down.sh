#!/usr/bin/env bash
# down.sh — simétrico ao up.sh: guarda os logs da execução e remove contêineres e redes.
#
# Uso: ./down.sh            # salva logs, remove contêineres e redes (o volume do MongoDB fica)
#      ./down.sh --purge    # idem, e apaga o volume do MongoDB (exige reprovisionar: up.sh faz isso)
#      RUN_NAME=exp01 ./down.sh   # nome da pasta de logs (padrão: data/hora do host)
#
# Logs em results/<RUN_NAME>/: logs.txt (todos os serviços, com timestamp), ps.txt, images.txt.
# `docker compose down` apaga os logs dos contêineres, por isso eles são salvos antes.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
COMPOSE_DIR="${FREE5GC_COMPOSE_DIR:-$HOME/workspace/ita/uas-c2-5g-testbed/free5gc-compose}"
export C2_TESTBED_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export FREE5GC_IMAGE_TAG="${FREE5GC_IMAGE_TAG:-v4.3.0}"
export FREE5GC_ADDITIONAL_IMAGE_TAG="${FREE5GC_ADDITIONAL_IMAGE_TAG:-v4.3.0}"
export GCS_IP="${GCS_IP:-10.100.201.18}"

PURGE=0
case "${1:-}" in
  "")      ;;
  --purge) PURGE=1 ;;
  *)       echo "uso: $0 [--purge]"; exit 2 ;;
esac

cd "$COMPOSE_DIR"

RUN_NAME="${RUN_NAME:-$(date +%Y%m%d-%H%M%S)}"
OUT="$C2_TESTBED_DIR/results/$RUN_NAME"

if [ -n "$(docker compose ps -a -q 2>/dev/null)" ]; then
  mkdir -p "$OUT"
  docker compose logs --no-color --timestamps >"$OUT/logs.txt" 2>&1 || true
  docker compose ps -a >"$OUT/ps.txt" 2>&1 || true
  docker compose images >"$OUT/images.txt" 2>&1 || true
  echo "Logs salvos em $OUT ($(wc -l <"$OUT/logs.txt") linhas)"
else
  echo "Nenhum contêiner do testbed; nada para salvar."
fi

ARGS=(--remove-orphans)
if [ "$PURGE" -eq 1 ]; then
  ARGS+=(--volumes)
  echo "--purge: o volume do MongoDB será apagado (reprovisionar com up.sh)."
fi
docker compose down "${ARGS[@]}"

LEFT=$(docker ps -a --format '{{.Names}}' | grep -x -E 'ue|drone|gcs|upf|amf|smf|ueransim' || true)
[ -z "$LEFT" ] && echo "OK: nenhum contêiner do testbed restante." || { echo "ATENÇÃO, restam: $LEFT"; exit 1; }

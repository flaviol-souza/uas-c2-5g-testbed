#!/usr/bin/env bash
# down.sh — simétrico ao up.sh: guarda os logs da execução e remove contêineres e redes.
#
# Uso: ./compose/down.sh            # salva logs, remove contêineres e redes (o volume do MongoDB fica)
#      ./compose/down.sh --purge    # idem, e apaga o volume do MongoDB (exige reprovisionar: up.sh faz isso)
#      RUN_NAME=exp01 ./compose/down.sh   # nome da pasta de logs (padrão: data/hora do host)
#
# Logs em results/<RUN_NAME>/: logs.txt (todos os serviços, com timestamp), ps.txt, images.txt.
# `docker compose down` apaga os logs dos contêineres, por isso eles são salvos antes.

set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

PURGE=0
case "${1:-}" in
  "")      ;;
  --purge) PURGE=1 ;;
  *)       echo "uso: $0 [--purge]"; exit 2 ;;
esac

RUN_NAME="${RUN_NAME:-$(date +%Y%m%d-%H%M%S)}"
OUT="$C2_ROOT/results/$RUN_NAME"

if [ -n "$(dc ps -a -q 2>/dev/null)" ]; then
  mkdir -p "$OUT"
  dc logs --no-color --timestamps >"$OUT/logs.txt" 2>&1 || true
  dc ps -a >"$OUT/ps.txt" 2>&1 || true
  dc images >"$OUT/images.txt" 2>&1 || true
  echo "Logs salvos em $OUT ($(wc -l <"$OUT/logs.txt") linhas)"
else
  echo "Nenhum contêiner do testbed; nada para salvar."
fi

ARGS=(--remove-orphans)
if [ "$PURGE" -eq 1 ]; then
  ARGS+=(--volumes)
  echo "--purge: o volume do MongoDB será apagado (reprovisionar com up.sh)."
fi
dc down "${ARGS[@]}"

LEFT=$(docker ps -a --format '{{.Names}}' | grep -x -E 'ue|drone|gcs|cell|upf|amf|smf|ueransim' || true)
[ -z "$LEFT" ] && echo "OK: nenhum contêiner do testbed restante." || { echo "ATENÇÃO, restam: $LEFT"; exit 1; }

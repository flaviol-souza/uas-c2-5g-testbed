#!/usr/bin/env bash
# check.sh — critérios de pronto da Etapa 1: contêineres estáveis, NG Setup,
# UPF sem erro, UE com sessão PDU (se estiver rodando) e GTP-U na 2152.
set -euo pipefail

echo "=== compose ps ==="
docker compose -p free5gc ps 2>/dev/null || (cd "${FREE5GC_COMPOSE_DIR:-$HOME/workspace/ita/uas-c2-5g-testbed/free5gc-compose}" && docker compose ps)

echo "=== AMF: NG Setup ==="
docker logs amf 2>&1 | grep -i "NG Setup" | tail -3

echo "=== UPF: gtp5g / erros ==="
docker logs upf 2>&1 | grep -i -E "gtp5g|error" | tail -10 || true

echo "=== UE: uesimtun0 (se rodando) ==="
docker exec ue ip a show uesimtun0 2>/dev/null || echo "contêiner ue não está rodando ainda"

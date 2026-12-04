#!/bin/bash
# images/drone/entrypoint.sh
# 1. Aguarda a uesimtun0 (o UE pode demorar para estabelecer a sessão PDU).
# 2. Adiciona rota para a GCS pela uesimtun0 (força MAVLink pelo plano 5G).
# 3. Inicia o PX4 (-d: sem shell pxh). O link GCS envia unicast para PX4_GCS_IP (ver Dockerfile).
#
# Variáveis de ambiente esperadas:
#   GCS_IP         — IP do contêiner gcs na privnet (obrigatório)
#   PX4_SIM_MODEL  — modelo Gazebo (padrão: gz_x500)
#   HEADLESS       — 1 para sem GUI (padrão: 1)
#   PX4_GZ_WORLD   — mundo Gazebo (padrão: default)

set -euo pipefail

GCS_IP="${GCS_IP:?variável GCS_IP não definida}"
PX4_SIM_MODEL="${PX4_SIM_MODEL:-gz_x500}"
HEADLESS="${HEADLESS:-1}"
PX4_GZ_WORLD="${PX4_GZ_WORLD:-default}"

# 1. Aguarda uesimtun0
echo "[drone] Aguardando uesimtun0..."
for i in $(seq 1 60); do
    ip link show uesimtun0 >/dev/null 2>&1 && break
    sleep 1
done
ip link show uesimtun0 >/dev/null 2>&1 || { echo "[drone] ERRO: uesimtun0 não apareceu em 60s"; exit 1; }
UE_IP=$(ip addr show uesimtun0 | grep 'inet ' | awk '{print $2}' | cut -d/ -f1)
echo "[drone] uesimtun0 up: $UE_IP"

# 2. Rota para GCS pela uesimtun0
echo "[drone] Adicionando rota para GCS $GCS_IP via uesimtun0"
ip route add "$GCS_IP/32" dev uesimtun0 2>/dev/null || true

# 3. Inicia PX4 em background (vai abrir MAVLink em 0.0.0.0:18570)
export HEADLESS PX4_SIM_MODEL PX4_GZ_WORLD
export PX4_GCS_IP="$GCS_IP"
# PX4 1.18: sem isso o MAVLink fica só em localhost
export PX4_PARAM_MAV_0_BROADCAST=1
echo "[drone] Iniciando PX4 SITL  model=$PX4_SIM_MODEL  world=$PX4_GZ_WORLD  headless=$HEADLESS"
px4-gazebo -d </dev/null &
PX4_PID=$!

echo "[drone] PX4 rodando (PID=$PX4_PID). Aguardando..."
wait $PX4_PID

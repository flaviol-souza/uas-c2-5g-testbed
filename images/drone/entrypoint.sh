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

# 1. Aguarda a interface da sessão do C2 (a que tem IP em C2_POOL_PREFIX).
# O nome uesimtunN NÃO é estável (depende de qual PDU session sobe primeiro);
# por isso a interface é escolhida pelo IP do pool, não pelo nome.
C2_POOL_PREFIX="${C2_POOL_PREFIX:?variável C2_POOL_PREFIX não definida}"
echo "[drone] Aguardando sessão PDU do C2 (pool ${C2_POOL_PREFIX}x)..."
C2_IF=""; UE_IP=""
for i in $(seq 1 90); do
    line=$(ip -4 -o addr show | awk -v p="$C2_POOL_PREFIX" '$2 ~ /^uesimtun/ && index($4,p)==1 {print $2, $4; exit}')
    if [ -n "$line" ]; then C2_IF=${line% *}; UE_IP=${line#* }; UE_IP=${UE_IP%/*}; break; fi
    sleep 1
done
[ -n "$C2_IF" ] || { echo "[drone] ERRO: sessão do C2 não subiu em 90s"; exit 1; }
echo "[drone] C2 pela $C2_IF ($UE_IP)"

# 2. Rota para a GCS pela sessão do C2. Sem '|| true': se falhar, o drone não sobe.
echo "[drone] Rota $GCS_IP/32 dev $C2_IF"
ip route replace "$GCS_IP/32" dev "$C2_IF"
ip route get "$GCS_IP" | grep -q "dev $C2_IF" || { echo "[drone] ERRO: C2 fora da 5G"; exit 1; }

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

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
for _ in $(seq 1 90); do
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

# 4. Perfil de telemetria do C2 (link GCS, UDP 18570 -> GCS:14550).
#    px4-default: fluxos do SITL (perfil de laboratório, ~593 kb/s no uplink); qualquer outro nome
#    reinicia o link em modo "custom" só com os fluxos de /tools/telemetry/<perfil>.txt (STREAM HZ).
#    O perfil aplicado fica em /tmp/telemetry_profile.txt (lido por tools/run-meta.sh).
PROFILE="${C2_TELEMETRY_PROFILE:-px4-default}"
PX4BIN=/opt/px4-gazebo/bin
for _ in $(seq 1 120); do
    "$PX4BIN/px4-mavlink" status >/dev/null 2>&1 && break
    sleep 1
done
if [ "$PROFILE" = "px4-default" ]; then
    echo "profile=px4-default (fluxos padrão do PX4 SITL)" > /tmp/telemetry_profile.txt
else
    PF="/tools/telemetry/$PROFILE.txt"
    [ -f "$PF" ] || { echo "[drone] ERRO: perfil de telemetria $PF não existe"; exit 1; }
    "$PX4BIN/px4-mavlink" stop -u 18570 || true
    sleep 1
    # -r: teto em bytes/s, folgado; quem define o tráfego são as taxas dos fluxos abaixo
    "$PX4BIN/px4-mavlink" start -x -u 18570 -r 100000 -f -t "$GCS_IP" -m custom
    sleep 1
    {
        echo "profile=$PROFILE file=$PF sha256=$(sha256sum "$PF" | cut -d' ' -f1)"
        grep -v -E '^\s*(#|$)' "$PF" | while read -r stream hz; do
            "$PX4BIN/px4-mavlink" stream -u 18570 -s "$stream" -r "$hz" && echo "stream $stream ${hz}Hz"
        done
    } > /tmp/telemetry_profile.txt 2>&1
fi
echo "[drone] perfil de telemetria: $(head -1 /tmp/telemetry_profile.txt)"

echo "[drone] PX4 rodando (PID=$PX4_PID). Aguardando..."
wait $PX4_PID

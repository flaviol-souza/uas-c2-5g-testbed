#!/bin/bash
# images/drone/entrypoint.sh
# 1. Waits for uesimtun0 (the UE may take a while to establish the PDU session).
# 2. Adds a route to the GCS through uesimtun0 (forces MAVLink through the 5G plane).
# 3. Starts PX4 (-d: no pxh shell). The GCS link sends unicast to PX4_GCS_IP (see Dockerfile).
#
# Expected environment variables:
#   GCS_IP         — IP of the gcs container on the privnet (required)
#   PX4_SIM_MODEL  — Gazebo model (default: gz_x500)
#   HEADLESS       — 1 for no GUI (default: 1)
#   PX4_GZ_WORLD   — Gazebo world (default: default)

set -euo pipefail

GCS_IP="${GCS_IP:?variable GCS_IP is not set}"
PX4_SIM_MODEL="${PX4_SIM_MODEL:-gz_x500}"
HEADLESS="${HEADLESS:-1}"
PX4_GZ_WORLD="${PX4_GZ_WORLD:-default}"

# 1. Wait for the C2 session interface (the one with an IP in C2_POOL_PREFIX).
# The uesimtunN name is NOT stable (it depends on which PDU session comes up first);
# so the interface is chosen by the pool IP, not by name.
C2_POOL_PREFIX="${C2_POOL_PREFIX:?variable C2_POOL_PREFIX is not set}"
echo "[drone] Waiting for the C2 PDU session (pool ${C2_POOL_PREFIX}x)..."
C2_IF=""; UE_IP=""
for _ in $(seq 1 90); do
    line=$(ip -4 -o addr show | awk -v p="$C2_POOL_PREFIX" '$2 ~ /^uesimtun/ && index($4,p)==1 {print $2, $4; exit}')
    if [ -n "$line" ]; then C2_IF=${line% *}; UE_IP=${line#* }; UE_IP=${UE_IP%/*}; break; fi
    sleep 1
done
[ -n "$C2_IF" ] || { echo "[drone] ERROR: C2 session did not come up within 90s"; exit 1; }
echo "[drone] C2 via $C2_IF ($UE_IP)"

# 2. Route to the GCS through the C2 session. No '|| true': if it fails, the drone does not come up.
echo "[drone] Route $GCS_IP/32 dev $C2_IF"
ip route replace "$GCS_IP/32" dev "$C2_IF"
ip route get "$GCS_IP" | grep -q "dev $C2_IF" || { echo "[drone] ERROR: C2 outside the 5G"; exit 1; }

# 3. Start PX4 in the background (it will open MAVLink on 0.0.0.0:18570)
export HEADLESS PX4_SIM_MODEL PX4_GZ_WORLD
export PX4_GCS_IP="$GCS_IP"
# PX4 1.18: without this MAVLink stays on localhost only
export PX4_PARAM_MAV_0_BROADCAST=1
echo "[drone] Starting PX4 SITL  model=$PX4_SIM_MODEL  world=$PX4_GZ_WORLD  headless=$HEADLESS"
px4-gazebo -d </dev/null &
PX4_PID=$!

# 4. C2 telemetry profile (GCS link, UDP 18570 -> GCS:14550).
#    px4-default: SITL streams (laboratory profile, ~124 kb/s of payload, ~400 kb/s on `ran`); any other name
#    restarts the link in "custom" mode with only the streams of /tools/telemetry/<profile>.txt (STREAM HZ).
#    The applied profile is kept in /tmp/telemetry_profile.txt (read by tools/run-meta.sh).
PROFILE="${C2_TELEMETRY_PROFILE:-waypoints}"
PX4BIN=/opt/px4-gazebo/bin
for _ in $(seq 1 120); do
    "$PX4BIN/px4-mavlink" status >/dev/null 2>&1 && break
    sleep 1
done
if [ "$PROFILE" = "px4-default" ]; then
    echo "profile=px4-default (default PX4 SITL streams)" > /tmp/telemetry_profile.txt
else
    PF="/tools/telemetry/$PROFILE.txt"
    [ -f "$PF" ] || { echo "[drone] ERROR: telemetry profile $PF does not exist"; exit 1; }
    "$PX4BIN/px4-mavlink" stop -u 18570 || true
    sleep 1
    # -r: ceiling in bytes/s, generous; the traffic is set by the stream rates below
    "$PX4BIN/px4-mavlink" start -x -u 18570 -r 100000 -f -t "$GCS_IP" -m custom
    sleep 1
    {
        echo "profile=$PROFILE file=$PF sha256=$(sha256sum "$PF" | cut -d' ' -f1)"
        grep -v -E '^\s*(#|$)' "$PF" | while read -r stream hz; do
            "$PX4BIN/px4-mavlink" stream -u 18570 -s "$stream" -r "$hz" && echo "stream $stream ${hz}Hz"
        done
    } > /tmp/telemetry_profile.txt 2>&1
fi
echo "[drone] telemetry profile: $(head -1 /tmp/telemetry_profile.txt)"

echo "[drone] PX4 running (PID=$PX4_PID). Waiting..."
wait $PX4_PID

#!/usr/bin/env bash
# telemetry-rate.sh [seconds] — measures the drone MAVLink telemetry (UDP 18570 -> 14550) at three points:
#   application (UDP payload on the C2 uesimtun), and what it costs on the ran link (RLS frames UE->gNB).
# Prints the applied profile and the rates. Requires the stack up.
set -euo pipefail
DUR="${1:-20}"
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"
C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
echo "profile: $(docker exec drone head -1 /tmp/telemetry_profile.txt 2>/dev/null || echo n/a)"
docker exec drone grep '^stream' /tmp/telemetry_profile.txt 2>/dev/null | sed 's/^/  /' || true
docker run --rm --net container:ue --cap-add NET_RAW --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" "$DUR" \
  tcpdump -ni "$C2_IF" -q -l 'udp src port 18570' 2>/dev/null \
  | awk -v d="$DUR" '{for(i=1;i<=NF;i++) if($i=="length") n+=$(i+1); c++} END {printf "application: %d datagrams, %.0f B/s of MAVLink payload = %.2f kb/s (%.1f datagrams/s)\n", c, n/d, n*8/d/1000, c/d}'

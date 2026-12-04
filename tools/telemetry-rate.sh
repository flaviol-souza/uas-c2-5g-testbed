#!/usr/bin/env bash
# telemetry-rate.sh [segundos] — mede a telemetria MAVLink do drone (UDP 18570 -> 14550) em três pontos:
#   aplicação (payload UDP na uesimtun do C2), e o que ela custa no enlace ran (quadros RLS UE->gNB).
# Imprime o perfil aplicado e as taxas. Requer o stack no ar.
set -euo pipefail
DUR="${1:-20}"
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"
C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
echo "perfil: $(docker exec drone head -1 /tmp/telemetry_profile.txt 2>/dev/null || echo n/d)"
docker exec drone grep '^stream' /tmp/telemetry_profile.txt 2>/dev/null | sed 's/^/  /' || true
docker run --rm --net container:ue --cap-add NET_RAW --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" "$DUR" \
  tcpdump -ni "$C2_IF" -q -l 'udp src port 18570' 2>/dev/null \
  | awk -v d="$DUR" '{for(i=1;i<=NF;i++) if($i=="length") n+=$(i+1); c++} END {printf "aplicação: %d datagramas, %.0f B/s de payload MAVLink = %.2f kb/s (%.1f datagramas/s)\n", c, n/d, n*8/d/1000, c/d}'

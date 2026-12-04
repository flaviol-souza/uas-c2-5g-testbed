#!/usr/bin/env bash
# m2-crosscheck.sh — verificação cruzada da sonda (c2probe) com o C2 real (MAVLink TIMESYNC)
# e captura GTP-U para decodificar com tshark. Critério de fechamento do M2.
#
# Fases (cada uma com c2probe e TIMESYNC rodando JUNTOS, 25 Hz):
#   A: sem perturbação
#   B: +10 ms de atraso (tc netem) na saída da sessão do C2 do UE
# Se a sonda e o C2 real andam juntos, os dois RTTs sobem ~10 ms de A para B.
# O netem é SEMPRE removido ao final (trap), mesmo em erro.
#
# Uso: tools/m2-crosscheck.sh [run] [duracao_s]   (padrão: m2_crosscheck_<data>, 40 s)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:-m2_crosscheck_$(date +%Y-%m-%d)}"
DUR="${2:-40}"
OUT="$ROOT/results/$RUN"
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"
GCS_RES="/results/$RUN"
mkdir -p "$OUT"
"$ROOT/tools/run-meta.sh" --check-ac   # regra: medir sempre na tomada

C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
DRONE_IP=$(docker exec ue ip -4 -o addr show "$C2_IF" | awk '{print $4}' | cut -d/ -f1)
[ -n "$C2_IF" ] && [ -n "$DRONE_IP" ] || { echo "sessão do C2 não encontrada"; exit 1; }
echo "C2: $C2_IF ($DRONE_IP)"

cleanup() { docker exec drone tc qdisc del dev "$C2_IF" root 2>/dev/null || true; }
trap cleanup EXIT
cleanup

docker exec drone pgrep -f "c2probe.py server" >/dev/null || docker exec -d drone python3 /tools/c2probe.py server
sleep 1

{ "$ROOT/tools/run-meta.sh"; echo "c2_if=$C2_IF drone_ip=$DRONE_IP dur=${DUR}s"; } > "$OUT/meta.txt"

phase() { # nome
  local p="$1"
  docker exec gcs python3 /tools/c2probe.py client --dst "$DRONE_IP" --rate 25 --size 100 \
      --duration "$DUR" --out "$GCS_RES/probe_$p.csv" > "$OUT/probe_$p.txt" 2>&1 &
  local a=$!
  docker exec gcs python3 /tools/timesync_check.py --rate 25 --duration "$DUR" \
      --out "$GCS_RES/timesync_$p.csv" > "$OUT/timesync_$p.txt" 2>&1 &
  local b=$!
  wait "$a" "$b"
}

# --- Fase A (com captura GTP-U no bridge do núcleo, onde N3 passa uma vez só) ---
BR=$(docker network inspect free5gc-compose_privnet -f '{{index .Options "com.docker.network.bridge.name"}}')
docker run --rm --net host --cap-add NET_ADMIN --cap-add NET_RAW -v "$OUT":/out --entrypoint timeout \
  "$CAP_IMG" $((DUR + 5)) tcpdump -i "$BR" -w /out/gtp_mavlink.pcap 'udp port 2152' >/dev/null 2>&1 &
CAP=$!
sleep 2
echo "== Fase A: sem perturbação"
phase A
wait "$CAP" || true

# --- Fase B: +10 ms ---
echo "== Fase B: +10 ms (netem em $C2_IF)"
docker exec drone tc qdisc add dev "$C2_IF" root netem delay 10ms
phase B
cleanup
echo "== netem removido: $(docker exec drone tc qdisc show dev "$C2_IF" | head -1)"

"$ROOT/tools/run-meta.sh" --thermal > "$OUT/meta_fim.txt"
echo; for p in A B; do
  echo "--- fase $p"; grep -E "^(ENVIO|RTT |TIMESYNC|RTT MAVLink)" "$OUT/probe_$p.txt" "$OUT/timesync_$p.txt" | sed 's|^.*/||'
done

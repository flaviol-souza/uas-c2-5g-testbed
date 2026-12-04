#!/usr/bin/env bash
# m2-crosscheck.sh — cross-check of the probe (c2probe) against the real C2 (MAVLink TIMESYNC)
# and GTP-U capture to decode with tshark. M2 closing criterion.
#
# Phases (each with c2probe and TIMESYNC running TOGETHER, 25 Hz):
#   A: no perturbation
#   B: +10 ms delay (tc netem) on the egress of the UE C2 session
# If the probe and the real C2 track each other, both RTTs rise ~10 ms from A to B.
# The netem is ALWAYS removed at the end (trap), even on error.
#
# Usage: tools/m2-crosscheck.sh [run] [duration_s]   (default: m2_crosscheck_<date>, 40 s)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:-m2_crosscheck_$(date +%Y-%m-%d)}"
DUR="${2:-40}"
OUT="$ROOT/results/$RUN"
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"
GCS_RES="/results/$RUN"
mkdir -p "$OUT"
"$ROOT/tools/run-meta.sh" --check-ac   # rule: always measure on AC power

C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
DRONE_IP=$(docker exec ue ip -4 -o addr show "$C2_IF" | awk '{print $4}' | cut -d/ -f1)
[ -n "$C2_IF" ] && [ -n "$DRONE_IP" ] || { echo "C2 session not found"; exit 1; }
echo "C2: $C2_IF ($DRONE_IP)"

cleanup() { docker exec drone tc qdisc del dev "$C2_IF" root 2>/dev/null || true; }
trap cleanup EXIT
cleanup

docker exec drone pgrep -f "c2probe.py server" >/dev/null || docker exec -d drone python3 /tools/c2probe.py server
sleep 1

{ "$ROOT/tools/run-meta.sh"; echo "c2_if=$C2_IF drone_ip=$DRONE_IP dur=${DUR}s"; } > "$OUT/meta.txt"

phase() { # name
  local p="$1"
  docker exec gcs python3 /tools/c2probe.py client --dst "$DRONE_IP" --rate 25 --size 100 \
      --duration "$DUR" --out "$GCS_RES/probe_$p.csv" > "$OUT/probe_$p.txt" 2>&1 &
  local a=$!
  docker exec gcs python3 /tools/timesync_check.py --rate 25 --duration "$DUR" \
      --out "$GCS_RES/timesync_$p.csv" > "$OUT/timesync_$p.txt" 2>&1 &
  local b=$!
  wait "$a" "$b"
}

# --- Phase A (with GTP-U capture on the core bridge, where N3 passes only once) ---
BR=$(docker network inspect free5gc-compose_privnet -f '{{index .Options "com.docker.network.bridge.name"}}')
docker run --rm --net host --cap-add NET_ADMIN --cap-add NET_RAW -v "$OUT":/out --entrypoint timeout \
  "$CAP_IMG" $((DUR + 5)) tcpdump -i "$BR" -w /out/gtp_mavlink.pcap 'udp port 2152' >/dev/null 2>&1 &
CAP=$!
sleep 2
echo "== Phase A: no perturbation"
phase A
wait "$CAP" || true

# --- Phase B: +10 ms ---
echo "== Phase B: +10 ms (netem on $C2_IF)"
docker exec drone tc qdisc add dev "$C2_IF" root netem delay 10ms
phase B
cleanup
echo "== netem removed: $(docker exec drone tc qdisc show dev "$C2_IF" | head -1)"

"$ROOT/tools/run-meta.sh" --thermal > "$OUT/meta_fim.txt"
echo; for p in A B; do
  echo "--- phase $p"; grep -E "^(SEND|RTT |TIMESYNC|RTT MAVLink)" "$OUT/probe_$p.txt" "$OUT/timesync_$p.txt" | sed 's|^.*/||'
done

#!/usr/bin/env bash
# perf-ab.sh — mede a linha de base de 100 B nas duas condições de energia da CPU.
#   A: como o host está agora (registrado em meta)      B: host/perf-mode.sh set
# Cada condição: calibração em loopback + sonda pela 5G, 25 Hz x 200 s (auto-verificadas).
# O estado original é SEMPRE restaurado ao final (trap), mesmo em erro.
# Requer o stack no ar (compose/up.sh). Altera /sys do host por contêiner privilegiado.
#
# Uso: tools/perf-ab.sh [run]      (padrão: perf_ab_<data>)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:-perf_ab_$(date +%Y-%m-%d)}"
OUT="$ROOT/results/$RUN"
mkdir -p "$OUT"
"$ROOT/tools/run-meta.sh" --check-ac   # regra: medir sempre na tomada

C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
DRONE_IP=$(docker exec ue ip -4 -o addr show "$C2_IF" | awk '{print $4}' | cut -d/ -f1)
[ -n "$DRONE_IP" ] || { echo "sessão do C2 não encontrada"; exit 1; }

RESTORE=0
cleanup() { [ "$RESTORE" -eq 1 ] && "$ROOT/host/perf-mode.sh" restore || true; }
trap cleanup EXIT

docker exec drone pgrep -f "c2probe.py server" >/dev/null || docker exec -d drone python3 /tools/c2probe.py server
docker exec gcs pgrep -f "c2probe.py server --port 14998" >/dev/null || docker exec -d gcs python3 /tools/c2probe.py server --port 14998
sleep 1

measure() { # condição
  local c="$1"
  "$ROOT/tools/run-meta.sh" > "$OUT/meta_$c.txt"
  {
    echo "== condição $c: loopback (ruído do instrumento)"
    docker exec gcs python3 /tools/c2probe.py client --dst 127.0.0.1 --port 14998 --rate 25 --size 100 \
      --duration 200 --out "/results/$RUN/calib_$c.csv"
    echo "== condição $c: 5G, 100 B"
    docker exec gcs python3 /tools/c2probe.py client --dst "$DRONE_IP" --rate 25 --size 100 \
      --duration 200 --out "/results/$RUN/probe_$c.csv"
    "$ROOT/tools/run-meta.sh" --thermal > "$OUT/meta_fim_$c.txt"
    echo "== fator de tempo real: $(docker exec drone bash -c 'timeout 5 gz topic -e -n 1 -t /stats 2>&1 | grep real_time_factor' || echo n/d)"
  } 2>&1 | tee "$OUT/summary_$c.txt"
}

measure A_atual
RESTORE=1
"$ROOT/host/perf-mode.sh" set
measure B_performance
"$ROOT/host/perf-mode.sh" restore
RESTORE=0

echo; echo "=== comparação (RTT da sonda pela 5G) ==="
grep -H -E "^RTT" "$OUT"/summary_*.txt | sed 's|.*/||'
"$ROOT/tools/hash-results.sh" "$RUN"

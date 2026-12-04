#!/usr/bin/env bash
# m3-step.sh — validação do rádio abstrato (M3): trace com degraus 1 Mb/s -> 100 kb/s -> 1 Mb/s.
#
# Passos: (1) referência da sonda com o `tc` em 100 Mb/s; (2) trace dirigido pelo controlador
# (cellctl run, Δt = 100 ms) com a sonda a 25 Hz x 100 B; (3) análise contra a previsão de
# tools/overhead.md (Revision 1), tolerância ±10% por degrau; (4) checagem de falha do enlace de rádio.
# "Sem carga": a telemetria MAVLink do PX4 é parada (px4-mavlink stop) durante o teste.
# Requer o stack no ar e o laptop na tomada. Remove o `tc` ao final (trap).
#
# Uso: tools/m3-step.sh [run] [queue_limit]      (padrão: m3_step_<data>, 50 pacotes)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:-m3_step_$(date +%Y-%m-%d)}"
QLIM="${2:-50}"
CONTROL="${C2_CONTROL:-bypass}"   # bypass: controle do RLS fora da fila de dados (padrão); shared: modelo antigo
TRACE="step_1M_100k_1M.csv"
TRACE_S=90
OUT="$ROOT/results/$RUN"
GRES="/results/$RUN"
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"
mkdir -p "$OUT"

"$ROOT/tools/run-meta.sh" --check-ac
{ "$ROOT/tools/run-meta.sh"; echo "queue_limit_pkts=$QLIM"; echo "trace=$TRACE dt=0.1s"; echo "rls_control=$CONTROL"; echo "drone_started_at=$(docker inspect -f '{{.State.StartedAt}}' drone)"; } > "$OUT/meta.txt"

C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
DRONE_IP=$(docker exec ue ip -4 -o addr show "$C2_IF" | awk '{print $4}' | cut -d/ -f1)
UE_RAN_IP=$(docker exec ue ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1)
[ -n "$DRONE_IP" ] && [ -n "$UE_RAN_IP" ] || { echo "sessão do C2 ou IP da ran não encontrados"; exit 1; }
# Interface do gNB na ran, pelo IP (a ordem eth0/eth1 muda entre sessões do compose)
GNB_RAN_IF=$(docker exec ueransim ip -4 -o addr show | awk 'index($4,"10.100.202.")==1 {print $2; exit}')
[ -n "$GNB_RAN_IF" ] || { echo "interface do gNB na ran não encontrada"; exit 1; }
echo "gnb_ran_if=$GNB_RAN_IF" >> "$OUT/meta.txt"

# ao final: tira o tc e reinicia o drone (o teste parou o link MAVLink da GCS)
cleanup() {
  docker exec cell python3 /tools/cellctl.py teardown >/dev/null 2>&1 || true
  docker restart drone >/dev/null 2>&1 || true
  echo "drone reiniciado (telemetria volta em ~60 s)"
}
trap cleanup EXIT

cell() { docker exec cell python3 /tools/cellctl.py "$@"; }
probe() { docker exec gcs python3 /tools/c2probe.py client --dst "$DRONE_IP" --rate 25 --size 100 "$@"; }
rlf_count() { { docker logs ue 2>&1; docker logs ueransim 2>&1; } | { grep -i -E "lost|rlf|radio link" || true; } | { grep -v -i "authentication" || true; } | wc -l; }

docker exec drone pgrep -f "c2probe.py server" >/dev/null || docker exec -d drone python3 /tools/c2probe.py server
# Sem carga: para o fluxo MAVLink do GCS (≈ 593 kb/s no uplink); o servidor da sonda continua.
docker exec drone /opt/px4-gazebo/bin/px4-mavlink stop -u 18570 >/dev/null 2>&1 || true
sleep 2
echo "uplink residual na ran (deve ser só RLS e a sonda): $(docker run --rm --net container:ueransim --cap-add NET_RAW --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" 5 tcpdump -ni "$GNB_RAN_IF" -q 'ip and not (udp port 4997)' 2>&1 | grep -c 'IP ' || true) pacotes não-RLS em 5 s" | tee "$OUT/ran_nonrls.txt"

RLF_BEFORE=$(rlf_count)

echo "== referência: tc a 100 Mb/s, 20 s"
cell setup --ue-ip "$UE_RAN_IP" --rate-down 100000000 --rate-up 100000000 --queue-limit "$QLIM" --control "$CONTROL" | tail -1
sleep 2
probe --duration 20 --out "$GRES/probe_ref.csv" > "$OUT/probe_ref.txt" 2>&1

echo "== trace $TRACE ($TRACE_S s) com captura da ran"
cell setup --ue-ip "$UE_RAN_IP" --rate-down 1000000 --rate-up 1000000 --queue-limit "$QLIM" --control "$CONTROL" | tail -1
# carga por processo do host durante o trace (mesmo relógio monotônico)
docker run --rm --pid host -v "$ROOT/tools":/tools:ro -v "$OUT":/out --entrypoint python3 "$CAP_IMG" \
  /tools/procload.py --interval 1 --duration $((TRACE_S + 10)) --out /out/procload.csv >/dev/null 2>&1 &
PLD=$!
docker run --rm --net container:ueransim --cap-add NET_RAW --cap-add NET_ADMIN -v "$OUT":/out --entrypoint timeout \
  "$CAP_IMG" $((TRACE_S + 20)) tcpdump -i "$GNB_RAN_IF" -s 0 -w /out/ran_rls.pcap 'udp port 4997' >/dev/null 2>&1 &
CAP=$!
sleep 1
docker exec cell python3 /tools/cellctl.py run --trace "/tools/traces/$TRACE" --duration "$TRACE_S" --dt 0.1 \
    --queue-limit "$QLIM" --control "$CONTROL" --out "$GRES/cell_updates.csv" > "$OUT/cell_run.txt" 2>&1 &
CTL=$!
probe --duration $((TRACE_S + 8)) --out "$GRES/probe.csv" > "$OUT/probe.txt" 2>&1 &
PRB=$!
RC=0
wait "$CTL" || { echo "controlador: execução INVÁLIDA (rc=$?)"; RC=1; }
wait "$PRB" || { echo "sonda: execução INVÁLIDA (rc=$?)"; RC=1; }
wait "$CAP" || true
wait "$PLD" || true
# PX4 log: with `px4 -d` the console is not on stdout, so take the SITL ULog (logged PX4_INFO/WARN
# messages included) from the px4 working directory, and extract its text messages with pyulog.
ULG=$(docker exec drone sh -c 'd=$(readlink /proc/$(pgrep -x px4 | head -1)/cwd); ls -t "$d"/log/*/*.ulg 2>/dev/null | head -1' || true)
if [ -n "$ULG" ]; then
  docker exec drone cat "$ULG" > "$OUT/px4.ulg"
  echo "px4_ulog=$ULG" >> "$OUT/meta.txt"
  docker run --rm -v "$OUT:/out" --entrypoint ulog_messages "$CAP_IMG" /out/px4.ulg > "$OUT/px4_messages.txt" 2>&1 || true
else
  echo "px4_ulog=not found" >> "$OUT/meta.txt"
fi

RLF_AFTER=$(rlf_count)
"$ROOT/tools/run-meta.sh" --thermal > "$OUT/meta_fim.txt"
echo "fator_de_tempo_real=$(docker exec drone bash -c 'timeout 5 gz topic -e -n 1 -t /stats 2>&1 | grep real_time_factor' || echo n/d)" >> "$OUT/meta_fim.txt"
echo "rlf_linhas_antes=$RLF_BEFORE rlf_linhas_depois=$RLF_AFTER" | tee "$OUT/rlf.txt"
[ "$RLF_AFTER" -eq "$RLF_BEFORE" ] || { echo "ATENÇÃO: o UE/gNB registraram perda de enlace de rádio"; RC=1; }

cat "$OUT/cell_run.txt" "$OUT/probe.txt" | grep -E "^(CONTROLADOR|ENVIO|enviados|RTT)"

# Quadros da ran (época, origem, tamanho, payload RLS): base da explicação dos pontos fora do padrão
docker run --rm -v "$OUT":/out --entrypoint sh "$CAP_IMG" -c \
  "tshark -r /out/ran_rls.pcap -T fields -e frame.time_epoch -e ip.src -e frame.len -e udp.payload 2>/dev/null" \
  > "$OUT/ran_frames.tsv" || true
python3 "$ROOT/tools/rls-types.py" "$OUT/ran_frames.tsv" | tee "$OUT/rls_types.txt"
[ "$(wc -l < "$OUT/ran_frames.tsv")" -gt 100 ] || { echo "ERRO: captura da ran vazia ($GNB_RAN_IF); execução INVÁLIDA"; RC=1; }

python3 -W ignore "$ROOT/tools/m3-analyze.py" "$OUT" || RC=1
python3 "$ROOT/tools/m3-outliers.py" "$OUT" || RC=1
"$ROOT/tools/hash-results.sh" "$RUN" >/dev/null
exit "$RC"

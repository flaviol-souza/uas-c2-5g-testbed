#!/usr/bin/env bash
# m3-step.sh — validation of the abstract radio (M3): step trace 1 Mb/s -> 100 kb/s -> 1 Mb/s.
#
# Steps: (1) probe reference with `tc` at 100 Mb/s; (2) controller-driven trace
# (cellctl run, Δt = 100 ms) with the probe at 25 Hz x 100 B; (3) analysis against the prediction in
# tools/overhead.md (Revision 1), ±10% tolerance per step; (4) radio link failure check.
# "No load": the PX4 MAVLink telemetry is stopped (px4-mavlink stop) during the test.
# Requires the stack up and the laptop on AC power. Removes `tc` at the end (trap).
#
# Usage: tools/m3-step.sh [run] [queue_limit]      (default: m3_step_<date>, 50 packets)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:-m3_step_$(date +%Y-%m-%d)}"
QLIM="${2:-50}"
CONTROL="${C2_CONTROL:-bypass}"   # bypass: RLS control outside the data queue (default); shared: old model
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
[ -n "$DRONE_IP" ] && [ -n "$UE_RAN_IP" ] || { echo "C2 session or ran IP not found"; exit 1; }
# gNB interface on the ran, by IP (the eth0/eth1 order changes between compose sessions)
GNB_RAN_IF=$(docker exec ueransim ip -4 -o addr show | awk 'index($4,"10.100.202.")==1 {print $2; exit}')
[ -n "$GNB_RAN_IF" ] || { echo "gNB interface on the ran not found"; exit 1; }
echo "gnb_ran_if=$GNB_RAN_IF" >> "$OUT/meta.txt"

# at the end: remove tc and restart the drone (the test stopped the GCS MAVLink link)
cleanup() {
  docker exec cell python3 /tools/cellctl.py teardown >/dev/null 2>&1 || true
  docker restart drone >/dev/null 2>&1 || true
  echo "drone restarted (telemetry returns in ~60 s)"
}
trap cleanup EXIT

cell() { docker exec cell python3 /tools/cellctl.py "$@"; }
probe() { docker exec gcs python3 /tools/c2probe.py client --dst "$DRONE_IP" --rate 25 --size 100 "$@"; }
rlf_count() { { docker logs ue 2>&1; docker logs ueransim 2>&1; } | { grep -i -E "lost|rlf|radio link" || true; } | { grep -v -i "authentication" || true; } | wc -l; }

docker exec drone pgrep -f "c2probe.py server" >/dev/null || docker exec -d drone python3 /tools/c2probe.py server
# No load: stop the MAVLink stream to the GCS (default profile `waypoints`: ~1.08 kb/s of payload; `px4-default`: ~124 kb/s of payload, ~400 kb/s on `ran`); the probe server keeps running.
docker exec drone /opt/px4-gazebo/bin/px4-mavlink stop -u 18570 >/dev/null 2>&1 || true
sleep 2
echo "residual uplink on the ran (should be only RLS and the probe): $(docker run --rm --net container:ueransim --cap-add NET_RAW --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" 5 tcpdump -ni "$GNB_RAN_IF" -q 'ip and not (udp port 4997)' 2>&1 | grep -c 'IP ' || true) non-RLS packets in 5 s" | tee "$OUT/ran_nonrls.txt"

RLF_BEFORE=$(rlf_count)

echo "== reference: tc at 100 Mb/s, 20 s"
cell setup --ue-ip "$UE_RAN_IP" --rate-down 100000000 --rate-up 100000000 --queue-limit "$QLIM" --control "$CONTROL" | tail -1
sleep 2
probe --duration 20 --out "$GRES/probe_ref.csv" > "$OUT/probe_ref.txt" 2>&1

echo "== trace $TRACE ($TRACE_S s) with ran capture"
cell setup --ue-ip "$UE_RAN_IP" --rate-down 1000000 --rate-up 1000000 --queue-limit "$QLIM" --control "$CONTROL" | tail -1
# per-process host load during the trace (same monotonic clock)
docker run --rm --pid host -v "$ROOT/tools":/tools:ro -v "$OUT":/out --entrypoint python3 "$CAP_IMG" \
  /tools/procload.py --interval 1 --duration $((TRACE_S + 10)) --out /out/procload.csv >/dev/null 2>&1 &
PLD=$!
# Gazebo real-time factor every 10 s during the trace (one line per sample: epoch_s value)
( for _ in $(seq 1 $((TRACE_S / 10))); do
    v=$(docker exec drone bash -c 'timeout 5 gz topic -e -n 1 -t /stats 2>&1 | grep real_time_factor' | awk '{print $2}')
    echo "$(date +%s) ${v:-n/a}"; sleep 10
  done > "$OUT/rtf_during.txt" 2>&1 ) &
RTF=$!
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
INVALID=""      # instrument failures: the run is excluded by tools/m3-aggregate.py
FLAGS=""        # failed results (tolerance, radio link failure): kept and flagged
wait "$CTL" || { r=$?; echo "controller: run INVALID (rc=$r)"; RC=1; INVALID="$INVALID controller_rc=$r"; }
wait "$PRB" || { r=$?; echo "probe: run INVALID (rc=$r)"; RC=1; INVALID="$INVALID probe_rc=$r"; }
wait "$CAP" || true
wait "$PLD" || true
wait "$RTF" || true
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
echo "real_time_factor=$(docker exec drone bash -c 'timeout 5 gz topic -e -n 1 -t /stats 2>&1 | grep real_time_factor' || echo n/a)" >> "$OUT/meta_fim.txt"
echo "rlf_lines_before=$RLF_BEFORE rlf_lines_after=$RLF_AFTER" | tee "$OUT/rlf.txt"
[ "$RLF_AFTER" -eq "$RLF_BEFORE" ] || { echo "WARNING: the UE/gNB logged a radio link loss"; RC=1; FLAGS="$FLAGS radio_link_failure"; }

cat "$OUT/cell_run.txt" "$OUT/probe.txt" | grep -E "^(CONTROLLER|SEND|sent|RTT)"

# Ran frames (epoch, source, size, RLS payload): basis for explaining the outliers
docker run --rm -v "$OUT":/out --entrypoint sh "$CAP_IMG" -c \
  "tshark -r /out/ran_rls.pcap -T fields -e frame.time_epoch -e ip.src -e frame.len -e udp.payload 2>/dev/null" \
  > "$OUT/ran_frames.tsv" || true
python3 "$ROOT/tools/rls-types.py" "$OUT/ran_frames.tsv" | tee "$OUT/rls_types.txt"
[ "$(wc -l < "$OUT/ran_frames.tsv")" -gt 100 ] || { echo "ERROR: ran capture empty ($GNB_RAN_IF); run INVALID"; RC=1; INVALID="$INVALID ran_capture_empty"; }

python3 -W ignore "$ROOT/tools/m3-analyze.py" "$OUT" || { RC=1; FLAGS="$FLAGS step_outside_tolerance"; }
python3 "$ROOT/tools/m3-outliers.py" "$OUT" || { RC=1; INVALID="$INVALID outlier_analysis_failed"; }
{
  if [ -z "$INVALID" ]; then echo "instrument_valid=1"; else echo "instrument_valid=0"; fi
  echo "invalid_reasons=${INVALID# }"
  echo "result_flags=${FLAGS# }"
} > "$OUT/validity.txt"
cat "$OUT/validity.txt"
"$ROOT/tools/hash-results.sh" "$RUN" >/dev/null
exit "$RC"

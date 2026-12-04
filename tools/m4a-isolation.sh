#!/usr/bin/env bash
# m4a-isolation.sh — M4a step 2: isolation between cells, unattended, like quiet-session.sh.
#
# Cell A carries the drone (1 Mb/s constant). Cell B follows 1 Mb/s -> 100 kb/s -> 1 Mb/s (step runs) or stays at
# 1 Mb/s (control runs). Test (a): B empty. Test (b): ue2 in B exchanges a constant UDP flow (c2probe, 50 pkt/s x
# 100 B = 196 B on the ran, 78.4 kb/s per direction, about 79% of B's data rate at 100 kb/s); fixed sanity flow, NOT
# the M4c load interface. Each pair = control run + step run, interleaved (ctl, step, ctl, step, ...), one new
# session per run, same boot. A pair with an instrument-invalid run is renamed DESCARTADA_<run> (never deleted) and
# repeated once under new names (suffix "b"); pairs.txt records which runs form each pair.
# Criterion (fixed in logbook.md, 2026-12-04, BEFORE the test): |mean of 5 deltas| <= 2*SD, p50 and p99, per test,
# deltas over trace window [32, 60) s. Verdict: tools/m4a-stats.py isolation.
#
# Start it from a plain terminal on a quiet host (about 90 min):
#   nohup tools/m4a-isolation.sh 5 > results/m4a-isolation.log 2>&1 &
# Usage: tools/m4a-isolation.sh [pairs=5] [prefix=m4a_iso_<date>]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/compose/env.sh"
PAIRS="${1:-5}"
PFX="${2:-m4a_iso_$(date +%Y-%m-%d)}"
TRACE_S=90
QLIM=50
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"
RES="$ROOT/results"
mkdir -p "$RES"
"$ROOT/tools/run-meta.sh" --check-ac
[ -n "$C2_CPUSET_NET$C2_CPUSET_SIM" ] && { echo "CPU pinning is not used from M4a on (quiet-session verdict 2026-12-04)"; exit 1; }
[ ! -e "$RES/${PFX}_pairs.txt" ] || { echo "$RES/${PFX}_pairs.txt exists: pick another prefix (names are never reused)"; exit 1; }
: > "$RES/${PFX}_pairs.txt"

cleanup_run() {
  docker exec cell python3 /tools/cellctl.py teardown >/dev/null 2>&1 || true
  docker rm -f ue2-probe-server >/dev/null 2>&1 || true
  docker rm -f ue2 >/dev/null 2>&1 || true
  docker restart drone >/dev/null 2>&1 || true
}

# run_one <run> <test a|b> <mode ctl|step>   -> exit 0 and validity.txt in the run directory
run_one() {
  local RUN="$1" TEST="$2" MODE="$3"
  local OUT="$RES/$RUN" GRES="/results/$RUN"
  echo "########## $RUN (test $TEST, B $MODE): new session"
  RUN_NAME="${RUN}_down_before" "$ROOT/compose/down.sh" --purge >/dev/null 2>&1 || true
  "$ROOT/compose/up.sh" >/dev/null 2>&1
  for _ in $(seq 1 120); do docker logs drone 2>&1 | grep -q "Startup script returned successfully" && break; sleep 1; done
  sleep 10
  mkdir -p "$OUT"
  { echo "boot_id=$(cat /proc/sys/kernel/random/boot_id)"; echo "test=$TEST"; echo "b_mode=$MODE"; } > "$OUT/session.txt"
  "$ROOT/tools/run-meta.sh" > "$OUT/meta.txt"
  trap cleanup_run EXIT
  local INVALID="" FLAGS=""

  local C2_IF DRONE_IP UE_RAN_IP UE2_RAN_IP="" UE2_IP=""
  C2_IF=$(docker exec ue ip -4 -o addr show | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
  DRONE_IP=$(docker exec ue ip -4 -o addr show "$C2_IF" | awk '{print $4}' | cut -d/ -f1)
  UE_RAN_IP=$(docker exec ue ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1)
  [ -n "$DRONE_IP" ] && [ -n "$UE_RAN_IP" ] || { echo "C2 session or ran IP of ue not found"; INVALID="$INVALID ue_not_found"; }
  local GNB_RAN_IF
  GNB_RAN_IF=$(docker exec ueransim ip -4 -o addr show | awk 'index($4,"10.100.202.")==1 {print $2; exit}')

  if [ "$TEST" = "b" ]; then
    dc up -d ue2 >/dev/null 2>&1
    local C2_IF2=""
    for _ in $(seq 1 60); do
      C2_IF2=$(docker exec ue2 ip -4 -o addr show 2>/dev/null | awk '$2 ~ /^uesimtun/ && index($4,"10.61.")==1 {print $2; exit}')
      [ -n "$C2_IF2" ] && break; sleep 1
    done
    if [ -n "$C2_IF2" ]; then
      UE2_IP=$(docker exec ue2 ip -4 -o addr show "$C2_IF2" | awk '{print $4}' | cut -d/ -f1)
      UE2_RAN_IP=$(docker exec ue2 ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1)
      docker exec ue2 ip route replace "$GCS_IP/32" dev "$C2_IF2"
      docker run -d --rm --name ue2-probe-server --net container:ue2 -v "$ROOT/tools":/tools:ro --entrypoint python3 \
        "$CAP_IMG" /tools/c2probe.py server >/dev/null
      echo "ue2: ran=$UE2_RAN_IP c2=$UE2_IP via $C2_IF2" >> "$OUT/session.txt"
    else
      echo "ue2 has no C2 PDU session"; INVALID="$INVALID ue2_no_pdu_session"
    fi
  fi
  echo "ue_ran=$UE_RAN_IP drone=$DRONE_IP ue2_ran=$UE2_RAN_IP ue2=$UE2_IP gnb_ran_if=$GNB_RAN_IF" >> "$OUT/session.txt"

  rlf_count() { { docker logs ue 2>&1; docker logs ueransim 2>&1; docker logs ue2 2>&1 || true; } \
    | { grep -i -E "lost|rlf|radio link" || true; } | { grep -v -i "authentication" || true; } | wc -l; }
  docker exec drone pgrep -f "c2probe.py server" >/dev/null || docker exec -d drone python3 /tools/c2probe.py server
  docker exec drone /opt/px4-gazebo/bin/px4-mavlink stop -u 18570 >/dev/null 2>&1 || true   # no load on A
  sleep 2
  local RLF_BEFORE; RLF_BEFORE=$(rlf_count)

  local BTRACE="step_1M_100k_1M.csv"; [ "$MODE" = "ctl" ] && BTRACE="const_1M.csv"
  local UES=(--ue-ip "$UE_RAN_IP@1"); [ -n "$UE2_RAN_IP" ] && UES+=(--ue-ip "$UE2_RAN_IP@2")
  docker exec cell python3 /tools/cellctl.py setup --cells 2 "${UES[@]}" --rate-down 1000000 --rate-up 1000000 \
    --queue-limit "$QLIM" | tail -1
  sleep 2
  docker run --rm --pid host -v "$ROOT/tools":/tools:ro -v "$OUT":/out --entrypoint python3 "$CAP_IMG" \
    /tools/procload.py --interval 1 --duration $((TRACE_S + 10)) --out /out/procload.csv >/dev/null 2>&1 &
  local PLD=$!
  docker run --rm --net container:ueransim --cap-add NET_RAW --cap-add NET_ADMIN -v "$OUT":/out --entrypoint timeout \
    "$CAP_IMG" $((TRACE_S + 20)) tcpdump -i "$GNB_RAN_IF" -s 0 -w /out/ran_rls.pcap 'udp port 4997' >/dev/null 2>&1 &
  local CAP=$!
  sleep 1
  docker exec cell python3 /tools/cellctl.py run --trace /tools/traces/const_1M.csv --cell 1 --out "$GRES/cell_updates.csv" \
    --cell-trace "2:/tools/traces/$BTRACE:$GRES/cell_updates_B.csv" --duration "$TRACE_S" --dt 0.1 --queue-limit "$QLIM" \
    > "$OUT/cell_run.txt" 2>&1 &
  local CTL=$!
  docker exec gcs python3 /tools/c2probe.py client --dst "$DRONE_IP" --rate 25 --size 100 --duration $((TRACE_S + 8)) \
    --out "$GRES/probe.csv" > "$OUT/probe.txt" 2>&1 &
  local PRB=$!
  local FLOW=""
  if [ "$TEST" = "b" ] && [ -n "$UE2_IP" ]; then
    docker exec gcs python3 /tools/c2probe.py client --dst "$UE2_IP" --rate 50 --size 100 --duration $((TRACE_S + 8)) \
      --out "$GRES/ue2_flow.csv" > "$OUT/ue2_flow.txt" 2>&1 &
    FLOW=$!
  fi
  wait "$CTL" || { r=$?; INVALID="$INVALID controller_rc=$r"; }
  wait "$PRB" || { r=$?; INVALID="$INVALID probe_rc=$r"; }
  [ -z "$FLOW" ] || wait "$FLOW" || { r=$?; INVALID="$INVALID ue2_flow_rc=$r"; }
  wait "$CAP" || true
  wait "$PLD" || true
  local RLF_AFTER; RLF_AFTER=$(rlf_count)
  echo "rlf_lines_before=$RLF_BEFORE rlf_lines_after=$RLF_AFTER" > "$OUT/rlf.txt"
  [ "$RLF_AFTER" -eq "$RLF_BEFORE" ] || FLAGS="$FLAGS radio_link_failure"
  "$ROOT/tools/run-meta.sh" --thermal > "$OUT/meta_fim.txt"
  [ "$(grep -c . "$OUT/probe.csv" 2>/dev/null || echo 0)" -gt 1000 ] || INVALID="$INVALID probe_csv_short"
  local LOSS; LOSS=$(grep -o 'loss=[0-9.]*%' "$OUT/probe.txt" | head -1 || true)
  echo "probe $LOSS" >> "$OUT/session.txt"
  {
    if [ -z "$INVALID" ]; then echo "instrument_valid=1"; else echo "instrument_valid=0"; fi
    echo "invalid_reasons=${INVALID# }"; echo "result_flags=${FLAGS# }"
  } > "$OUT/validity.txt"
  cat "$OUT/validity.txt"
  "$ROOT/tools/hash-results.sh" "$RUN" >/dev/null || true
  cleanup_run; trap - EXIT
  grep -q "instrument_valid=1" "$OUT/validity.txt"
}

for TEST in a b; do
  for K in $(seq 1 "$PAIRS"); do
    for ATTEMPT in "" b; do
      CTL="${PFX}_${TEST}_ctl_${K}${ATTEMPT}"; STEP="${PFX}_${TEST}_step_${K}${ATTEMPT}"
      okc=0; oks=0
      run_one "$CTL" "$TEST" ctl && okc=1 || true
      run_one "$STEP" "$TEST" step && oks=1 || true
      if [ "$okc$oks" = "11" ]; then echo "$TEST $K $CTL $STEP" >> "$RES/${PFX}_pairs.txt"; break; fi
      echo "### pair $TEST $K attempt '${ATTEMPT:-a}' invalid: renaming the invalid run(s) to DESCARTADA_<run>"
      for r in "$CTL:$okc" "$STEP:$oks"; do
        [ "${r##*:}" = 1 ] && continue
        mv "$RES/${r%%:*}" "$RES/DESCARTADA_${r%%:*}"
        [ ! -d "$ROOT/data/manifests/${r%%:*}" ] || mv "$ROOT/data/manifests/${r%%:*}" "$ROOT/data/manifests/DESCARTADA_${r%%:*}"
      done
      [ -n "$ATTEMPT" ] && echo "$TEST $K INVALID INVALID" >> "$RES/${PFX}_pairs.txt"
    done
  done
done
RUN_NAME="${PFX}_down_final" "$ROOT/compose/down.sh" >/dev/null 2>&1 || true
python3 "$ROOT/tools/m4a-stats.py" isolation "$RES" "$RES/${PFX}_pairs.txt" | tee "$RES/${PFX}_verdict.txt"
cp "$RES/${PFX}_verdict.txt" "$RES/${PFX}_pairs.txt" "$ROOT/data/manifests/"
echo "### $(date -Is) done"

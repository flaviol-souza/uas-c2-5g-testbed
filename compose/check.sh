#!/usr/bin/env bash
# check.sh — testbed checks. Exits with code != 0 if any check fails.
#  M1: containers, NG Setup, UPF without errors, PDU sessions
#  M2: topology (ue has no path to the GCS outside the 5G), C2 on the right session,
#      no NAT, no clear-text MAVLink on the ue eth0, MAVLink inside GTP-U
set -uo pipefail

# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
C2_POOL_PREFIX="${C2_POOL_PREFIX:-10.61.}"
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"   # image with tcpdump (gcs build)
FAIL=0
ok()   { echo "  [ok]   $*"; }
fail() { echo "  [FAIL] $*"; FAIL=1; }

echo "=== M1: core ==="
EXPECTED="mongodb nrf udr udm ausf nssf pcf chf amf smf upf webui ueransim cell ue drone gcs"
for c in $EXPECTED; do
  st=$(docker inspect -f '{{.State.Status}} {{.RestartCount}}' "$c" 2>/dev/null || echo "missing 0")
  [ "$st" = "running 0" ] || fail "container $c: $st (expected: running 0)"
done
[ "$FAIL" -eq 0 ] && ok "all $(wc -w <<<"$EXPECTED") expected containers exist, are running and have not restarted"
docker logs ueransim 2>&1 | grep -q "NG Setup Response received" && ok "NG Setup (gNB received the AMF response)" || fail "no NG Setup"
docker logs upf 2>&1 | grep -i -E "error" | tail -3
NPDU=$(docker logs ue 2>&1 | grep -c "PDU Session establishment is successful" || true)
[ "$NPDU" -eq 2 ] && ok "the UE 2 PDU sessions (PSI 1 and PSI 2)" || fail "UE PDU sessions: $NPDU (expected 2)"

echo "=== M2: topology ==="
# The ue and the GCS must not share any Docker network: the topology, not a route, guarantees the isolation.
UE_NETS=$(docker inspect ue -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}')
GCS_NETS=$(docker inspect gcs -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}')
COMMON=$(comm -12 <(tr ' ' '\n' <<<"$UE_NETS" | sort | grep .) <(tr ' ' '\n' <<<"$GCS_NETS" | sort | grep .))
[ -z "$COMMON" ] && ok "ue ($UE_NETS) and gcs ($GCS_NETS) share no network" || fail "ue and gcs share: $COMMON"
# Active test: forcing egress through eth0 must NOT reach the GCS.
if docker exec ue ping -I eth0 -c 2 -W 1 "$GCS_IP" >/dev/null 2>&1; then fail "ping through the ue eth0 reached the GCS"; else ok "ping forced through eth0 does not reach the GCS"; fi
# The GCS must not have an interface outside the dn.
docker exec gcs ip -4 -o addr show | grep -v -E ' lo |10\.100\.201\.' >/dev/null && fail "gcs has an interface outside the dn" || ok "gcs only on the dn"

echo "=== M2: C2 on the right session (pool ${C2_POOL_PREFIX}x) ==="
C2_IF=$(docker exec ue ip -4 -o addr show | awk -v p="$C2_POOL_PREFIX" '$2 ~ /^uesimtun/ && index($4,p)==1 {print $2; exit}')
[ -n "$C2_IF" ] && ok "C2 session on $C2_IF" || fail "no interface in the C2 pool"
docker exec ue ip route get "$GCS_IP" 2>/dev/null | grep -q "dev ${C2_IF:-x}" && ok "route ue -> GCS via $C2_IF" || fail "C2 outside the 5G"
docker exec upf iptables -t nat -C POSTROUTING -s 10.60.0.0/15 -d 10.100.201.0/24 -j ACCEPT 2>/dev/null && ok "UPF without NAT pool->dn" || fail "no-NAT rule missing on the UPF"

echo "=== M2: MAVLink only inside GTP-U (8 s capture) ==="
CAPDIR=$(mktemp -d)
cap() { # name, target network, interface, filter
  docker run --rm --net "$2" --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" 8 tcpdump -l -ni "$3" -q "$4" >"$CAPDIR/$1" 2>&1 &
}
cap ue_eth0 container:ue eth0 'udp port 14550 or udp port 18570'
cap ue_tun  container:ue "${C2_IF:-uesimtun0}" 'udp port 14550'
cap gtp     host any 'udp port 2152'
wait
n() { grep -c ' IP ' "$CAPDIR/$1" || true; }
[ "$(n ue_eth0)" -eq 0 ] && ok "0 clear-text MAVLink packets on the ue eth0" || fail "$(n ue_eth0) MAVLink packets on the ue eth0"
[ "$(n ue_tun)" -gt 0 ]  && ok "MAVLink on $C2_IF: $(n ue_tun) packets" || fail "no MAVLink on ${C2_IF:-tun}"
[ "$(n gtp)" -gt 0 ]     && ok "GTP-U (2152) on the host: $(n gtp) packets" || fail "no GTP-U"
rm -rf "$CAPDIR"

echo "=== M3: abstract radio only on the ran link ==="
RAN_IF=$(docker exec ueransim ip -4 -o addr show | awk 'index($4,"10.100.202.")==1 {print $2; exit}')
CORE_IF=$(docker exec ueransim ip -4 -o addr show | awk 'index($4,"10.100.200.")==1 {print $2; exit}')
SHAPED=$(docker exec ueransim tc qdisc show | awk '$2 ~ /^(htb|netem|tbf)$/ {print $5}' | sort -u | tr '\n' ' ')
BAD=""; for d in $SHAPED; do [ "$d" = "$RAN_IF" ] || [ "$d" = "ifb0" ] || BAD="$BAD $d"; done
[ -z "$BAD" ] && ok "tc on the gNB only on ${RAN_IF} (ran) and ifb0: [${SHAPED:-none}]" || fail "tc outside the ran link on the gNB:$BAD"
docker exec ueransim tc qdisc show dev "$CORE_IF" | grep -q -E "htb|netem|tbf" && fail "N3 ($CORE_IF, privnet) is shaped" || ok "N3 ($CORE_IF, privnet) without tc"
docker exec upf tc qdisc show 2>/dev/null | grep -q -E "htb|netem|tbf" && fail "UPF has tc" || ok "UPF without tc"
NONRLS=$(docker run --rm --net container:ueransim --cap-add NET_RAW --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" 4 tcpdump -ni "$RAN_IF" -q 'ip and not (udp port 4997)' 2>/dev/null | grep -c ' IP ' || true)
[ "$NONRLS" -eq 0 ] && ok "ran link only with RLS (0 non-RLS IP packets in 4 s)" || fail "$NONRLS non-RLS IP packets on the ran (e.g. Gazebo multicast)"

echo "=== Run configuration: CPU sets and telemetry profile ==="
# CPU sets must be exactly the requested ones (empty when pinning is off).
CPUSET_BAD=0
for c in ueransim cell ue gcs upf drone; do
  want="$C2_CPUSET_NET"; [ "$c" = "drone" ] && want="$C2_CPUSET_SIM"
  got=$(docker inspect -f '{{.HostConfig.CpusetCpus}}' "$c" 2>/dev/null || echo "?")
  if [ "$got" != "$want" ]; then fail "cpuset of $c is '$got', requested '$want'"; CPUSET_BAD=1; fi
done
[ "$CPUSET_BAD" -eq 0 ] && ok "cpusets as requested (net='${C2_CPUSET_NET:-none}', sim='${C2_CPUSET_SIM:-none}')"
# The telemetry profile applied by the drone must be the requested one.
WANT_PROFILE="${C2_TELEMETRY_PROFILE:-waypoints}"
GOT_PROFILE=$(docker exec drone sh -c 'head -1 /tmp/telemetry_profile.txt' 2>/dev/null | sed -n 's/^profile=\([^ ]*\).*/\1/p')
[ "$GOT_PROFILE" = "$WANT_PROFILE" ] && ok "telemetry profile '$GOT_PROFILE'" \
  || fail "telemetry profile applied '${GOT_PROFILE:-none}', requested '$WANT_PROFILE'"

echo "=== CPU power mode ==="
if "$C2_ROOT/host/perf-mode.sh" verify >/dev/null 2>&1; then ok "performance governor and deep C-states disabled"
elif [ "${C2_REQUIRE_PERF:-0}" = "1" ]; then fail "perf-mode not applied (C2_REQUIRE_PERF=1): run host/perf-mode.sh set"
else echo "  [warn] perf-mode NOT applied: the mode is recorded in the metadata (tools/run-meta.sh); to measure, use C2_PERF_MODE=1"; fi

echo
[ "$FAIL" -eq 0 ] && echo "ALL OK" || { echo "FAILED"; exit 1; }

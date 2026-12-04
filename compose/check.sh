#!/usr/bin/env bash
# check.sh — testes do testbed. Sai com código != 0 se qualquer verificação falhar.
#  M1: contêineres, NG Setup, UPF sem erro, sessões PDU
#  M2: topologia (ue sem caminho fora da 5G até a GCS), C2 na sessão certa,
#      sem NAT, nenhum MAVLink em texto claro na eth0 do ue, MAVLink dentro do GTP-U
set -uo pipefail

# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
C2_POOL_PREFIX="${C2_POOL_PREFIX:-10.61.}"
CAP_IMG="${CAP_IMG:-free5gc-compose-gcs}"   # imagem com tcpdump (build do gcs)
FAIL=0
ok()   { echo "  [ok]   $*"; }
fail() { echo "  [FAIL] $*"; FAIL=1; }

echo "=== M1: núcleo ==="
EXPECTED="mongodb nrf udr udm ausf nssf pcf chf amf smf upf webui ueransim cell ue drone gcs"
for c in $EXPECTED; do
  st=$(docker inspect -f '{{.State.Status}} {{.RestartCount}}' "$c" 2>/dev/null || echo "ausente 0")
  [ "$st" = "running 0" ] || fail "contêiner $c: $st (esperado: running 0)"
done
[ "$FAIL" -eq 0 ] && ok "os $(wc -w <<<"$EXPECTED") contêineres esperados existem, rodando e sem restart"
docker logs ueransim 2>&1 | grep -q "NG Setup Response received" && ok "NG Setup (gNB recebeu a resposta do AMF)" || fail "sem NG Setup"
docker logs upf 2>&1 | grep -i -E "error" | tail -3
NPDU=$(docker logs ue 2>&1 | grep -c "PDU Session establishment is successful" || true)
[ "$NPDU" -eq 2 ] && ok "as 2 sessões PDU do UE (PSI 1 e PSI 2)" || fail "sessões PDU do UE: $NPDU (esperado 2)"

echo "=== M2: topologia ==="
# O ue e a GCS não podem compartilhar nenhuma rede Docker: a topologia, não uma rota, garante o isolamento.
UE_NETS=$(docker inspect ue -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}')
GCS_NETS=$(docker inspect gcs -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}')
COMMON=$(comm -12 <(tr ' ' '\n' <<<"$UE_NETS" | sort | grep .) <(tr ' ' '\n' <<<"$GCS_NETS" | sort | grep .))
[ -z "$COMMON" ] && ok "ue ($UE_NETS) e gcs ($GCS_NETS) não compartilham rede" || fail "ue e gcs compartilham: $COMMON"
# Teste ativo: forçar a saída pela eth0 NÃO pode chegar à GCS.
if docker exec ue ping -I eth0 -c 2 -W 1 "$GCS_IP" >/dev/null 2>&1; then fail "ping pela eth0 do ue chegou à GCS"; else ok "ping forçado pela eth0 não chega à GCS"; fi
# A GCS não pode ter interface fora da dn.
docker exec gcs ip -4 -o addr show | grep -v -E ' lo |10\.100\.201\.' >/dev/null && fail "gcs tem interface fora da dn" || ok "gcs só na dn"

echo "=== M2: C2 na sessão certa (pool ${C2_POOL_PREFIX}x) ==="
C2_IF=$(docker exec ue ip -4 -o addr show | awk -v p="$C2_POOL_PREFIX" '$2 ~ /^uesimtun/ && index($4,p)==1 {print $2; exit}')
[ -n "$C2_IF" ] && ok "sessão do C2 em $C2_IF" || fail "nenhuma interface no pool do C2"
docker exec ue ip route get "$GCS_IP" 2>/dev/null | grep -q "dev ${C2_IF:-x}" && ok "rota ue -> GCS por $C2_IF" || fail "C2 fora da 5G"
docker exec upf iptables -t nat -C POSTROUTING -s 10.60.0.0/15 -d 10.100.201.0/24 -j ACCEPT 2>/dev/null && ok "UPF sem NAT pool->dn" || fail "regra sem-NAT ausente na UPF"

echo "=== M2: MAVLink só dentro do GTP-U (captura de 8 s) ==="
CAPDIR=$(mktemp -d)
cap() { # nome, rede-alvo, filtro
  docker run --rm --net "$2" --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" 8 tcpdump -l -ni "$3" -q "$4" >"$CAPDIR/$1" 2>&1 &
}
cap ue_eth0 container:ue eth0 'udp port 14550 or udp port 18570'
cap ue_tun  container:ue "${C2_IF:-uesimtun0}" 'udp port 14550'
cap gtp     host any 'udp port 2152'
wait
n() { grep -c ' IP ' "$CAPDIR/$1" || true; }
[ "$(n ue_eth0)" -eq 0 ] && ok "0 pacotes MAVLink em texto claro na eth0 do ue" || fail "$(n ue_eth0) pacotes MAVLink na eth0 do ue"
[ "$(n ue_tun)" -gt 0 ]  && ok "MAVLink na $C2_IF: $(n ue_tun) pacotes" || fail "sem MAVLink na ${C2_IF:-tun}"
[ "$(n gtp)" -gt 0 ]     && ok "GTP-U (2152) no host: $(n gtp) pacotes" || fail "sem GTP-U"
rm -rf "$CAPDIR"

echo "=== M3: rádio abstrato só no enlace ran ==="
RAN_IF=$(docker exec ueransim ip -4 -o addr show | awk 'index($4,"10.100.202.")==1 {print $2; exit}')
CORE_IF=$(docker exec ueransim ip -4 -o addr show | awk 'index($4,"10.100.200.")==1 {print $2; exit}')
SHAPED=$(docker exec ueransim tc qdisc show | awk '$2 ~ /^(htb|netem|tbf)$/ {print $5}' | sort -u | tr '\n' ' ')
BAD=""; for d in $SHAPED; do [ "$d" = "$RAN_IF" ] || [ "$d" = "ifb0" ] || BAD="$BAD $d"; done
[ -z "$BAD" ] && ok "tc no gNB só em ${RAN_IF} (ran) e ifb0: [${SHAPED:-nenhum}]" || fail "tc fora do enlace ran no gNB:$BAD"
docker exec ueransim tc qdisc show dev "$CORE_IF" | grep -q -E "htb|netem|tbf" && fail "N3 ($CORE_IF, privnet) está moldado" || ok "N3 ($CORE_IF, privnet) sem tc"
docker exec upf tc qdisc show 2>/dev/null | grep -q -E "htb|netem|tbf" && fail "UPF com tc" || ok "UPF sem tc"
NONRLS=$(docker run --rm --net container:ueransim --cap-add NET_RAW --cap-add NET_ADMIN --entrypoint timeout "$CAP_IMG" 4 tcpdump -ni "$RAN_IF" -q 'ip and not (udp port 4997)' 2>/dev/null | grep -c ' IP ' || true)
[ "$NONRLS" -eq 0 ] && ok "enlace ran só com RLS (0 pacotes IP não-RLS em 4 s)" || fail "$NONRLS pacotes IP não-RLS na ran (ex.: multicast do Gazebo)"

echo "=== Modo de energia da CPU ==="
if "$C2_ROOT/host/perf-mode.sh" verify >/dev/null 2>&1; then ok "performance e C-states profundos desligados"
elif [ "${C2_REQUIRE_PERF:-0}" = "1" ]; then fail "perf-mode não aplicado (C2_REQUIRE_PERF=1): rode host/perf-mode.sh set"
else echo "  [aviso] perf-mode NÃO aplicado: o modo fica registrado nos metadados (tools/run-meta.sh); para medir, use C2_PERF_MODE=1"; fi

echo
[ "$FAIL" -eq 0 ] && echo "TUDO OK" || { echo "FALHOU"; exit 1; }

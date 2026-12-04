#!/usr/bin/env bash
# pcap-mavlink-summary.sh <run> — prova que o MAVLink viajou dentro do GTP-U.
#
# Lê results/<run>/gtp_mavlink.pcap com o tshark da imagem da GCS (-d udp.port==2152,gtp),
# conta pacotes GTP-U e TEIDs, extrai o payload UDP INTERNO e decodifica com pymavlink.
# (O tshark da imagem não traz o dissector MAVLink; por isso a decodificação final é do pymavlink.)
# Saída: results/<run>/mavlink_in_gtp.txt
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:?uso: pcap-mavlink-summary.sh <run>}"
PCAP="/results/$RUN/gtp_mavlink.pcap"
[ -f "$ROOT/results/$RUN/gtp_mavlink.pcap" ] || { echo "sem pcap em results/$RUN" >&2; exit 1; }

{
  echo "# pcap: results/$RUN/gtp_mavlink.pcap"
  echo "# tshark: $(docker exec gcs tshark --version | head -1)"
  echo "## TEIDs (pacotes GTP-U por TEID)"
  docker exec gcs sh -c "tshark -r $PCAP -d udp.port==2152,gtp -Y gtp -T fields -e gtp.teid 2>/dev/null | sort | uniq -c"
  echo "## fluxos internos (ip origem/destino, portas UDP internas)"
  docker exec gcs sh -c "tshark -r $PCAP -d udp.port==2152,gtp -Y gtp -T fields -e ip.src -e ip.dst -e udp.srcport -e udp.dstport -E occurrence=l 2>/dev/null | sort | uniq -c | sort -rn | head -6"
  docker exec gcs sh -c "tshark -r $PCAP -d udp.port==2152,gtp -Y gtp -T fields -e ip.src -e udp.dstport -e udp.payload -E occurrence=l -E separator=, 2>/dev/null > /tmp/inner.txt"
  echo "## MAVLink decodificado do payload interno (drone -> GCS, UDP/14550)"
  docker exec -i gcs python3 - <<'EOF'
import collections
from pymavlink import mavutil
m = mavutil.mavlink.MAVLink(None)
m.robust_parsing = True
cnt, magic, tot = collections.Counter(), collections.Counter(), 0
for line in open('/tmp/inner.txt'):
    src, port, pl = (line.rstrip('\n').split(',') + ['', '', ''])[:3]
    if port != '14550' or not pl:
        continue
    b = bytes.fromhex(pl.replace(':', ''))
    tot += 1
    magic[hex(b[0])] += 1
    for msg in m.parse_buffer(b) or []:
        cnt[msg.get_type()] += 1
print(f"pacotes internos para :14550 = {tot}; primeiro byte (0xfd = MAVLink v2): {dict(magic)}")
print(f"mensagens decodificadas = {sum(cnt.values())}")
for k, v in cnt.most_common(10):
    print(f"  {v:6d} {k}")
EOF
  docker exec gcs rm -f /tmp/inner.txt
} | tee "$ROOT/results/$RUN/mavlink_in_gtp.txt"

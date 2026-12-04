#!/usr/bin/env bash
# pcap-mavlink-summary.sh <run> — proves that MAVLink travelled inside GTP-U.
#
# Reads results/<run>/gtp_mavlink.pcap with the tshark of the GCS image (-d udp.port==2152,gtp),
# counts GTP-U packets and TEIDs, extracts the INNER UDP payload and decodes it with pymavlink.
# (The image's tshark has no MAVLink dissector; hence the final decoding is done by pymavlink.)
# Output: results/<run>/mavlink_in_gtp.txt
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:?usage: pcap-mavlink-summary.sh <run>}"
PCAP="/results/$RUN/gtp_mavlink.pcap"
[ -f "$ROOT/results/$RUN/gtp_mavlink.pcap" ] || { echo "no pcap in results/$RUN" >&2; exit 1; }

{
  echo "# pcap: results/$RUN/gtp_mavlink.pcap"
  echo "# tshark: $(docker exec gcs tshark --version | head -1)"
  echo "## TEIDs (GTP-U packets per TEID)"
  docker exec gcs sh -c "tshark -r $PCAP -d udp.port==2152,gtp -Y gtp -T fields -e gtp.teid 2>/dev/null | sort | uniq -c"
  echo "## inner flows (source/destination ip, inner UDP ports)"
  docker exec gcs sh -c "tshark -r $PCAP -d udp.port==2152,gtp -Y gtp -T fields -e ip.src -e ip.dst -e udp.srcport -e udp.dstport -E occurrence=l 2>/dev/null | sort | uniq -c | sort -rn | head -6"
  docker exec gcs sh -c "tshark -r $PCAP -d udp.port==2152,gtp -Y gtp -T fields -e ip.src -e udp.dstport -e udp.payload -E occurrence=l -E separator=, 2>/dev/null > /tmp/inner.txt"
  echo "## MAVLink decoded from the inner payload (drone -> GCS, UDP/14550)"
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
print(f"inner packets to :14550 = {tot}; first byte (0xfd = MAVLink v2): {dict(magic)}")
print(f"decoded messages = {sum(cnt.values())}")
for k, v in cnt.most_common(10):
    print(f"  {v:6d} {k}")
EOF
  docker exec gcs rm -f /tmp/inner.txt
} | tee "$ROOT/results/$RUN/mavlink_in_gtp.txt"

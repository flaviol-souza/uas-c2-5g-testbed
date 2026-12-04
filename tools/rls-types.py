#!/usr/bin/env python3
"""rls-types.py <ran_frames.tsv> — conta quadros RLS por origem, tipo e tamanho.
Tipos (UERANSIM src/lib/rls/rls_pdu.hpp): 4=HEARTBEAT 5=HEARTBEAT_ACK 6=PDU_TRANSMISSION 7=PDU_TRANSMISSION_ACK.
"""
import collections
import sys

cnt = collections.Counter()
for line in open(sys.argv[1]):
    p = line.rstrip("\n").split("\t")
    if len(p) < 4 or not p[3]:
        continue
    b = bytes.fromhex(p[3].replace(":", ""))
    cnt[(p[1], b[4], len(b))] += 1
print("origem          tipo_RLS  bytes_udp  pacotes  (4=HEARTBEAT 5=HEARTBEAT_ACK 6=PDU_TRANSMISSION 7=PDU_ACK)")
for (src, t, n), v in sorted(cnt.items(), key=lambda x: -x[1])[:10]:
    print(f"{src:14s} {t:3d} {n:6d} {v:7d}")

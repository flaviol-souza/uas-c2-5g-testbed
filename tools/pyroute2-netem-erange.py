#!/usr/bin/env python3
"""pyroute2-netem-erange.py — exemplo mínimo: o pyroute2 falha ao mudar a taxa de um netem.

Precisa de NET_ADMIN e de uma interface descartável. Uso (num contêiner):
  ip link add d0 type dummy && ip link set d0 up
  tc qdisc add dev d0 root handle 10: netem rate 1mbit limit 50
  python3 pyroute2-netem-erange.py d0
Esperado: a taxa passa a 100 kbit (como faz `tc qdisc change dev d0 root handle 10: netem rate 100kbit limit 50`).
Observado (pyroute2 0.9.5, kernel 6.8): NetlinkError (34, 'Numerical result out of range').
"""
import sys

import pyroute2
from pyroute2 import IPRoute

dev = sys.argv[1] if len(sys.argv) > 1 else "d0"
print("pyroute2", pyroute2.__version__)
ipr = IPRoute()
idx = ipr.link_lookup(ifname=dev)[0]
for op in ("change", "replace"):
    for kw in ({"rate": "100kbit", "limit": 50}, {"rate": "100kbit"}, {"rate": "100kbit", "delay": 0, "limit": 50}):
        try:
            ipr.tc(op, "netem", index=idx, handle="10:", **kw)
            print(f"{op} {kw}: ok")
        except Exception as e:
            print(f"{op} {kw}: {type(e).__name__} {e}")

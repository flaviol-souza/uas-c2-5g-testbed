# Draft issue for pyroute2 (not posted)

**Title:** `tc("change"/"replace", "netem", rate=...)` fails with `NetlinkError (34, 'Numerical result out of range')`; iproute2 `tc qdisc change` works

**Versions:** pyroute2 0.9.5 and 0.9.7 (latest on PyPI, 2026-12-04); Linux 6.8.0-149-generic (Ubuntu 22.04 HWE); iproute2 6.15.0; Python 3.12 (`python:3.12-slim`).

**Reproduction** (needs `CAP_NET_ADMIN`; uses a throwaway dummy interface):

```bash
ip link add d0 type dummy && ip link set d0 up
tc qdisc add dev d0 root handle 10: netem rate 1mbit limit 50
python3 pyroute2-netem-erange.py d0        # script below
tc qdisc change dev d0 root handle 10: netem rate 100kbit limit 50   # works
```

```python
from pyroute2 import IPRoute
ipr = IPRoute()
idx = ipr.link_lookup(ifname="d0")[0]
ipr.tc("change", "netem", index=idx, handle="10:", rate="100kbit", limit=50)
```

**Observed:** every combination below raises `NetlinkError (34, 'Numerical result out of range')`, for both `change` and `replace`:
`{rate, limit}`, `{rate}`, `{rate, delay=0, limit}`. The qdisc keeps its old rate (`tc qdisc show` still reports `rate 1Mbit`).

**Expected:** the rate becomes 100 kbit, as with `tc qdisc change`.

**Script:** `tools/pyroute2-netem-erange.py` in this repository (prints the version and the result of each call).

**Not investigated:** which attribute the kernel rejects. A guess to check: `get_rate()` in `pyroute2/netlink/rtnl/tcmsg/common.py` returns `bits / 8` as a float, and the netem options may then be packed with a value or field the kernel's `netem_change()` rejects with `-ERANGE`.

**Workaround used in the testbed:** call the `tc` CLI (`tools/cellctl.py`, `apply()`).

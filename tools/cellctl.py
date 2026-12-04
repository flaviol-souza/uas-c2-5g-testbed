#!/usr/bin/env python3
"""cellctl.py — cell controller (M3): the abstract "radio" on the gNB node.
(Uses the tc CLI: pyroute2 0.9.5 fails with ERANGE on netem rate changes; see apply().)

Model: one cell = one queue class on the gNB `ran` link (K cells, M4a).
  Downlink: HTB on the egress of the gNB interface on the `ran` network (class 1:<100+n> = cell n),
            leaf `netem rate R limit N`; each UE is placed in its serving cell's class by a filter
            on the UE IP as DESTINATION (prio 10+i, one filter per UE).
  Uplink  : the ingress of that interface is redirected (mirred) to ifb0, with the same
            class structure (2:<100+n>) and a netem leaf; the ifb0 filter of each UE matches its
            IP as SOURCE (prio 10+i).
  Cells do not borrow from each other: every cell class has rate = ceil (1 Gb/s, never the limit),
  so no class can take capacity from a sibling; the netem leaf models serialization and queueing
  (HTB alone does not delay an isolated packet: see tools/overhead.md). Classes: <root>:1 (total),
  <root>:20 (RLS control, outside every cell), <root>:30 (default), <root>:<100+n> (cell n).
  Class numbers are hexadecimal in tc; the code uses the same string everywhere.
  Only the `ran` link is shaped; N3 (GTP-U, privnet) never is. Only RLS (UDP/4997) enters the classes:
  non-RLS traffic in the UE namespace (Gazebo, multicast) is not radio and is not shaped.

Subcommands (run in the `cell` container, gNB netns):
  setup    --ue-ip IP[@CELL] (repeatable; default cell 1) [--cells K] [--queue-limit 50]
           [--rate-down BPS] [--rate-up BPS]       (the rates apply to every cell)
  run      --trace CSV --duration S [--dt 0.1] [--cell N] --out CSV   (trace-driven controller)
           [--cell-trace N:CSV:OUT ...]    more cells in the same loop (one tc update per cell per change)
  teardown
  show

Trace (CSV): t_s,down_bps,up_bps — piecewise constant, valid from t_s on.

Self-check: `run` measures the update rate actually achieved and exits with code 3
if it deviates by more than --tol (5%) from the requested one (1/dt). Clock: CLOCK_MONOTONIC.
"""
import argparse
import csv
import subprocess
import sys
import time

RAN_PREFIX = "10.100.202."
LINK_RATE = "1gbit"          # HTB ceiling: never limits; the leaf netem does the limiting
RLS_PORT = 4997              # only RLS is the "radio"; the rest of the ran is NOT shaped
MIN_RATE_BPS = 100_000        # M3 floor (see tools/overhead.md)
# RLS control (heartbeat 4, heartbeat ack 5, PDU ack 7, RRC PDU = type 6 with pduType 1) is an
# emulator artifact: in "bypass" mode it goes to its own class OUTSIDE the data serializer (it does
# not queue with the C2) and its average rate is subtracted from the data capacity. Rates measured in the
# captures of results/m3_rep_2026-12-04_{1..5} (tools/overhead.md, Revision 2).
CTRL_BPS_DOWN = 645           # heartbeat ack 59 B/s + MIB 71 B and SIB1 156 B every 10 s
CTRL_BPS_UP = 525             # heartbeat 67 B/s
RLS_TYPE_AT = 32              # offset of the RLS type from the IP header (20 B IP + 8 B UDP + 4)
RLS_PDUTYPE_AT = 41           # offset of pduType (type 6)
clock = time.monotonic_ns


def sh(*args, check=True):
    r = subprocess.run(args, capture_output=True, text=True)
    if check and r.returncode != 0:
        sys.exit(f"failed: {' '.join(args)}\n{r.stderr.strip()}")
    return r.stdout


def ran_iface():
    for line in sh("ip", "-4", "-o", "addr", "show").splitlines():
        f = line.split()
        if f[3].startswith(RAN_PREFIX):
            return f[1]
    sys.exit(f"no interface with IP {RAN_PREFIX}x in this namespace")


def netem_args(bps, limit):
    return ["netem", "rate", f"{int(bps)}bit", "limit", str(limit)]


def data_rate(bps, ctrl_bps, mode):
    return int(bps - ctrl_bps) if mode == "bypass" else int(bps)


def control_filters(dev, parent, flow, base):
    """Classify RLS control into `flow` (prio 1, before the data filter, prio 2)."""
    for t in ("0x04", "0x05", "0x07"):
        sh("tc", "filter", "add", "dev", dev, "protocol", "ip", "parent", parent, "prio", "1",
           "u32", *base, "match", "u8", t, "0xff", "at", str(RLS_TYPE_AT), "flowid", flow)
    sh("tc", "filter", "add", "dev", dev, "protocol", "ip", "parent", parent, "prio", "1",
       "u32", *base, "match", "u8", "0x06", "0xff", "at", str(RLS_TYPE_AT),
       "match", "u8", "0x01", "0xff", "at", str(RLS_PDUTYPE_AT), "flowid", flow)


def cell_class(n):
    return str(100 + n)


def cell_handle(root, n):
    """netem handle of cell n: down (root 1) 11..19, up (root 2) 21..29 -> K <= 9."""
    return f"{root * 10 + n}:"


def build_tree(dev, root, bps, limit, cells):
    """root = HTB 'handle' (1 or 2). Classes: root:1 (total), root:20 (RLS control, no netem),
    root:30 (default), root:<100+n> (cell n, data, with a netem leaf). rate = ceil in every class."""
    total = f"{cells}gbit"
    sh("tc", "qdisc", "replace", "dev", dev, "root", "handle", f"{root}:", "htb", "default", "30")
    sh("tc", "class", "replace", "dev", dev, "parent", f"{root}:", "classid", f"{root}:1",
       "htb", "rate", total, "ceil", total)
    for cid in ["20", "30"] + [cell_class(n) for n in range(1, cells + 1)]:
        sh("tc", "class", "replace", "dev", dev, "parent", f"{root}:1", "classid", f"{root}:{cid}",
           "htb", "rate", LINK_RATE, "ceil", LINK_RATE)
    for n in range(1, cells + 1):
        sh("tc", "qdisc", "replace", "dev", dev, "parent", f"{root}:{cell_class(n)}",
           "handle", cell_handle(root, n), *netem_args(bps, limit))


def parse_ue(spec, cells):
    ip, _, c = spec.partition("@")
    n = int(c) if c else 1
    if not 1 <= n <= cells:
        sys.exit(f"UE {ip}: cell {n} outside 1..{cells}")
    return ip, n


def setup(a):
    dev = ran_iface()
    if not 1 <= a.cells <= 9:
        sys.exit("--cells must be 1..9")
    ues = [parse_ue(u, a.cells) for u in a.ue_ip]
    teardown(None, quiet=True)   # idempotent: always starts from a clean tree
    down = data_rate(a.rate_down, CTRL_BPS_DOWN, a.control)
    up = data_rate(a.rate_up, CTRL_BPS_UP, a.control)
    # Downlink
    build_tree(dev, 1, down, a.queue_limit, a.cells)
    # Uplink: ifb0
    if "ifb0" not in sh("ip", "-o", "link", "show"):
        sh("ip", "link", "add", "ifb0", "type", "ifb")
    sh("ip", "link", "set", "ifb0", "up")
    build_tree("ifb0", 2, up, a.queue_limit, a.cells)
    if a.control == "bypass":
        control_filters("ifb0", "2:", "2:20", [])
    sh("tc", "qdisc", "replace", "dev", dev, "ingress")
    for i, (ip, n) in enumerate(ues):
        prio = str(10 + i)
        dl_base = ["match", "ip", "dst", f"{ip}/32", "match", "ip", "protocol", "17", "0xff",
                   "match", "ip", "sport", str(RLS_PORT), "0xffff"]
        if a.control == "bypass":
            control_filters(dev, "1:", "1:20", dl_base)
        sh("tc", "filter", "add", "dev", dev, "protocol", "ip", "parent", "1:", "prio", prio,
           "u32", *dl_base, "flowid", f"1:{cell_class(n)}")
        sh("tc", "filter", "add", "dev", "ifb0", "protocol", "ip", "parent", "2:", "prio", prio,
           "u32", "match", "ip", "src", f"{ip}/32", "flowid", f"2:{cell_class(n)}")
        sh("tc", "filter", "replace", "dev", dev, "parent", "ffff:", "protocol", "ip", "prio", prio,
           "u32", "match", "ip", "src", f"{ip}/32", "match", "ip", "protocol", "17", "0xff",
           "match", "ip", "dport", str(RLS_PORT), "0xffff",
           "action", "mirred", "egress", "redirect", "dev", "ifb0")
    print(f"ok: dev={dev} cells={a.cells} ues={','.join(f'{ip}@{n}' for ip, n in ues)} control={a.control} "
          f"nominal down={a.rate_down} up={a.rate_up} bit/s data down={down} up={up} bit/s "
          f"limit={a.queue_limit} pkts")


def teardown(_, quiet=False):
    dev = ran_iface()
    sh("tc", "qdisc", "del", "dev", dev, "root", check=False)
    sh("tc", "qdisc", "del", "dev", dev, "ingress", check=False)
    sh("ip", "link", "del", "ifb0", check=False)
    if not quiet:
        print("tc removed from", dev, "and ifb0")


def show(_):
    dev = ran_iface()
    for d in (dev, "ifb0"):
        print(f"== {d}")
        print(sh("tc", "-s", "qdisc", "show", "dev", d, check=False).strip())
    print("== all interfaces with a non-default qdisc")
    print(sh("tc", "qdisc", "show").strip())


def load_trace(path):
    rows = []
    with open(path) as f:
        for r in csv.DictReader(f):
            rows.append((float(r["t_s"]), int(r["down_bps"]), int(r["up_bps"])))
    rows.sort()
    if not rows or rows[0][0] != 0:
        sys.exit("the trace must start at t_s=0")
    return rows


def value_at(rows, t):
    cur = rows[0]
    for r in rows:
        if r[0] <= t:
            cur = r
        else:
            break
    return cur[1], cur[2]


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def run(a):
    # Cells driven by this controller: the primary one (--trace/--cell/--out) and any --cell-trace N:CSV:OUT.
    drive = []
    if a.trace:
        drive.append((a.cell, a.trace, a.out))
    for spec in a.cell_trace or []:
        n, trace, out = spec.split(":", 2)
        drive.append((int(n), trace, out))
    if not drive:
        sys.exit("run needs --trace/--out or at least one --cell-trace N:CSV:OUT")
    if len({n for n, _, _ in drive}) != len(drive):
        sys.exit("a cell may be driven by only one trace")
    cells = []
    for n, trace, out in drive:
        rows = load_trace(trace)
        for _, d, u in rows:
            if d < MIN_RATE_BPS or u < MIN_RATE_BPS:
                sys.exit(f"rate below the floor of {MIN_RATE_BPS} b/s (risk of losing RLS heartbeats)")
        cells.append({"n": n, "rows": rows, "out": out, "prev": None, "log": []})
    dev = ran_iface()

    def apply(ifname, parent, handle, bps):
        # tc CLI, not pyroute2: pyroute2 0.9.5 returns ERANGE (34) on ANY netem rate change
        # on this kernel (tested: change/replace, with/without limit/delay); the CLI works.
        sh("tc", "qdisc", "change", "dev", ifname, "parent", parent, "handle", handle,
           *netem_args(bps, a.queue_limit))

    n_ticks = int(a.duration / a.dt)
    dt_ns = int(a.dt * 1e9)
    t0 = clock() + 200_000_000
    for k in range(n_ticks):
        due = t0 + k * dt_ns
        while True:
            rem = due - clock()
            if rem <= 0:
                break
            time.sleep(min(rem / 1e9, 0.005) if rem > 2_000_000 else 0)
        actual = clock()
        for c in cells:
            down, up = value_at(c["rows"], k * a.dt)
            down_eff = data_rate(down, CTRL_BPS_DOWN, a.control)
            up_eff = data_rate(up, CTRL_BPS_UP, a.control)
            applied = 0
            call_us = 0.0
            if (down, up) != c["prev"]:
                c0 = clock()
                apply(dev, f"1:{cell_class(c['n'])}", cell_handle(1, c["n"]), down_eff)
                apply("ifb0", f"2:{cell_class(c['n'])}", cell_handle(2, c["n"]), up_eff)
                call_us = (clock() - c0) / 1e3
                applied = 1
                c["prev"] = (down, up)
            c["log"].append((k, due, actual, down, up, applied, call_us, down_eff, up_eff))

    log = cells[0]["log"]
    span = (log[-1][2] - log[0][2]) / 1e9
    got = (n_ticks - 1) / span if span > 0 else float("inf")
    want = 1.0 / a.dt
    dev_rate = abs(got - want) / want
    late = [(r[2] - r[1]) / 1e6 for r in log]
    calls = [r[6] for c in cells for r in c["log"] if r[5]]
    for c in cells:
        with open(c["out"], "w") as f:
            f.write("tick,due_ns,actual_ns,down_bps,up_bps,applied,call_us,down_eff_bps,up_eff_bps\n")
            for r in c["log"]:
                f.write(",".join(str(x) for x in r) + "\n")
    print(f"CONTROLLER: ticks={n_ticks} dt={a.dt}s duration={span:.2f}s achieved_rate={got:.3f}Hz (requested {want:.3f}) "
          f"deviation={100 * dev_rate:.2f}% tick_delay p99={pct(late, 99):.3f} max={max(late):.3f} ms "
          f"| changes_applied={len(calls)} call p99={pct(calls, 99) if calls else 0:.0f} us "
          f"| queue_limit={a.queue_limit} pkts | control={a.control} | cells={','.join(str(c['n']) for c in cells)} "
          f"| t0_monotonic_ns={t0}")
    if dev_rate > a.tol:
        print(f"ERROR: update rate {got:.3f} Hz deviates {100 * dev_rate:.1f}% from the requested one; run INVALID.",
              file=sys.stderr)
        sys.exit(3)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("setup")
    s.add_argument("--ue-ip", required=True, action="append", metavar="IP[@CELL]")
    s.add_argument("--cells", type=int, default=1)
    s.add_argument("--queue-limit", type=int, default=50)
    s.add_argument("--rate-down", type=int, default=100_000_000)
    s.add_argument("--rate-up", type=int, default=100_000_000)
    s.add_argument("--control", choices=("bypass", "shared"), default="bypass",
                   help="bypass: RLS control outside the data queue, rate subtracted; shared: old model")
    r = sub.add_parser("run")
    r.add_argument("--trace", help="trace of the primary cell (--cell); stats and the self-check use this cell")
    r.add_argument("--cell-trace", action="append", metavar="N:CSV:OUT",
                   help="trace and log of one more cell, driven in the same loop (repeatable)")
    r.add_argument("--duration", type=float, required=True)
    r.add_argument("--dt", type=float, default=0.1)
    r.add_argument("--queue-limit", type=int, default=50)
    r.add_argument("--cell", type=int, default=1, help="cell whose capacity the trace drives")
    r.add_argument("--tol", type=float, default=0.05)
    r.add_argument("--control", choices=("bypass", "shared"), default="bypass")
    r.add_argument("--out", help="log of the primary cell")
    sub.add_parser("teardown")
    sub.add_parser("show")
    a = p.parse_args()
    {"setup": setup, "run": run, "teardown": teardown, "show": show}[a.cmd](a)

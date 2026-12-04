#!/usr/bin/env python3
"""c2probe.py — application-layer C2 delay probe (thesis KPI).

UDP echo between the GCS (client) and the drone (server) at a FIXED rate, with a
configurable packet size (TS 22.125: ~100 B for "steer to waypoints", 24 B for
"direct stick"). 24 B header: seq u32 | t_send u64 | t_srv_rx u64 | proc_ns u32.

Clock: CLOCK_MONOTONIC (time.monotonic_ns). It is a single clock for all containers
(same kernel), so the GCS->drone and drone->GCS delays are each valid on their own,
and it does not suffer NTP jumps in the middle of a measurement. It is NOT comparable
to wall-clock time.

Self-check (mandatory): at the end, the client computes the send rate actually
achieved and EXITS WITH AN ERROR (code 3) if it deviates by more than --tol (5%) from
the requested one. The lack of this check let a baseline measured in a burst instead
of at 25 Hz go unnoticed (see logbook, correction of 2026-12-04).

  server (on the drone):  c2probe.py server [--port 14999]
  client (on the GCS):    c2probe.py client --dst 10.61.0.1 --rate 25 --size 100 --duration 200 --out /results/x.csv
  calibration (loopback, same namespace): server and client with --dst 127.0.0.1
CSV: seq,t_send_ns,t_srv_rx_ns,t_recv_ns,proc_ns  (lost: empty fields)
"""
import argparse
import select
import socket
import struct
import sys
import time

HDR = struct.Struct("!IQQI")  # 24 bytes
clock = time.monotonic_ns


def server(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("0.0.0.0", port))
    print(f"[c2probe] server on 0.0.0.0:{port}", flush=True)
    while True:
        data, addr = s.recvfrom(2048)
        t_rx = clock()
        if len(data) < HDR.size:
            continue
        seq, t_send, _, _ = HDR.unpack_from(data)
        proc = clock() - t_rx
        s.sendto(HDR.pack(seq, t_send, t_rx, min(proc, 0xFFFFFFFF)) + data[HDR.size:], addr)


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def client(a):
    if a.size < HDR.size:
        sys.exit(f"minimum --size is {HDR.size}")
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setblocking(False)
    s.connect((a.dst, a.port))
    n = int(a.rate * a.duration)
    period_ns = int(1e9 / a.rate)
    rows = {}
    pad = b"\0" * (a.size - HDR.size)

    def drain_until(deadline_ns):
        """Read everything that arrives until the deadline; returns only AFTER the deadline."""
        while True:
            remaining = (deadline_ns - clock()) / 1e9
            r, _, _ = select.select([s], [], [], max(0.0, remaining))
            if r:
                while True:
                    try:
                        d = s.recv(2048)
                    except (BlockingIOError, ConnectionRefusedError):
                        break
                    t_recv = clock()
                    if len(d) < HDR.size:
                        continue
                    seq, t_send, t_rx, proc = HDR.unpack_from(d)
                    if seq < n and seq not in rows:
                        rows[seq] = (t_send, t_rx, t_recv, proc)
            if remaining <= 0:
                return

    t0 = clock() + 100_000_000  # starts 100 ms ahead
    sent_at = []
    due_at = []
    for i in range(n):
        due = t0 + i * period_ns
        drain_until(due)
        ts = clock()
        try:
            s.send(HDR.pack(i, ts, 0, 0) + pad)
        except OSError:
            pass  # counts as a loss
        sent_at.append(ts)
        due_at.append(due)
    drain_until(clock() + int(a.grace * 1e9))  # last replies

    # --- send-rate self-check ---
    span = (sent_at[-1] - sent_at[0]) / 1e9
    got_rate = (n - 1) / span if span > 0 else float("inf")
    gaps = [(b - x) / 1e6 for x, b in zip(sent_at, sent_at[1:])]
    late = [(x - d) / 1e6 for x, d in zip(sent_at, due_at)]
    dev = abs(got_rate - a.rate) / a.rate

    rtt = [(v[2] - v[0]) / 1e6 for v in rows.values()]
    up = [(v[1] - v[0]) / 1e6 for v in rows.values()]            # GCS -> drone (command)
    down = [(v[2] - v[1] - v[3]) / 1e6 for v in rows.values()]   # drone -> GCS
    if a.out:
        with open(a.out, "w") as f:
            f.write("seq,t_send_ns,t_srv_rx_ns,t_recv_ns,proc_ns\n")
            for i in range(n):
                f.write(f"{i},{','.join(str(x) for x in rows[i])}\n" if i in rows else f"{i},,,,\n")
    lost = n - len(rows)
    print(f"sent={n} received={len(rows)} loss={100 * lost / n:.2f}% "
          f"requested_rate={a.rate}Hz size={a.size}B dst={a.dst}")
    print(f"SEND: duration={span:.2f}s achieved_rate={got_rate:.3f}Hz deviation={100 * dev:.2f}% "
          f"interval p50={pct(gaps, 50):.3f} p99={pct(gaps, 99):.3f} ms | "
          f"scheduling_delay p99={pct(late, 99):.3f} max={max(late):.3f} ms")
    if rtt:
        for name, v in (("RTT", rtt), ("GCS->drone", up), ("drone->GCS", down)):
            print(f"{name:11s} ms  min={min(v):.3f} p50={pct(v, 50):.3f} p99={pct(v, 99):.3f} "
                  f"p99.9={pct(v, 99.9):.3f} max={max(v):.3f}")
    if dev > a.tol:
        print(f"ERROR: achieved rate {got_rate:.3f} Hz deviates {100 * dev:.1f}% from the requested one "
              f"({a.rate} Hz; tolerance {100 * a.tol:.0f}%). Measurement INVALID.", file=sys.stderr)
        sys.exit(3)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="mode", required=True)
    sv = sub.add_parser("server")
    sv.add_argument("--port", type=int, default=14999)
    c = sub.add_parser("client")
    c.add_argument("--dst", required=True)
    c.add_argument("--port", type=int, default=14999)
    c.add_argument("--rate", type=float, default=20)
    c.add_argument("--size", type=int, default=100)
    c.add_argument("--duration", type=float, default=60)
    c.add_argument("--grace", type=float, default=1.0)
    c.add_argument("--tol", type=float, default=0.05, help="maximum rate deviation (fraction)")
    c.add_argument("--out")
    a = p.parse_args()
    server(a.port) if a.mode == "server" else client(a)

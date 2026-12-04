#!/usr/bin/env python3
"""timesync_check.py — cross-check of the probe against the real C2 (MAVLink TIMESYNC).

Runs on the GCS. Listens on the PX4 MAVLink link (UDP/14550), sends TIMESYNC messages
(tc1=0, ts1=now) at a fixed rate and measures the time until the PX4 reply (which returns ts1).
It is a MAVLink-layer RTT, measured over the same 5G path as the real C2. Compare it with
the c2probe RTT measured IN THE SAME window.

Clock: CLOCK_MONOTONIC (same as c2probe). Rate self-check, as in the probe:
exits with code 3 if the achieved rate deviates from the requested one by more than --tol.

  python3 timesync_check.py --rate 25 --duration 40 --out /results/x/timesync.csv
CSV: seq,t_send_ns,t_recv_ns  (lost: empty t_recv)
"""
import argparse
import select
import sys
import time

from pymavlink import mavutil

clock = time.monotonic_ns


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--listen", default="udpin:0.0.0.0:14550")
    ap.add_argument("--rate", type=float, default=25)
    ap.add_argument("--duration", type=float, default=40)
    ap.add_argument("--tol", type=float, default=0.05)
    ap.add_argument("--out")
    a = ap.parse_args()

    m = mavutil.mavlink_connection(a.listen, source_system=255, source_component=190)
    print("[timesync] waiting for PX4 heartbeat...", flush=True)
    hb = m.wait_heartbeat(timeout=30)
    if hb is None:
        sys.exit("no PX4 heartbeat in 30 s")
    print(f"[timesync] PX4 sys={m.target_system} comp={m.target_component}", flush=True)

    n = int(a.rate * a.duration)
    period = int(1e9 / a.rate)
    sent = {}   # ts1 -> (seq, t_send)
    recv = {}   # seq -> t_recv
    sock = m.port  # socket UDP

    def drain_until(deadline):
        while True:
            rem = (deadline - clock()) / 1e9
            r, _, _ = select.select([sock], [], [], max(0.0, rem))
            if r:
                while True:
                    msg = m.recv_match(type="TIMESYNC", blocking=False)
                    if msg is None:
                        break
                    t = clock()
                    # PX4 reply: tc1 != 0 and ts1 = the ts1 we sent
                    if msg.tc1 != 0 and msg.ts1 in sent:
                        seq, _ = sent[msg.ts1]
                        recv.setdefault(seq, t)
            if rem <= 0:
                return

    t0 = clock() + 100_000_000
    sends = []
    for i in range(n):
        drain_until(t0 + i * period)
        ts = clock()
        sent[ts] = (i, ts)
        m.mav.timesync_send(0, ts)
        sends.append(ts)
    drain_until(clock() + 1_000_000_000)

    span = (sends[-1] - sends[0]) / 1e9
    got = (n - 1) / span
    dev = abs(got - a.rate) / a.rate
    rtt = [(recv[i] - sends[i]) / 1e6 for i in sorted(recv)]
    if a.out:
        with open(a.out, "w") as f:
            f.write("seq,t_send_ns,t_recv_ns\n")
            for i in range(n):
                f.write(f"{i},{sends[i]},{recv.get(i, '')}\n")
    print(f"TIMESYNC sent={n} replies={len(recv)} loss={100 * (n - len(recv)) / n:.2f}% "
          f"achieved_rate={got:.3f}Hz deviation={100 * dev:.2f}% duration={span:.2f}s")
    if rtt:
        print(f"RTT MAVLink ms  min={min(rtt):.3f} p50={pct(rtt, 50):.3f} p99={pct(rtt, 99):.3f} max={max(rtt):.3f}")
    if dev > a.tol:
        print("ERROR: rate outside tolerance; measurement INVALID.", file=sys.stderr)
        sys.exit(3)
    if not rtt:
        sys.exit("no TIMESYNC reply from PX4")


if __name__ == "__main__":
    main()

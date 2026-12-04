#!/usr/bin/env python3
"""procload.py — per-process CPU load of the HOST during a measurement (replaces pidstat).

Runs in a container with `--pid host` (sees all processes, including those of the containers).
Every --interval s it records the total host CPU and the --top processes that used the most CPU in the interval.
Clock: CLOCK_MONOTONIC (same as c2probe and cellctl), to align with the trace.

  docker run --rm --pid host -v <tools>:/tools:ro -v <out>:/out <image with python3> \\
      python3 /tools/procload.py --interval 1 --duration 110 --out /out/procload.csv
CSV: t_mono_ns,host_cpu_pct,rank,pid,comm,cpu_pct,container   (cpu_pct of one core = 100;
     container = 64-hex Docker container id from /proc/<pid>/cgroup, or "host")
"""
import argparse
import os
import re
import time

HZ = os.sysconf("SC_CLK_TCK")


def container_of(pid):
    try:
        with open(f"/proc/{pid}/cgroup") as f:
            cg = f.read()
    except OSError:
        return "host"
    m = re.search(r"docker[-/]([0-9a-f]{64})", cg)
    return m.group(1) if m else "host"


def read_procs():
    out = {}
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        try:
            with open(f"/proc/{d}/stat") as f:
                s = f.read()
        except OSError:
            continue
        r = s.rfind(")")
        comm = s[s.find("(") + 1:r]
        fields = s[r + 2:].split()
        out[int(d)] = (comm, int(fields[11]) + int(fields[12]))   # utime + stime
    return out


def read_cpu():
    with open("/proc/stat") as f:
        v = [int(x) for x in f.readline().split()[1:]]
    return sum(v), v[3] + v[4]   # total, idle + iowait


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--interval", type=float, default=1.0)
    ap.add_argument("--duration", type=float, required=True)
    ap.add_argument("--top", type=int, default=8)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    prev, (ptot, pidle) = read_procs(), read_cpu()
    t_prev = time.monotonic_ns()
    end = t_prev + int(a.duration * 1e9)
    with open(a.out, "w") as f:
        f.write("t_mono_ns,host_cpu_pct,rank,pid,comm,cpu_pct,container\n")
        while time.monotonic_ns() < end:
            time.sleep(a.interval)
            now = time.monotonic_ns()
            cur, (tot, idle) = read_procs(), read_cpu()
            dt_s = (now - t_prev) / 1e9
            host = 100.0 * (1 - (idle - pidle) / max(1, tot - ptot))
            use = []
            for pid, (comm, ticks) in cur.items():
                if pid in prev and prev[pid][0] == comm:
                    d = ticks - prev[pid][1]
                    if d > 0:
                        use.append((100.0 * d / HZ / dt_s, pid, comm))
            use.sort(reverse=True)
            for rank, (pct, pid, comm) in enumerate(use[:a.top], 1):
                f.write(f"{now},{host:.1f},{rank},{pid},{comm.replace(',', ' ')},{pct:.1f},{container_of(pid)}\n")
            f.flush()
            prev, ptot, pidle, t_prev = cur, tot, idle, now


if __name__ == "__main__":
    main()

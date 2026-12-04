#!/usr/bin/env python3
"""m4a-stats.py — RTT window statistics for the M4a isolation test (step 2).

  baseline  <run>...                   between-run SD of p50 and p99 of the RTT over the 1 Mb/s windows
                                       of step-trace runs (windows [2,30) s and [62,90) s of the trace)
  isolation <test_run> <control_run>...  not used here; see tools/m4a-isolation.sh (pairs)

Window = [start + GUARD_S, end) in seconds from the controller's t0 (cell_run.txt), the same clock and
the same guard as tools/m3-analyze.py. p50 = median, p99 = nearest rank as `pct` in m3-analyze.py.
"""
import csv
import json
import re
import statistics as st
import sys
from pathlib import Path

GUARD_S = 2.0


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def probe_t_rtt(run, probe_csv="probe.csv"):
    run = Path(run)
    t0 = int(re.search(r"t0_monotonic_ns=(\d+)", (run / "cell_run.txt").read_text()).group(1))
    out = []
    for r in csv.DictReader(open(run / probe_csv)):
        if r["t_recv_ns"]:
            ts, rc = int(r["t_send_ns"]), int(r["t_recv_ns"])
            out.append(((ts - t0) / 1e9, (rc - ts) / 1e6))
    return out


def window_stats(run, start, end, probe_csv="probe.csv"):
    v = [rtt for t, rtt in probe_t_rtt(run, probe_csv) if start + GUARD_S <= t < end]
    return {"n": len(v), "p50": st.median(v), "p99": pct(v, 99)}


def baseline(runs):
    res = {}
    for name, (a, b) in {"step 1 [2,30) s": (0, 30), "step 3 [62,90) s": (60, 90)}.items():
        per = [window_stats(r, a, b) for r in runs]
        res[name] = {"n_runs": len(per), "samples_per_run": [x["n"] for x in per],
                     "p50_ms": [round(x["p50"], 4) for x in per], "p99_ms": [round(x["p99"], 4) for x in per],
                     "sd_p50_ms": st.stdev(x["p50"] for x in per), "sd_p99_ms": st.stdev(x["p99"] for x in per)}
    sd50 = max(v["sd_p50_ms"] for v in res.values())
    sd99 = max(v["sd_p99_ms"] for v in res.values())
    return res, sd50, sd99


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] != "baseline":
        sys.exit(__doc__)
    res, sd50, sd99 = baseline(sys.argv[2:])
    print(json.dumps(res, indent=1))
    print(f"SD_p50 = {sd50:.4f} ms (largest of the two windows) -> threshold 2*SD = {2 * sd50:.4f} ms")
    print(f"SD_p99 = {sd99:.4f} ms (largest of the two windows) -> threshold 2*SD = {2 * sd99:.4f} ms")

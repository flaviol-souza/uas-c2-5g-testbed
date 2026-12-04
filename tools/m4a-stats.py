#!/usr/bin/env python3
"""m4a-stats.py — RTT window statistics for the M4a isolation test (step 2).

  baseline  <run>...                   between-run SD of p50 and p99 of the RTT over the 1 Mb/s windows
                                       of step-trace runs (windows [2,30) s and [62,90) s of the trace)
  isolation <results_dir> <pairs.txt>   verdict of tools/m4a-isolation.sh: per test (a, b), Delta = metric(step run) -
                                       metric(control run) over trace window [30+guard, 60) s, 5 pairs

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
# Thresholds 2*SD, FIXED in logbook.md (2026-12-04, "M4a step 2: isolation criterion") before the test:
LIMIT_P50_MS = 0.0186
LIMIT_P99_MS = 0.3957
B_WINDOW = (30, 60)    # B at 100 kb/s in the step run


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


def isolation(results, pairs_file):
    results = Path(results)
    tests = {}
    for line in open(pairs_file):
        t, k, ctl, step = line.split()
        tests.setdefault(t, []).append((int(k), ctl, step))
    out = []
    for t in sorted(tests):
        rows, inconclusive = [], False
        for k, ctl, step in tests[t]:
            if ctl == "INVALID":
                inconclusive = True
                out.append(f"test ({t}) pair {k}: no valid pair (both attempts invalid)")
                continue
            c = window_stats(results / ctl, *B_WINDOW)
            s_ = window_stats(results / step, *B_WINDOW)
            rows.append((k, s_["p50"] - c["p50"], s_["p99"] - c["p99"], c, s_))
            out.append(f"test ({t}) pair {k}: control p50={c['p50']:.4f} p99={c['p99']:.4f} n={c['n']} | "
                       f"step p50={s_['p50']:.4f} p99={s_['p99']:.4f} n={s_['n']} | "
                       f"d50={s_['p50'] - c['p50']:+.4f} d99={s_['p99'] - c['p99']:+.4f} ms")
        if len(rows) < 5:
            inconclusive = True
        d50 = [r[1] for r in rows]
        d99 = [r[2] for r in rows]
        m50, m99 = (st.mean(d50), st.mean(d99)) if rows else (float("nan"),) * 2
        ok50, ok99 = abs(m50) <= LIMIT_P50_MS, abs(m99) <= LIMIT_P99_MS
        out.append(f"test ({t}): mean d50 = {m50:+.4f} ms (limit {LIMIT_P50_MS}) {'PASS' if ok50 else 'FAIL'}; "
                   f"mean d99 = {m99:+.4f} ms (limit {LIMIT_P99_MS}) {'PASS' if ok99 else 'FAIL'}; "
                   f"SD of d50 = {st.stdev(d50) if len(d50) > 1 else float('nan'):.4f}, "
                   f"SD of d99 = {st.stdev(d99) if len(d99) > 1 else float('nan'):.4f}")
        out.append(f"VERDICT test ({t}): " + ("INCONCLUSIVE (fewer than 5 valid pairs)" if inconclusive
                                              else ("ISOLATED" if ok50 and ok99 else "NOT ISOLATED")))
    print("\n".join(out))


if __name__ == "__main__":
    if len(sys.argv) >= 4 and sys.argv[1] == "isolation":
        isolation(sys.argv[2], sys.argv[3])
    elif len(sys.argv) >= 3 and sys.argv[1] == "baseline":
        res, sd50, sd99 = baseline(sys.argv[2:])
        print(json.dumps(res, indent=1))
        print(f"SD_p50 = {sd50:.4f} ms (largest of the two windows) -> threshold 2*SD = {2 * sd50:.4f} ms")
        print(f"SD_p99 = {sd99:.4f} ms (largest of the two windows) -> threshold 2*SD = {2 * sd99:.4f} ms")
    else:
        sys.exit(__doc__)

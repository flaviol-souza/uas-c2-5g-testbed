#!/usr/bin/env python3
"""isolation-verdict.py <results_dir> <prefix_off> <prefix_on> — applies the CPU-pinning decision rule.

The rule was FIXED BEFORE the runs (logbook, 2026-12-04). Pinning becomes the default only if ALL hold:
  (a) every pair k has both runs valid (instrument), else the verdict is INCONCLUSIVE;
  (b) in every pair, S_on(k) < S_off(k), where S = "not explained" + "probable: host load" points of the run;
  (c) mean(S_on) <= 0.5 * mean(S_off)   (a drop of at least 50%);
  (d) the Gazebo real-time factor does not get worse: every pinned run has min RTF >= 0.95 during the
      trace, and mean(min RTF on) >= mean(min RTF off) - 0.01.
Pairs are matched by index: <prefix_off>_<k> with <prefix_on>_<k>.
Exit code: 0 = adopt pinning, 1 = keep default (no pinning), 2 = inconclusive.
"""
import importlib.util
import json
import re
import statistics as st
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("agg", HERE / "m3-aggregate.py")
agg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agg)

MIN_RTF = 0.95
RTF_SLACK = 0.01
DROP = 0.5


def s_count(run):
    ol = json.loads((run / "outliers.json").read_text())
    c = ol.get("counts", {})
    host = c.get("probable: host load", 0) + c.get("provável: carga do host", 0)
    return ol.get("unexplained", 0) + host


def min_rtf(run):
    vals = []
    f = run / "rtf_during.txt"
    if f.exists():
        for line in f.read_text().splitlines():
            parts = line.split()
            if len(parts) == 2:
                try:
                    vals.append(float(parts[1]))
                except ValueError:
                    pass
    if not vals:   # older runs: one sample at the end
        m = re.search(r"real_time_factor[:=]\s*(?:real_time_factor:\s*)?([0-9.]+)",
                      (run / "meta_fim.txt").read_text() if (run / "meta_fim.txt").exists() else "")
        if m:
            vals.append(float(m.group(1)))
    return min(vals) if vals else None


def main(root, off, on):
    root = Path(root)
    pairs, lines, inconclusive = [], [], False
    k = 1
    while (root / f"{off}_{k}").exists() or (root / f"{on}_{k}").exists():
        a, b = root / f"{off}_{k}", root / f"{on}_{k}"
        row = {"k": k}
        for tag, r in (("off", a), ("on", b)):
            if not (r / "analysis.json").exists():
                row[tag] = None
                row[f"{tag}_why"] = "missing analysis.json"
                continue
            ok, why = agg.instrument_validity(r)
            row[tag] = (s_count(r), min_rtf(r)) if ok else None
            row[f"{tag}_why"] = why
        if row["off"] is None or row["on"] is None:
            inconclusive = True
        pairs.append(row)
        k += 1
    if not pairs:
        sys.exit("no pairs found")

    lines.append(f"pairs: {len(pairs)}  (off = {off}_k, on = {on}_k)")
    for r in pairs:
        def fmt(x, why):
            return f"S={x[0]} minRTF={x[1] if x[1] is not None else 'n/a'}" if x else f"INVALID ({why})"
        lines.append(f"  pair {r['k']}: off {fmt(r['off'], r.get('off_why'))} | on {fmt(r['on'], r.get('on_why'))}")
    if inconclusive:
        lines.append("VERDICT: INCONCLUSIVE (a pair has an invalid or missing run)")
        print("\n".join(lines))
        sys.exit(2)

    s_off = [r["off"][0] for r in pairs]
    s_on = [r["on"][0] for r in pairs]
    rtf_off = [r["off"][1] for r in pairs]
    rtf_on = [r["on"][1] for r in pairs]
    b = all(y < x for x, y in zip(s_off, s_on))
    c = st.mean(s_on) <= DROP * st.mean(s_off)
    if None in rtf_off or None in rtf_on:
        d = False
        dtxt = "no RTF data"
    else:
        d = min(rtf_on) >= MIN_RTF and st.mean(rtf_on) >= st.mean(rtf_off) - RTF_SLACK
        dtxt = f"min on {min(rtf_on):.3f}, mean on {st.mean(rtf_on):.3f} vs off {st.mean(rtf_off):.3f}"
    lines.append(f"(b) S_on < S_off in every pair: {b}")
    lines.append(f"(c) mean S_on {st.mean(s_on):.1f} <= 50% of mean S_off {st.mean(s_off):.1f}: {c}")
    lines.append(f"(d) RTF not worse ({dtxt}): {d}")
    adopt = b and c and d
    lines.append("VERDICT: " + ("ADOPT pinning as the default" if adopt else "KEEP the default (no pinning)"))
    print("\n".join(lines))
    sys.exit(0 if adopt else 1)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])

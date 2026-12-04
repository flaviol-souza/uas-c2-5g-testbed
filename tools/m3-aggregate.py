#!/usr/bin/env python3
"""m3-aggregate.py <run_dir> [<run_dir> ...] — merges the repetitions of the M3 step test.

Per step: error of each run, mean, sample standard deviation, min and max across runs.
Per transition: T90 and tc apply delay. Outliers: count per class.
Output: prints and writes <parent>/<prefix>_aggregate.md (prefix = common name of the runs).
"""
import json
import os
import re
import statistics as st
import sys
from pathlib import Path


# Outlier labels of results recorded before the English translation (outliers.json keeps them as written).
PT_LABELS = {
    "heartbeat do UE": "UE heartbeat",
    "lado do UE/drone": "UE/drone side",
    "atualização do tc": "tc update",
    "provável: carga do host": "probable: host load",
    "não explicado (ida, sem fila na ran; candidato: evento do host)":
        "not explained (GCS->drone, no queue on ran; candidate: host event)",
    "não explicado (volta, sem fila na ran; candidato: evento do host)":
        "not explained (drone->GCS, no queue on ran; candidate: host event)",
    "não explicado (sem captura do quadro)": "not explained (frame not captured)",
}


def stats(v):
    return (st.mean(v), st.stdev(v) if len(v) > 1 else 0.0, min(v), max(v))


INVALID_MARKERS = ("INVALID", "INVÁLID", "ERROR:", "ERRO:")
RATE_TOL = 0.05


def instrument_validity(p):
    """(valid, reason). An instrument failure excludes the run; a failed RESULT (tolerance, radio link
    failure) does not. Uses validity.txt when present (written by m3-step.sh); for older runs it
    falls back to the probe and controller outputs (error markers, achieved rate off by > 5%)."""
    v = p / "validity.txt"
    if v.exists():
        kv = dict(l.split("=", 1) for l in v.read_text().splitlines() if "=" in l)
        if kv.get("instrument_valid") != "1":
            return False, kv.get("invalid_reasons", "") or "instrument_valid != 1"
        return True, ""
    for name in ("probe.txt", "cell_run.txt"):
        f = p / name
        if not f.exists():
            return False, f"missing {name}"
        txt = f.read_text()
        if any(m in txt for m in INVALID_MARKERS):
            return False, f"error marker in {name}"
        m = re.search(r"(?:deviation|desvio)=([0-9.]+)%", txt)
        if m and float(m.group(1)) / 100 > RATE_TOL:
            return False, f"achieved rate off by {m.group(1)}% in {name}"
    return True, ""


def result_flags(p):
    v = p / "validity.txt"
    if v.exists():
        kv = dict(l.split("=", 1) for l in v.read_text().splitlines() if "=" in l)
        return kv.get("result_flags", "")
    rlf = p / "rlf.txt"
    if rlf.exists():
        nums = re.findall(r"=(\d+)", rlf.read_text())
        if len(nums) == 2 and nums[0] != nums[1]:
            return "radio_link_failure"
    return ""


def main(dirs):
    runs = []
    excluded = []
    for d in sorted(dirs, key=lambda x: (len(x), x)):
        p = Path(d)
        if not (p / "analysis.json").exists():
            print(f"skipping {p.name} (no analysis.json)", file=sys.stderr)
            excluded.append((p.name, "no analysis.json"))
            continue
        valid, why = instrument_validity(p)
        if not valid:
            print(f"EXCLUDED {p.name}: invalid run ({why})", file=sys.stderr)
            excluded.append((p.name, why))
            continue
        an = json.loads((p / "analysis.json").read_text())
        ol = json.loads((p / "outliers.json").read_text()) if (p / "outliers.json").exists() else None
        sess = (p / "session.txt").read_text() if (p / "session.txt").exists() else ""
        boot = next((l.split("=", 1)[1] for l in sess.splitlines() if l.startswith("boot_id=")), "n/a")
        runs.append((p.name, an, ol, boot, result_flags(p)))
    if not runs:
        sys.exit("no valid run with analysis.json")
    n = len(runs)
    boots = len({r[3] for r in runs})
    L = [f"# M3: repeated step test ({n} runs, {boots} distinct boot(s))", ""]
    L.append("| Run | boot | ref. (ms) | " + " | ".join(
        f"step {k + 1} error" for k in range(len(runs[0][1]["steps"]))) +
        " | losses | outliers | not explained | host load (base rate) | result flags |")
    L.append("|---" * (8 + len(runs[0][1]["steps"])) + "|")
    for name, an, ol, boot, flags in runs:
        errs = " | ".join(f"{100 * s['err']:+.1f}%" for s in an["steps"])
        hc = (ol or {}).get("counts", {})
        hl = hc.get("probable: host load", 0) + hc.get("provável: carga do host", 0)
        br = ((ol or {}).get("host_load_criterion") or {}).get("base_rate")
        brs = "n/a" if br is None else f"{100 * br:.0f}%"
        L.append(f"| {name} | {boot[:8]} | {an['ref_median_ms']:.3f} | {errs} | {an['lost']} | "
                 f"{len(ol['points']) if ol else 'n/a'} | {ol['unexplained'] if ol else 'n/a'} | {hl} ({brs}) | {flags or '-'} |")
    if excluded:
        L += ["", "Excluded runs (instrument failure; not in any statistic below):", ""]
        L += [f"- {name}: {why}" for name, why in excluded]
    L += ["", "| Step | R | predicted (ms) | added: mean ± sd (ms) | error: mean ± sd | error min / max | all within ±10%? |",
          "|---|---|---|---|---|---|---|"]
    for k, s0 in enumerate(runs[0][1]["steps"]):
        added = [r[1]["steps"][k]["added"] for r in runs]
        errs = [100 * r[1]["steps"][k]["err"] for r in runs]
        am, asd, _, _ = stats(added)
        em, esd, emin, emax = stats(errs)
        allok = all(r[1]["steps"][k]["ok"] for r in runs)
        L.append(f"| {k + 1} ({s0['start']:.0f}–{s0['end']:.0f} s) | {s0['rate'] / 1e3:.0f} kb/s | {s0['expected']:.3f} | "
                 f"{am:.3f} ± {asd:.3f} | {em:+.2f}% ± {esd:.2f} | {emin:+.1f}% / {emax:+.1f}% | {'yes' if allok else 'NO'} |")
    L += ["", "| Transition | T90: mean ± sd (ms) | T90 min / max | tc apply: mean / max (ms) |", "|---|---|---|---|"]
    for k, t0 in enumerate(runs[0][1]["transitions"]):
        t90 = [r[1]["transitions"][k]["t90_ms"] for r in runs if r[1]["transitions"][k]["t90_ms"] is not None]
        ap = [r[1]["transitions"][k]["tc_apply_ms"] for r in runs]
        tm, tsd, tmin, tmax = stats(t90) if t90 else (float("nan"),) * 4
        L.append(f"| {t0['at_s']:.0f} s: {t0['from_bps'] / 1e3:.0f} → {t0['to_bps'] / 1e3:.0f} kb/s | {tm:.1f} ± {tsd:.1f} | "
                 f"{tmin:.1f} / {tmax:.1f} | {st.mean(ap):.2f} / {max(ap):.2f} |")
    L.append("")
    L.append("T90 has a resolution of 40 ms (probe period); without load the queue does not fill and T90 only measures the sampling.")
    counts = {}
    for _, _, ol, _, _ in runs:
        for c, v in (ol["counts"] if ol else {}).items():
            c = PT_LABELS.get(c, c)
            counts[c] = counts.get(c, 0) + v
    L += ["", "| Outlier class (all runs) | points |", "|---|---|"]
    for c, v in sorted(counts.items(), key=lambda x: -x[1]):
        L.append(f"| {c} | {v} |")
    text = "\n".join(L) + "\n"
    print(text)
    names = [r[0] for r in runs]
    prefix = os.path.commonprefix(names).rstrip("_") or "m3"
    out = Path(dirs[0]).parent / f"{prefix}_aggregate.md"
    out.write_text(text)
    print("written:", out)


if __name__ == "__main__":
    main(sys.argv[1:])

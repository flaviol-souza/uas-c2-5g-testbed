#!/usr/bin/env python3
"""m3-analyze.py <run_dir> — compara o RTT da sonda com o atraso previsto por degrau do trace.

Entradas em <run_dir>: probe.csv (c2probe), cell_updates.csv (cellctl run), cell_run.txt (t0),
probe_ref.csv (referência a 100 Mb/s), rls_types.txt (opcional).
Saídas: analysis.txt, rtt_vs_trace.png. Código de saída 1 se algum degrau sair da tolerância.

Previsão (tools/overhead.md, Revision 1): RTT_added = 2 * 196 B * 8 / R. Aceitação: a mediana do
RTT no degrau, menos a mediana de referência (100 Mb/s), dentro de ±TOL da previsão.
"""
import csv
import re
import statistics as st
import sys
from pathlib import Path

FRAME_BYTES = 196
TOL = 0.10
GUARD_S = 2.0     # descarta 2 s após cada transição


def load_probe(path):
    rows = []
    for r in csv.DictReader(open(path)):
        if r["t_send_ns"] and r["t_recv_ns"]:
            rows.append((int(r["t_send_ns"]), (int(r["t_recv_ns"]) - int(r["t_send_ns"])) / 1e6))
    return rows


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def main(run):
    run = Path(run)
    t0 = int(re.search(r"t0_monotonic_ns=(\d+)", (run / "cell_run.txt").read_text()).group(1))
    ref = load_probe(run / "probe_ref.csv")
    ref_med = st.median(v for _, v in ref)
    probe = load_probe(run / "probe.csv")
    upd = list(csv.DictReader(open(run / "cell_updates.csv")))
    # degraus a partir do log do controlador (taxa pedida por tick)
    steps = []
    for r in upd:
        d = int(r["down_bps"])
        k = int(r["tick"]) * 0.1
        if not steps or steps[-1][1] != d:
            steps.append((k, d))
    bounds = [s[0] for s in steps] + [float(upd[-1]["tick"]) * 0.1 + 0.1]
    lines = [f"referência (100 Mb/s): n={len(ref)} mediana={ref_med:.3f} ms p99={pct([v for _, v in ref], 99):.3f} ms"]
    ok = True
    results = []
    for i, (start, rate) in enumerate(steps):
        a, b = start + GUARD_S, bounds[i + 1]
        vals = [v for t, v in probe if a <= (t - t0) / 1e9 < b]
        if not vals:
            continue
        med = st.median(vals)
        added = med - ref_med
        expected = 2 * FRAME_BYTES * 8 / rate * 1000
        err = (added - expected) / expected
        good = abs(err) <= TOL
        ok &= good
        results.append((start, b, rate, med, expected))
        lines.append(f"degrau {start:5.1f}-{b:5.1f}s R={rate / 1e3:7.0f} kb/s  n={len(vals):4d}  "
                     f"RTT mediana={med:7.3f} p99={pct(vals, 99):7.3f} ms | adicionado={added:7.3f} ms "
                     f"previsto={expected:7.3f} ms erro={100 * err:+5.1f}% {'OK' if good else 'FORA DA TOLERANCIA'}")
    lost = sum(1 for r in csv.DictReader(open(run / "probe.csv")) if not r["t_recv_ns"])
    lines.append(f"perdas da sonda no trace: {lost}")
    (run / "analysis.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))

    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, ax = plt.subplots(figsize=(10, 4.5))
        ax.plot([(t - t0) / 1e9 for t, _ in probe], [v for _, v in probe], ".", ms=3, label="RTT da sonda")
        for s, b, rate, med, exp in results:
            ax.hlines(ref_med + exp, s, b, colors="r", linestyles="--", label="previsto" if s == results[0][0] else None)
        ax.set_xlabel("tempo do trace (s)")
        ax.set_ylabel("RTT (ms)")
        ax2 = ax.twinx()
        ax2.step([s for s, _ in steps] + [bounds[-1]], [r / 1e3 for _, r in steps] + [steps[-1][1] / 1e3],
                 where="post", color="gray", alpha=.6, label="capacidade")
        ax2.set_ylabel("capacidade (kb/s)")
        ax2.set_yscale("log")
        h1, l1 = ax.get_legend_handles_labels()
        h2, l2 = ax2.get_legend_handles_labels()
        ax.legend(h1 + h2, l1 + l2, loc="upper right")
        ax.set_title("M3: RTT da sonda acompanha o trace de capacidade")
        fig.tight_layout()
        fig.savefig(run / "rtt_vs_trace.png", dpi=120)
        print("gráfico:", run / "rtt_vs_trace.png")
    except ImportError:
        print("matplotlib ausente: sem gráfico")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main(sys.argv[1])

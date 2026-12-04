#!/usr/bin/env python3
"""m3-analyze.py <run_dir> — compara o RTT da sonda com o atraso previsto e mede o transitório.

Entradas em <run_dir>: probe.csv (c2probe), cell_updates.csv e cell_run.txt (cellctl run),
probe_ref.csv (referência com o tc a 100 Mb/s).
Saídas: analysis.txt, analysis.json, rtt_vs_trace.png. Código 1 se algum degrau sair da tolerância.

Previsão (tools/overhead.md): RTT_added = 196 B * 8 / R_dados_down + 196 B * 8 / R_dados_up
(R_dados = R no modo "shared"; R − controle do RLS no modo "bypass", colunas *_eff_bps do cell_updates). Aceitação: mediana do
RTT no degrau (sem os primeiros GUARD_S) menos a mediana de referência, dentro de ±TOL da previsão.

Transitório (parte de H, entra em T_det): para cada mudança do trace em Ts, T90 é o tempo entre Ts e
o primeiro envio da sonda a partir do qual CONSEC amostras seguidas passam de
old + 0,9 (new − old), com old e new = medianas dos degraus. Resolução = período da sonda (40 ms).
Também registra o atraso da aplicação do tc pelo controlador naquele tick.
"""
import csv
import json
import re
import statistics as st
import sys
from pathlib import Path

FRAME_BYTES = 196
TOL = 0.10
GUARD_S = 2.0
DT = 0.1
CONSEC = 3
PROBE_PERIOD_MS = 40.0


def load_probe(path):
    rows = []
    for r in csv.DictReader(open(path)):
        if r["t_recv_ns"]:
            ts, rx, rc, pr = (int(r[k]) for k in ("t_send_ns", "t_srv_rx_ns", "t_recv_ns", "proc_ns"))
            rows.append({"seq": int(r["seq"]), "ts": ts, "rtt": (rc - ts) / 1e6,
                         "up": (rx - ts) / 1e6, "down": (rc - rx - pr) / 1e6})
    return rows


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def steps_from(upd):
    steps = []
    for r in upd:
        d = int(r["down_bps"])
        t = int(r["tick"]) * DT
        if not steps or steps[-1]["rate"] != d:
            steps.append({"start": t, "rate": d,
                          "eff_down": int(r.get("down_eff_bps") or d), "eff_up": int(r.get("up_eff_bps") or r["up_bps"])})
    end = (int(upd[-1]["tick"]) + 1) * DT
    for i, s in enumerate(steps):
        s["end"] = steps[i + 1]["start"] if i + 1 < len(steps) else end
    return steps


def main(run):
    run = Path(run)
    t0 = int(re.search(r"t0_monotonic_ns=(\d+)", (run / "cell_run.txt").read_text()).group(1))
    ref = load_probe(run / "probe_ref.csv")
    ref_med = st.median(p["rtt"] for p in ref)
    probe = load_probe(run / "probe.csv")
    for p in probe:
        p["t"] = (p["ts"] - t0) / 1e9
    upd = list(csv.DictReader(open(run / "cell_updates.csv")))
    steps = steps_from(upd)
    by_tick = {int(r["tick"]): r for r in upd}

    lines = [f"referência (100 Mb/s): n={len(ref)} mediana={ref_med:.3f} ms p99={pct([p['rtt'] for p in ref], 99):.3f} ms"]
    ok = True
    for s in steps:
        win = [p for p in probe if s["start"] + GUARD_S <= p["t"] < s["end"]]
        vals = [p["rtt"] for p in win]
        s.update(n=len(vals), median=st.median(vals), p99=pct(vals, 99),
                 median_up=st.median(p["up"] for p in win), median_down=st.median(p["down"] for p in win))
        s["added"] = s["median"] - ref_med
        # taxa dos DADOS por direção (no modo bypass, nominal menos o controle do RLS)
        s["expected"] = (FRAME_BYTES * 8 / s["eff_down"] + FRAME_BYTES * 8 / s["eff_up"]) * 1000
        s["err"] = (s["added"] - s["expected"]) / s["expected"]
        s["ok"] = abs(s["err"]) <= TOL
        ok &= s["ok"]
        lines.append(f"degrau {s['start']:5.1f}-{s['end']:5.1f}s R={s['rate'] / 1e3:7.0f} kb/s  n={s['n']:4d}  "
                     f"RTT mediana={s['median']:7.3f} p99={s['p99']:7.3f} ms | adicionado={s['added']:7.3f} ms "
                     f"previsto={s['expected']:7.3f} ms erro={100 * s['err']:+5.1f}% "
                     f"{'OK' if s['ok'] else 'FORA DA TOLERANCIA'}")

    transitions = []
    for i in range(1, len(steps)):
        a, b = steps[i - 1], steps[i]
        ts_ = b["start"]
        old, new = a["median"], b["median"]
        thr = old + 0.9 * (new - old)
        rising = new > old
        after = [p for p in probe if ts_ <= p["t"] < b["end"]]
        beyond = [(p["rtt"] >= thr) if rising else (p["rtt"] <= thr) for p in after]
        t90 = None
        for k in range(len(after) - CONSEC + 1):
            if all(beyond[k:k + CONSEC]):
                t90 = (after[k]["t"] - ts_) * 1000
                break
        row = by_tick.get(int(round(ts_ / DT)))
        apply_ms = ((int(row["actual_ns"]) - int(row["due_ns"])) / 1e6 + float(row["call_us"]) / 1e3) if row else None
        first_ms = (after[0]["t"] - ts_) * 1000 if after else None
        tr = {"at_s": ts_, "from_bps": a["rate"], "to_bps": b["rate"], "old_ms": old, "new_ms": new,
              "threshold_ms": thr, "t90_ms": t90, "first_sample_ms": first_ms, "tc_apply_ms": apply_ms}
        transitions.append(tr)
        lines.append(f"transição {ts_:5.1f}s {a['rate'] / 1e3:.0f}->{b['rate'] / 1e3:.0f} kb/s: "
                     f"T90={'n/d' if t90 is None else f'{t90:.1f} ms'} "
                     f"(1ª amostra após a mudança em +{first_ms:.1f} ms; resolução {PROBE_PERIOD_MS:.0f} ms; "
                     f"aplicação do tc {apply_ms:.2f} ms)")

    lost = sum(1 for r in csv.DictReader(open(run / "probe.csv")) if not r["t_recv_ns"])
    lines.append(f"perdas da sonda no trace: {lost}")
    (run / "analysis.txt").write_text("\n".join(lines) + "\n")
    (run / "analysis.json").write_text(json.dumps(
        {"t0_monotonic_ns": t0, "ref_median_ms": ref_med, "guard_s": GUARD_S, "tolerance": TOL,
         "steps": steps, "transitions": transitions, "lost": lost, "ok": ok}, indent=1))
    print("\n".join(lines))

    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, ax = plt.subplots(figsize=(10, 4.5))
        ax.plot([p["t"] for p in probe], [p["rtt"] for p in probe], ".", ms=3, label="RTT da sonda")
        for j, s in enumerate(steps):
            ax.hlines(ref_med + s["expected"], s["start"], s["end"], colors="r", linestyles="--",
                      label="previsto" if j == 0 else None)
        ax.set_xlabel("tempo do trace (s)")
        ax.set_ylabel("RTT (ms)")
        ax2 = ax.twinx()
        ax2.step([s["start"] for s in steps] + [steps[-1]["end"]],
                 [s["rate"] / 1e3 for s in steps] + [steps[-1]["rate"] / 1e3],
                 where="post", color="gray", alpha=.6, label="capacidade")
        ax2.set_ylabel("capacidade (kb/s)")
        ax2.set_yscale("log")
        h1, l1 = ax.get_legend_handles_labels()
        h2, l2 = ax2.get_legend_handles_labels()
        ax.legend(h1 + h2, l1 + l2, loc="upper right")
        ax.set_title(f"M3: RTT da sonda e trace de capacidade ({run.name})")
        fig.tight_layout()
        fig.savefig(run / "rtt_vs_trace.png", dpi=120)
    except ImportError:
        print("matplotlib ausente: sem gráfico")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main(sys.argv[1])

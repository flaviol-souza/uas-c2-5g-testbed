#!/usr/bin/env python3
"""m3-aggregate.py <run_dir> [<run_dir> ...] — junta as repetições do teste de degrau do M3.

Por degrau: erro de cada execução, média, desvio-padrão amostral, mín. e máx. entre execuções.
Por transição: T90 e atraso de aplicação do tc. Pontos fora do padrão: contagem por classe.
Saída: imprime e grava <pai>/<prefixo>_aggregate.md (prefixo = nome comum das execuções).
"""
import json
import os
import statistics as st
import sys
from pathlib import Path


def stats(v):
    return (st.mean(v), st.stdev(v) if len(v) > 1 else 0.0, min(v), max(v))


def main(dirs):
    runs = []
    for d in sorted(dirs, key=lambda x: (len(x), x)):
        p = Path(d)
        if not (p / "analysis.json").exists():
            print(f"pulando {p.name} (sem analysis.json)", file=sys.stderr)
            continue
        an = json.loads((p / "analysis.json").read_text())
        ol = json.loads((p / "outliers.json").read_text()) if (p / "outliers.json").exists() else None
        sess = (p / "session.txt").read_text() if (p / "session.txt").exists() else ""
        boot = next((l.split("=", 1)[1] for l in sess.splitlines() if l.startswith("boot_id=")), "n/d")
        runs.append((p.name, an, ol, boot))
    if not runs:
        sys.exit("nenhuma execução com analysis.json")
    n = len(runs)
    boots = len({r[3] for r in runs})
    L = [f"# M3: teste de degrau repetido ({n} execuções, {boots} boot(s) distinto(s))", ""]
    L.append("| Execução | boot | ref. (ms) | " + " | ".join(
        f"erro degrau {k + 1}" for k in range(len(runs[0][1]["steps"]))) +
        " | perdas | fora do padrão | não explicados | carga do host (base rate) |")
    L.append("|---" * (7 + len(runs[0][1]["steps"])) + "|")
    for name, an, ol, boot in runs:
        errs = " | ".join(f"{100 * s['err']:+.1f}%" for s in an["steps"])
        hl = (ol or {}).get("counts", {}).get("provável: carga do host", 0)
        br = ((ol or {}).get("host_load_criterion") or {}).get("base_rate")
        brs = "n/d" if br is None else f"{100 * br:.0f}%"
        L.append(f"| {name} | {boot[:8]} | {an['ref_median_ms']:.3f} | {errs} | {an['lost']} | "
                 f"{len(ol['points']) if ol else 'n/d'} | {ol['unexplained'] if ol else 'n/d'} | {hl} ({brs}) |")
    L += ["", "| Degrau | R | previsto (ms) | adicionado: média ± dp (ms) | erro: média ± dp | erro mín. / máx. | todas dentro de ±10%? |",
          "|---|---|---|---|---|---|---|"]
    for k, s0 in enumerate(runs[0][1]["steps"]):
        added = [r[1]["steps"][k]["added"] for r in runs]
        errs = [100 * r[1]["steps"][k]["err"] for r in runs]
        am, asd, _, _ = stats(added)
        em, esd, emin, emax = stats(errs)
        allok = all(r[1]["steps"][k]["ok"] for r in runs)
        L.append(f"| {k + 1} ({s0['start']:.0f}–{s0['end']:.0f} s) | {s0['rate'] / 1e3:.0f} kb/s | {s0['expected']:.3f} | "
                 f"{am:.3f} ± {asd:.3f} | {em:+.2f}% ± {esd:.2f} | {emin:+.1f}% / {emax:+.1f}% | {'sim' if allok else 'NÃO'} |")
    L += ["", "| Transição | T90: média ± dp (ms) | T90 mín. / máx. | aplicação do tc: média / máx. (ms) |", "|---|---|---|---|"]
    for k, t0 in enumerate(runs[0][1]["transitions"]):
        t90 = [r[1]["transitions"][k]["t90_ms"] for r in runs if r[1]["transitions"][k]["t90_ms"] is not None]
        ap = [r[1]["transitions"][k]["tc_apply_ms"] for r in runs]
        tm, tsd, tmin, tmax = stats(t90) if t90 else (float("nan"),) * 4
        L.append(f"| {t0['at_s']:.0f} s: {t0['from_bps'] / 1e3:.0f} → {t0['to_bps'] / 1e3:.0f} kb/s | {tm:.1f} ± {tsd:.1f} | "
                 f"{tmin:.1f} / {tmax:.1f} | {st.mean(ap):.2f} / {max(ap):.2f} |")
    L.append("")
    L.append("T90 tem resolução de 40 ms (período da sonda); sem carga, a fila não enche e T90 mede só a amostragem.")
    counts = {}
    for _, _, ol, _ in runs:
        for c, v in (ol["counts"] if ol else {}).items():
            counts[c] = counts.get(c, 0) + v
    L += ["", "| Classe do ponto fora do padrão (todas as execuções) | pontos |", "|---|---|"]
    for c, v in sorted(counts.items(), key=lambda x: -x[1]):
        L.append(f"| {c} | {v} |")
    text = "\n".join(L) + "\n"
    print(text)
    names = [r[0] for r in runs]
    prefix = os.path.commonprefix(names).rstrip("_") or "m3"
    out = Path(dirs[0]).parent / f"{prefix}_aggregate.md"
    out.write_text(text)
    print("gravado:", out)


if __name__ == "__main__":
    main(sys.argv[1:])

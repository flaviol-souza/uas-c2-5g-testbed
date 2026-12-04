#!/usr/bin/env python3
"""cellctl.py — controlador de células (M3): o "rádio" abstrato no nó do gNB.
(Usa a CLI do tc: o pyroute2 0.9.5 falha com ERANGE em mudanças de taxa do netem; ver apply().)

Modelo: uma célula = uma classe de fila no enlace `ran` do gNB.
  Downlink: HTB na saída da interface do gNB na rede `ran` (classe 1:10 = célula 1),
            folha `netem rate R limit N`; o UE é colocado na classe por filtro (IP do UE).
  Uplink  : a entrada dessa interface é redirecionada (mirred) para ifb0, com a mesma
            estrutura de classes (2:10) e folha netem.
  HTB divide capacidade entre células; a folha netem modela serialização e fila
  (HTB sozinho não atrasa um pacote isolado: ver tools/overhead.md).
  Só o enlace `ran` é moldado; N3 (GTP-U, privnet) nunca. Só o RLS (UDP/4997) entra nas classes:
  tráfego não-RLS do namespace do UE (Gazebo, multicast) não é rádio e não é moldado.

Subcomandos (rodar no contêiner `cell`, netns do gNB):
  setup    --ue-ip IP [--queue-limit 50] [--rate-down BPS] [--rate-up BPS]
  run      --trace CSV --duration S [--dt 0.1] --out CSV     (controlador dirigido por trace)
  teardown
  show

Trace (CSV): t_s,down_bps,up_bps — constante por trechos, vale a partir de t_s.

Auto-verificação: `run` mede a taxa de atualização realmente obtida e sai com código 3
se desviar mais de --tol (5%) da pedida (1/dt). Relógio: CLOCK_MONOTONIC.
"""
import argparse
import csv
import subprocess
import sys
import time

RAN_PREFIX = "10.100.202."
LINK_RATE = "1gbit"          # teto do HTB: nunca limita; quem limita é o netem da folha
RLS_PORT = 4997              # só o RLS é o "rádio"; o resto da ran NÃO é moldado
MIN_RATE_BPS = 100_000        # piso de M3 (ver tools/overhead.md)
# Controle do RLS (heartbeat 4, heartbeat ack 5, PDU ack 7, PDU RRC = tipo 6 com pduType 1) é artefato
# do emulador: no modo "bypass" ele vai para uma classe própria FORA do serializador dos dados (não
# enfileira com o C2) e a sua taxa média é descontada da capacidade dos dados. Taxas medidas nas
# capturas de results/m3_rep_2026-12-04_{1..5} (tools/overhead.md, Revision 2).
CTRL_BPS_DOWN = 645           # heartbeat ack 59 B/s + MIB 71 B e SIB1 156 B a cada 10 s
CTRL_BPS_UP = 525             # heartbeat 67 B/s
RLS_TYPE_AT = 32              # offset do tipo RLS a partir do cabeçalho IP (20 B IP + 8 B UDP + 4)
RLS_PDUTYPE_AT = 41           # offset do pduType (tipo 6)
clock = time.monotonic_ns


def sh(*args, check=True):
    r = subprocess.run(args, capture_output=True, text=True)
    if check and r.returncode != 0:
        sys.exit(f"falhou: {' '.join(args)}\n{r.stderr.strip()}")
    return r.stdout


def ran_iface():
    for line in sh("ip", "-4", "-o", "addr", "show").splitlines():
        f = line.split()
        if f[3].startswith(RAN_PREFIX):
            return f[1]
    sys.exit(f"nenhuma interface com IP {RAN_PREFIX}x neste namespace")


def netem_args(bps, limit):
    return ["netem", "rate", f"{int(bps)}bit", "limit", str(limit)]


def data_rate(bps, ctrl_bps, mode):
    return int(bps - ctrl_bps) if mode == "bypass" else int(bps)


def control_filters(dev, parent, flow, base):
    """Classifica o controle do RLS em `flow` (prio 1, antes do filtro de dados, prio 2)."""
    for t in ("0x04", "0x05", "0x07"):
        sh("tc", "filter", "add", "dev", dev, "protocol", "ip", "parent", parent, "prio", "1",
           "u32", *base, "match", "u8", t, "0xff", "at", str(RLS_TYPE_AT), "flowid", flow)
    sh("tc", "filter", "add", "dev", dev, "protocol", "ip", "parent", parent, "prio", "1",
       "u32", *base, "match", "u8", "0x06", "0xff", "at", str(RLS_TYPE_AT),
       "match", "u8", "0x01", "0xff", "at", str(RLS_PDUTYPE_AT), "flowid", flow)


def build_tree(dev, root, bps, limit):
    """root = 'handle' do HTB (1 ou 2). Classes: root:1 (total), root:10 (célula 1, dados),
    root:20 (controle do RLS, sem netem), root:30 (padrão)."""
    sh("tc", "qdisc", "replace", "dev", dev, "root", "handle", f"{root}:", "htb", "default", "30")
    sh("tc", "class", "replace", "dev", dev, "parent", f"{root}:", "classid", f"{root}:1",
       "htb", "rate", LINK_RATE, "ceil", LINK_RATE)
    for cid in ("10", "20", "30"):
        sh("tc", "class", "replace", "dev", dev, "parent", f"{root}:1", "classid", f"{root}:{cid}",
           "htb", "rate", LINK_RATE, "ceil", LINK_RATE)
    sh("tc", "qdisc", "replace", "dev", dev, "parent", f"{root}:10", "handle", f"{root}0:",
       *netem_args(bps, limit))


def setup(a):
    dev = ran_iface()
    teardown(None, quiet=True)   # idempotente: começa sempre de uma árvore limpa
    down = data_rate(a.rate_down, CTRL_BPS_DOWN, a.control)
    up = data_rate(a.rate_up, CTRL_BPS_UP, a.control)
    dl_base = ["match", "ip", "dst", f"{a.ue_ip}/32", "match", "ip", "protocol", "17", "0xff",
               "match", "ip", "sport", str(RLS_PORT), "0xffff"]
    # Downlink
    build_tree(dev, 1, down, a.queue_limit)
    if a.control == "bypass":
        control_filters(dev, "1:", "1:20", dl_base)
    sh("tc", "filter", "add", "dev", dev, "protocol", "ip", "parent", "1:", "prio", "2",
       "u32", *dl_base, "flowid", "1:10")
    # Uplink: ifb0
    if "ifb0" not in sh("ip", "-o", "link", "show"):
        sh("ip", "link", "add", "ifb0", "type", "ifb")
    sh("ip", "link", "set", "ifb0", "up")
    build_tree("ifb0", 2, up, a.queue_limit)
    if a.control == "bypass":
        control_filters("ifb0", "2:", "2:20", [])
    sh("tc", "filter", "add", "dev", "ifb0", "protocol", "ip", "parent", "2:", "prio", "2",
       "u32", "match", "ip", "dst", "0.0.0.0/0", "flowid", "2:10")
    sh("tc", "qdisc", "replace", "dev", dev, "ingress")
    sh("tc", "filter", "replace", "dev", dev, "parent", "ffff:", "protocol", "ip", "prio", "1",
       "u32", "match", "ip", "src", f"{a.ue_ip}/32", "match", "ip", "protocol", "17", "0xff",
       "match", "ip", "dport", str(RLS_PORT), "0xffff",
       "action", "mirred", "egress", "redirect", "dev", "ifb0")
    print(f"ok: dev={dev} ue={a.ue_ip} control={a.control} nominal down={a.rate_down} up={a.rate_up} bit/s "
          f"dados down={down} up={up} bit/s limit={a.queue_limit} pkts")


def teardown(_, quiet=False):
    dev = ran_iface()
    sh("tc", "qdisc", "del", "dev", dev, "root", check=False)
    sh("tc", "qdisc", "del", "dev", dev, "ingress", check=False)
    sh("ip", "link", "del", "ifb0", check=False)
    if not quiet:
        print("tc removido de", dev, "e ifb0")


def show(_):
    dev = ran_iface()
    for d in (dev, "ifb0"):
        print(f"== {d}")
        print(sh("tc", "-s", "qdisc", "show", "dev", d, check=False).strip())
    print("== todas as interfaces com qdisc não padrão")
    print(sh("tc", "qdisc", "show").strip())


def load_trace(path):
    rows = []
    with open(path) as f:
        for r in csv.DictReader(f):
            rows.append((float(r["t_s"]), int(r["down_bps"]), int(r["up_bps"])))
    rows.sort()
    if not rows or rows[0][0] != 0:
        sys.exit("o trace deve começar em t_s=0")
    return rows


def value_at(rows, t):
    cur = rows[0]
    for r in rows:
        if r[0] <= t:
            cur = r
        else:
            break
    return cur[1], cur[2]


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def run(a):
    rows = load_trace(a.trace)
    for _, d, u in rows:
        if d < MIN_RATE_BPS or u < MIN_RATE_BPS:
            sys.exit(f"taxa abaixo do piso de {MIN_RATE_BPS} b/s (risco de perder heartbeats do RLS)")
    dev = ran_iface()

    def apply(ifname, parent, handle, bps):
        # CLI do tc, não pyroute2: o pyroute2 0.9.5 devolve ERANGE (34) em QUALQUER mudança de
        # taxa do netem neste kernel (testado: change/replace, com/sem limit/delay); a CLI funciona.
        sh("tc", "qdisc", "change", "dev", ifname, "parent", parent, "handle", handle,
           *netem_args(bps, a.queue_limit))

    n = int(a.duration / a.dt)
    dt_ns = int(a.dt * 1e9)
    t0 = clock() + 200_000_000
    prev = None
    log = []   # tick, due_ns, actual_ns, down, up, applied, call_us
    for k in range(n):
        due = t0 + k * dt_ns
        while True:
            rem = due - clock()
            if rem <= 0:
                break
            time.sleep(min(rem / 1e9, 0.005) if rem > 2_000_000 else 0)
        actual = clock()
        down, up = value_at(rows, k * a.dt)
        down_eff = data_rate(down, CTRL_BPS_DOWN, a.control)
        up_eff = data_rate(up, CTRL_BPS_UP, a.control)
        applied = 0
        call_us = 0.0
        if (down, up) != prev:
            c0 = clock()
            apply(dev, "1:10", "10:", down_eff)
            apply("ifb0", "2:10", "20:", up_eff)
            call_us = (clock() - c0) / 1e3
            applied = 1
            prev = (down, up)
        log.append((k, due, actual, down, up, applied, call_us, down_eff, up_eff))

    span = (log[-1][2] - log[0][2]) / 1e9
    got = (n - 1) / span if span > 0 else float("inf")
    want = 1.0 / a.dt
    dev_rate = abs(got - want) / want
    late = [(r[2] - r[1]) / 1e6 for r in log]
    calls = [r[6] for r in log if r[5]]
    with open(a.out, "w") as f:
        f.write("tick,due_ns,actual_ns,down_bps,up_bps,applied,call_us,down_eff_bps,up_eff_bps\n")
        for r in log:
            f.write(",".join(str(x) for x in r) + "\n")
    print(f"CONTROLADOR: ticks={n} dt={a.dt}s duracao={span:.2f}s taxa_obtida={got:.3f}Hz (pedida {want:.3f}) "
          f"desvio={100 * dev_rate:.2f}% atraso_do_tick p99={pct(late, 99):.3f} max={max(late):.3f} ms "
          f"| mudancas_aplicadas={len(calls)} chamada p99={pct(calls, 99) if calls else 0:.0f} us "
          f"| queue_limit={a.queue_limit} pkts | control={a.control} | t0_monotonic_ns={t0}")
    if dev_rate > a.tol:
        print(f"ERRO: taxa de atualização {got:.3f} Hz desvia {100 * dev_rate:.1f}% da pedida; execução INVÁLIDA.",
              file=sys.stderr)
        sys.exit(3)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("setup")
    s.add_argument("--ue-ip", required=True)
    s.add_argument("--queue-limit", type=int, default=50)
    s.add_argument("--rate-down", type=int, default=100_000_000)
    s.add_argument("--rate-up", type=int, default=100_000_000)
    s.add_argument("--control", choices=("bypass", "shared"), default="bypass",
                   help="bypass: controle do RLS fora da fila de dados, taxa descontada; shared: modelo antigo")
    r = sub.add_parser("run")
    r.add_argument("--trace", required=True)
    r.add_argument("--duration", type=float, required=True)
    r.add_argument("--dt", type=float, default=0.1)
    r.add_argument("--queue-limit", type=int, default=50)
    r.add_argument("--tol", type=float, default=0.05)
    r.add_argument("--control", choices=("bypass", "shared"), default="bypass")
    r.add_argument("--out", required=True)
    sub.add_parser("teardown")
    sub.add_parser("show")
    a = p.parse_args()
    {"setup": setup, "run": run, "teardown": teardown, "show": show}[a.cmd](a)

#!/usr/bin/env python3
"""timesync_check.py — verificação cruzada da sonda com o C2 real (MAVLink TIMESYNC).

Roda na GCS. Escuta o link MAVLink do PX4 (UDP/14550), envia mensagens TIMESYNC
(tc1=0, ts1=agora) a taxa fixa e mede o tempo até a resposta do PX4 (que devolve ts1).
É um RTT de camada MAVLink, medido pelo mesmo caminho 5G do C2 real. Compare com
o RTT do c2probe medido NA MESMA janela.

Relógio: CLOCK_MONOTONIC (mesmo da c2probe). Auto-verificação da taxa, como na sonda:
sai com código 3 se a taxa obtida desviar mais de --tol da pedida.

  python3 timesync_check.py --rate 25 --duration 40 --out /results/x/timesync.csv
CSV: seq,t_send_ns,t_recv_ns  (perdidos: t_recv vazio)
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
    print("[timesync] aguardando heartbeat do PX4...", flush=True)
    hb = m.wait_heartbeat(timeout=30)
    if hb is None:
        sys.exit("sem heartbeat do PX4 em 30 s")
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
                    # resposta do PX4: tc1 != 0 e ts1 = o ts1 que enviamos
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
    print(f"TIMESYNC enviados={n} respostas={len(recv)} perda={100 * (n - len(recv)) / n:.2f}% "
          f"taxa_obtida={got:.3f}Hz desvio={100 * dev:.2f}% duracao={span:.2f}s")
    if rtt:
        print(f"RTT MAVLink ms  min={min(rtt):.3f} p50={pct(rtt, 50):.3f} p99={pct(rtt, 99):.3f} max={max(rtt):.3f}")
    if dev > a.tol:
        print("ERRO: taxa fora da tolerância; medição INVÁLIDA.", file=sys.stderr)
        sys.exit(3)
    if not rtt:
        sys.exit("nenhuma resposta TIMESYNC do PX4")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""c2probe.py — sonda de atraso do C2 na camada de aplicação (KPI da tese).

Eco UDP entre a GCS (cliente) e o drone (servidor), a taxa fixa, com pacote de
tamanho configurável (TS 22.125: ~100 B em "steer to waypoints", 24 B em
"direct stick"). Cabeçalho de 24 B: seq u32 | t_send u64 | t_srv_rx u64 | proc_ns u32.

Todos os relógios são CLOCK_REALTIME do host (contêineres compartilham o kernel),
então o atraso de ida e o de volta são válidos separadamente.

  servidor (no drone):  c2probe.py server [--port 14999]
  cliente  (na GCS):    c2probe.py client --dst 10.61.0.1 --rate 20 --size 100 --duration 60 --out /results/x.csv
CSV: seq,t_send_ns,t_srv_rx_ns,t_recv_ns,proc_ns  (perdidos: campos vazios)
"""
import argparse
import select
import socket
import struct
import sys
import time

HDR = struct.Struct("!IQQI")  # 24 bytes


def server(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("0.0.0.0", port))
    print(f"[c2probe] servidor em 0.0.0.0:{port}", flush=True)
    while True:
        data, addr = s.recvfrom(2048)
        t_rx = time.time_ns()
        if len(data) < HDR.size:
            continue
        seq, t_send, _, _ = HDR.unpack_from(data)
        proc = time.time_ns() - t_rx
        s.sendto(HDR.pack(seq, t_send, t_rx, min(proc, 0xFFFFFFFF)) + data[HDR.size:], addr)


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def client(a):
    if a.size < HDR.size:
        sys.exit(f"--size mínimo é {HDR.size}")
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setblocking(False)
    s.connect((a.dst, a.port))
    n = int(a.rate * a.duration)
    period = 1.0 / a.rate
    rows = {}
    pad = b"\0" * (a.size - HDR.size)
    t0 = time.monotonic()

    def drain(timeout):
        r, _, _ = select.select([s], [], [], max(0.0, timeout))
        while r:
            try:
                d = s.recv(2048)
            except (BlockingIOError, ConnectionRefusedError):
                break
            t_recv = time.time_ns()
            seq, t_send, t_rx, proc = HDR.unpack_from(d)
            rows[seq] = (t_send, t_rx, t_recv, proc)
            r, _, _ = select.select([s], [], [], 0)

    for i in range(n):
        drain(t0 + i * period - time.monotonic())
        try:
            s.send(HDR.pack(i, time.time_ns(), 0, 0) + pad)
        except (BlockingIOError, OSError):
            pass  # conta como perda
    drain(a.grace)  # espera as últimas respostas

    rtt = [(v[2] - v[0]) / 1e6 for v in rows.values()]
    up = [(v[1] - v[0]) / 1e6 for v in rows.values()]            # GCS -> drone (comando)
    down = [(v[2] - v[1] - v[3]) / 1e6 for v in rows.values()]   # drone -> GCS
    if a.out:
        with open(a.out, "w") as f:
            f.write("seq,t_send_ns,t_srv_rx_ns,t_recv_ns,proc_ns\n")
            for i in range(n):
                f.write(f"{i},{','.join(str(x) for x in rows[i])}\n" if i in rows else f"{i},,,,\n")
    lost = n - len(rows)
    print(f"enviados={n} recebidos={len(rows)} perda={100 * lost / n:.2f}% "
          f"taxa={a.rate}Hz tamanho={a.size}B dst={a.dst}")
    if rtt:
        for nome, v in (("RTT", rtt), ("GCS->drone", up), ("drone->GCS", down)):
            print(f"{nome:11s} ms  min={min(v):.3f} p50={pct(v, 50):.3f} p99={pct(v, 99):.3f} "
                  f"p99.9={pct(v, 99.9):.3f} max={max(v):.3f}")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="mode", required=True)
    sv = sub.add_parser("server")
    sv.add_argument("--port", type=int, default=14999)
    c = sub.add_parser("client")
    c.add_argument("--dst", required=True)
    c.add_argument("--port", type=int, default=14999)
    c.add_argument("--rate", type=float, default=20)
    c.add_argument("--size", type=int, default=100)
    c.add_argument("--duration", type=float, default=60)
    c.add_argument("--grace", type=float, default=1.0)
    c.add_argument("--out")
    a = p.parse_args()
    server(a.port) if a.mode == "server" else client(a)

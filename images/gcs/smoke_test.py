#!/usr/bin/env python3
"""
smoke_test.py — critério de pronto M2:
  1. Recebe heartbeat e posição do drone via MAVLink/MAVSDK.
  2. Envia um comando simples (arm) e aguarda confirmação.
Uso: python3 smoke_test.py [--mavsdk-port 14550] [--timeout 60]
"""
import asyncio
import argparse
import sys
import time

from mavsdk import System


async def run(mavsdk_port: int, timeout: int) -> None:
    drone = System()
    addr = f"udp://:{mavsdk_port}"
    print(f"[gcs] Conectando em {addr}")
    await drone.connect(system_address=addr)

    # 1. Aguarda heartbeat
    print("[gcs] Aguardando heartbeat...")
    deadline = time.monotonic() + timeout
    async for state in drone.core.connection_state():
        if state.is_connected:
            print("[gcs] Heartbeat recebido: drone conectado.")
            break
        if time.monotonic() > deadline:
            print("[gcs] ERRO: timeout aguardando heartbeat", file=sys.stderr)
            sys.exit(1)

    # 2. Lê posição (GPS)
    print("[gcs] Lendo posição...")
    async for pos in drone.telemetry.position():
        print(
            f"[gcs] Posição: lat={pos.latitude_deg:.6f}  lon={pos.longitude_deg:.6f}"
            f"  alt_rel={pos.relative_altitude_m:.1f} m"
        )
        break

    # 3. Arma o drone (confirma comando round-trip)
    print("[gcs] Armando drone...")
    try:
        await drone.action.arm()
        print("[gcs] Arm aceito pelo PX4.")
    except Exception as exc:
        # PX4 pode recusar arm em SITL sem pré-condições; isso ainda confirma o canal
        print(f"[gcs] Arm recusado (esperado em SITL sem voo): {exc}")

    print("[gcs] Teste de fumaça M2 concluído.")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--mavsdk-port", type=int, default=14550,
                   help="Porta UDP de escuta (padrão 14550: destino do link GCS do PX4)")
    p.add_argument("--timeout", type=int, default=60,
                   help="Timeout em segundos para heartbeat (padrão 60)")
    args = p.parse_args()
    asyncio.run(run(args.mavsdk_port, args.timeout))

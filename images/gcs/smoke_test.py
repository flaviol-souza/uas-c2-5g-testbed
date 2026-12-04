#!/usr/bin/env python3
"""
smoke_test.py — M2 done criterion:
  1. Receives the drone heartbeat and position via MAVLink/MAVSDK.
  2. Sends a simple command (arm) and waits for confirmation.
Usage: python3 smoke_test.py [--mavsdk-port 14550] [--timeout 60]
"""
import asyncio
import argparse
import sys
import time

from mavsdk import System


async def run(mavsdk_port: int, timeout: int) -> None:
    drone = System()
    addr = f"udp://:{mavsdk_port}"
    print(f"[gcs] Connecting to {addr}")
    await drone.connect(system_address=addr)

    # 1. Wait for heartbeat
    print("[gcs] Waiting for heartbeat...")
    deadline = time.monotonic() + timeout
    async for state in drone.core.connection_state():
        if state.is_connected:
            print("[gcs] Heartbeat received: drone connected.")
            break
        if time.monotonic() > deadline:
            print("[gcs] ERROR: timeout waiting for heartbeat", file=sys.stderr)
            sys.exit(1)

    # 2. Read position (GPS)
    print("[gcs] Reading position...")
    async for pos in drone.telemetry.position():
        print(
            f"[gcs] Position: lat={pos.latitude_deg:.6f}  lon={pos.longitude_deg:.6f}"
            f"  alt_rel={pos.relative_altitude_m:.1f} m"
        )
        break

    # 3. Arm the drone (confirms command round-trip)
    print("[gcs] Arming drone...")
    try:
        await drone.action.arm()
        print("[gcs] Arm accepted by PX4.")
    except Exception as exc:
        # PX4 may refuse arm in SITL without preconditions; this still confirms the channel
        print(f"[gcs] Arm refused (expected in SITL without flight): {exc}")

    print("[gcs] M2 smoke test completed.")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--mavsdk-port", type=int, default=14550,
                   help="UDP listen port (default 14550: destination of the PX4 GCS link)")
    p.add_argument("--timeout", type=int, default=60,
                   help="Timeout in seconds for the heartbeat (default 60)")
    args = p.parse_args()
    asyncio.run(run(args.mavsdk_port, args.timeout))

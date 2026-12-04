# Execution plan — C2/5G testbed (stages on user command)

Recorded on 2026-12-03. Execution in stages, each one starting only on explicit command.
PhD project: reproducibility and documentation come first.

## Principle

Shortest path to the first MAVLink packet crossing the 5G user plane.
No Containernet at the start: free5GC in `docker compose` first (it already ships UERANSIM).
A 5G problem is not mixed with a topology problem.

## Stage 0 — prepare the host (≈1 h)

- `uname -r` (note the kernel), `grep -c avx /proc/cpuinfo` (>0, MongoDB)
- `sudo apt -y install git gcc g++ cmake autoconf libtool pkg-config libmnl-dev libyaml-dev`
- Docker Engine + Compose v2 from the official docs (not Docker Desktop)
- `sudo modprobe sctp && lsmod | grep sctp` (NGAP/N2 uses SCTP)
- gtp5g v0.9.5 (required by free5gc-compose; kernels 5.4–7.0.x, covers 24.04's 6.8):
  `git clone --branch v0.9.5 --depth 1 https://github.com/free5gc/gtp5g.git`
  `make clean && make && sudo make install` → `lsmod | grep gtp5g`
- Create the `c2-testbed/` repository under git, with `VERSIONS.md` and `logbook.md`

Criterion: all checks pass; gtp5g shows up in lsmod.

## Stage 1 — 5G core up

- `git clone https://github.com/free5gc/free5gc-compose.git && cd free5gc-compose`
- `docker compose pull && docker compose up -d`
- `docker compose ps` → all running; `docker logs amf|upf` without PFCP/gtp5g errors
- Register a subscriber in the WebConsole (normally http://localhost:5000; check port/login)

Criterion: containers running and the AMF logs "NG Setup" with the gNB.

## Stage 2 — first UE with a PDU session

- The compose `ueransim` service works only as a gNB; first UE inside it:
  `docker exec -it ueransim bash`, `./nr-ue -c config/uecfg.yaml`
  → "PDU Session establishment is successful"
  `ip a show uesimtun0` (pool 10.60.x.x), `ping -I uesimtun0 -c 4 8.8.8.8`
- Then move the UE to its own container: subscriber in the WebUI, ID in the
  `supi` field of `config/uecfg.yaml`; `linkIp` of `config/gnbcfg.yaml` = `gnb.free5mc.org`
  (sic — check; it should be `gnb.free5gc.org`); `ue` service with image
  `free5gc/ueransim:latest` and command `./nr-ue -c ./config/uecfg.yaml`

Criterion: the ping leaves through `uesimtun0` from a separate `ue` container.

## Stage 3 — drone inside the UE (more iteration)

- PX4 SITL in a container with `network_mode: "service:ue"` → sees `uesimtun0`
- GCS in `privnet` (data-network side), `command: sleep infinity` + MAVSDK
- mavlink-router in the drone namespace: PX4 at `127.0.0.1:14550` → `GCS_IP:14550`
- `ip route add GCS_IP dev uesimtun0` (force the 5G path)
- Downlink at the GCS: `ip route add 10.60.0.0/16 via UPF_IP`

Criterion (smoke test):
1. MAVSDK on the GCS receives heartbeat and position
2. `tcpdump -i any udp port 2152` on the host shows MAVLink in GTP-U
3. Baseline RTT (no load, no tc) noted in the logbook

## Stage 4 — only afterwards, the real topology (Containernet)

- gNB in its own node; UDP/4997 ue↔gnb radio over a link shaped with tc
- first emulated "cell"

## Note on this session

The original plan says "I have no access to your machine" — in this Kiro Crew session
I DO have access to the host (Linux, /home/souza). I run the stages myself and paste
the outputs here, always on explicit user command per stage.

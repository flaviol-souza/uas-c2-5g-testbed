# uas-c2-5g-testbed

A reproducible 5G testbed for **command-and-control (C2) of BVLOS drones**, built for a PhD thesis at ITA.

A simulated drone (PX4 SITL + Gazebo) talks to a ground control station (GCS) **only through a real 5G core** (free5GC) and a simulated RAN (UERANSIM). The radio is abstract: one `tc` queue per cell inside the gNB node, driven by a capacity trace. The testbed measures C2 latency at the application layer with a validated probe.

> **Status (v1 in progress):** M0–M3 and M3.1 done: host, 5G core, drone over 5G, validated probe, trace-driven radio, RLS control kept out of the data queue. Next: M4a (K cells and cell switch, no load). Scope, criteria and plan: [`docs/roadmap.md`](docs/roadmap.md). Every step, problem and measurement: [`logbook.md`](logbook.md).

## Architecture

![Testbed architecture](docs/img/architecture.svg)

Solid boxes exist in v1; dashed boxes marked *(planned)* (USS, USSF, θ₁ edge agent, θ₂, background load) are outside v1. The core and the gNB are real at the protocol level (N2, N3, N4, N6); only the radio is abstract.

- **The UE has no path to the GCS except the 5G user plane.** Three Docker networks: `ran` (UE ↔ gNB radio link, UDP/4997), `privnet` (core, N2/N3/N4), `dn` (UPF ↔ GCS, N6). `ue` is only on `ran`; `gcs` is only on `dn`. The topology enforces this, not a route someone must remember.
- The PX4 container shares the network namespace of the `ue` container (`network_mode: service:ue`), like an onboard computer behind a modem.
- The UE opens two PDU sessions with fixed roles:

| Session | S-NSSAI | UE pool | Use |
|---|---|---|---|
| PSI 2 | SST 1, SD 112233 | `10.61.0.0/16` | **C2** (MAVLink, latency probe) |
| PSI 1 | SST 1, SD 010203 | `10.60.0.0/16` | payload (reserved) |

  The interface name (`uesimtun0/1`) changes between sessions, so scripts select the C2 interface by its pool prefix, never by name.
- The UPF does **not** NAT traffic from the UE pools to `dn`, so the GCS sees the drone's real IP (`10.61.x.x`).

## Requirements

| Item | Requirement |
|---|---|
| OS | Linux with a real kernel (native or full VM). WSL2 and Docker Desktop do **not** work: `gtp5g` is a kernel module. |
| Tested on | Ubuntu 22.04.5, kernel 6.8.0-149, 12 vCPU, 31 GB RAM |
| Sizing | 8 vCPU / 16 GB for one drone. In a VM, reserve dedicated vCPUs. |
| CPU | AVX (MongoDB 4.4 used by free5GC) |
| Software | Docker Engine + Compose v2; `gcc-12` and kernel headers (for `gtp5g` via DKMS) |
| Kernel modules | `sctp`, `gtp5g` v0.9.5; `ifb`, `sch_htb`, `sch_netem`, `cls_u32`, `act_mirred`, `sch_ingress` for the radio |

Exact versions, commits and image digests are pinned in [`VERSIONS.md`](VERSIONS.md). Change them only on purpose, and record the change in `VERSIONS.md` and `logbook.md`.

## Security note

The host scripts load kernel modules and change `/sys` through **privileged containers**. Membership in the `docker` group is therefore equivalent to root on the host. This is acceptable on a dedicated lab machine; on a shared host, agree on it with the administrator first. The free5GC WebConsole (default login `admin/free5gc`) is published on `127.0.0.1` only.

## Repository layout

```
uas-c2-5g-testbed/
├── host/              kernel modules (gtp5g via DKMS, sctp, tc modules), CPU power mode
├── compose/           compose override, UE and gNB configs, subscribers, up / down / check
├── images/            drone (PX4 + Gazebo), gcs (MAVSDK, capture), cell (radio controller)
├── tools/             c2probe, cellctl (radio), analysis, outliers, aggregation, data packaging
├── third_party/       free5gc-compose (git submodule, pinned to v4.3.0, never edited)
├── data/manifests/    SHA-256 manifests, run metadata, aggregates, image package lists (in git)
├── docs/              roadmap, execution plan, data policy, upstream issue drafts, figures
├── results/           raw output per run (git-ignored; published as GitHub Release assets)
├── VERSIONS.md        pinned versions, commits and digests
└── logbook.md         dated lab notebook: decisions, problems, corrections, measurements
```

Clone with the submodule:

```bash
git clone --recurse-submodules git@github.com:flaviol-souza/uas-c2-5g-testbed.git
# or, in an existing clone:
git submodule update --init --recursive
```

Never edit files inside `third_party/`. Our changes live in `compose/` and are layered over the submodule with `docker compose -f`. The free5GC NRF rewrites `cert/nrf.pem` inside the submodule at run time, so the submodule is marked `ignore = dirty` in `.gitmodules`.

## Quick start

```bash
# 1. Kernel modules (once per boot, or after a kernel update)
./host/dkms-register-gtp5g.sh           # once: DKMS registration
./host/load-modules.sh

# 2. Start everything: core, subscribers, cell controller, UE, drone, GCS
./compose/up.sh                         # ~2 min; PX4 needs another ~45 s

# 3. Run the checks
./compose/check.sh                      # prints "ALL OK" on success, exits non-zero otherwise

# 4. Smoke test: heartbeat, position, arm
docker exec gcs python3 /gcs/smoke_test.py

# 5. Stop: saves the logs of the run to results/<run>/, then removes containers and networks
./compose/down.sh                       # --purge also drops the MongoDB volume (up.sh re-provisions)
```

`up.sh` runs in three phases, because the subscriber must exist before the UE registers: (1) core and gNB; (2) subscriber provisioning; (3) cell controller, UE, drone, GCS. Options: `C2_CORE_ONLY=1`, `FREE5GC_SKIP_PROVISION=1`, `C2_PERF_MODE=1` (CPU performance mode), `C2_CPUSET_NET=4,5,10,11 C2_CPUSET_SIM=2,3,8,9` (pin the network path and the drone to separate whole physical cores; check `lscpu -e`), `C2_TELEMETRY_PROFILE=<profile>`.

## What `check.sh` verifies

- All 17 expected containers are running with no restarts; the gNB got the NG Setup response; the UE has both PDU sessions.
- `ue` and `gcs` share no Docker network, and a ping forced through the UE's `eth0` does not reach the GCS.
- The C2 session is the one in `10.61.0.0/16`, the route to the GCS goes through it, and the UPF does not NAT UE traffic toward `dn`.
- A capture shows **no** MAVLink in clear text on the UE's `eth0`, MAVLink on the C2 tunnel, and GTP-U (UDP/2152) on the host.
- `tc` exists only on the gNB `ran` interface and `ifb0`; N3 and the UPF are not shaped; the `ran` link carries only RLS.
- The CPU sets of the measurement containers are exactly the requested ones, and the drone applied the requested telemetry profile.

## Measuring C2 latency

The KPI is the C2 delay at the **application layer**, not ICMP. `tools/c2probe.py` is a UDP echo between the GCS (client) and the drone (server) at a fixed rate; each packet carries a sequence number and timestamps.

```bash
docker exec -d drone python3 /tools/c2probe.py server                 # inside the drone's namespace
docker exec gcs python3 /tools/c2probe.py client \
    --dst 10.61.0.1 --rate 25 --size 100 --duration 200 --out /results/<run>/probe.csv
```

- Message sizes follow 3GPP TS 22.125 Table 7.2-1: 100 B (steer to waypoints) and 24 B (direct stick steering).
- It reports RTT and both one-way delays (GCS→drone, drone→GCS) with p50, p99, p99.9 and max, plus loss. Timestamps use `CLOCK_MONOTONIC`, one clock for all containers (same kernel).
- **The probe checks itself:** it exits with code 3 if the achieved send rate is more than 5% off the requested one. A run that exits non-zero is invalid.
- **Calibrate first:** server and client in the same namespace over loopback (`--dst 127.0.0.1`) give the noise of the instrument alone.

Validation so far (all from tool output; details and data hashes in the logbook):

- **Probe vs real C2:** `tools/m2-crosscheck.sh` runs the probe and MAVLink `TIMESYNC` together. With +10 ms injected, both shift by 10.07 and 10.03 ms (p50). The capture shows the MAVLink only inside GTP-U.
- **Trace-driven radio:** `tools/m3-step.sh` (1 Mb/s → 100 kb/s → 1 Mb/s). Over 5 repetitions the mean error per step is −0.43%, +0.25% and −0.39% of the predicted added delay (`data/manifests/m3_rep_2026-12-04_aggregate.md`).
- **RLS control out of the data queue:** sharing the queue, the p99 of the 100 kb/s step is 37.1 ms and 27–28 samples per run wait behind a UERANSIM heartbeat. With `--control bypass`, the p99 falls to 32.2–32.8 ms and that count goes to 0 (`data/manifests/m3_ctl_*_aggregate.md`).

### Abstract radio

One cell is one HTB class on the gNB's `ran` link, with a `netem rate R limit N` leaf that models per-packet serialization and the queue. Downlink is shaped on egress of the gNB `ran` interface, uplink on ingress through `ifb0`. Only RLS (UDP/4997) is shaped. `tools/cellctl.py` runs in the `cell` container (gNB network namespace) and follows a capacity trace every 100 ms; it exits with code 3 if its update rate drifts more than 5%.

RLS control (heartbeats, system information) is an emulator artifact. By default (`--control bypass`) it goes to its own class outside the data queue, and its mean rate (645 b/s down, 525 b/s up) is deducted from the data capacity. This is a simplification: real signalling has priority but still uses radio resources in every slot; the model keeps only its average share. `--control shared` reproduces the old behaviour. Overhead arithmetic and predictions: [`tools/overhead.md`](tools/overhead.md).

`tools/m3-outliers.py` explains every probe point above the step median + 1 ms from the `ran` capture (heartbeat, system information, UE side, `tc` update, or host load by a fixed criterion), or marks it "not explained". The host-load class is reported separately, with the base rate of its criterion over all samples.

### C2 telemetry profile

`C2_TELEMETRY_PROFILE` selects the MAVLink streams the drone sends to the GCS (`tools/telemetry/<profile>.txt`), derived from TS 22.125 Table 7.2-1. The applied profile and its file hash are recorded in every run's metadata.

| Profile | Use | Measured MAVLink payload |
|---|---|---|
| `waypoints` | **default in v1**: steer to waypoints, 84–140 B every 1 s | 1.08 kb/s |
| `stick` | stress test only, **not conformant**: direct stick requires video, which is not included | 22.1 kb/s |
| `px4-default` | debugging only: the PX4 SITL lab streams | 123.8 kb/s |

## Measurement conditions

- Always on AC power (the measuring scripts refuse to run on battery).
- No browser or other heavy application on the host during measurements. For the cleanest runs, start `tools/quiet-session.sh` from a plain terminal and leave the machine alone. It runs the CPU-isolation test (two CPU sets: network path and drone), the CPU power-mode blocks (`tools/perf-ab.sh`), the aggregates and the pinning verdict (`tools/isolation-verdict.py`, rule fixed in advance), all interleaved in the same boot.
- Comparisons between conditions use repeated runs (3 to 5 per condition), interleaved A, B, A, B in the same boot, and at least 2 boots for published results.
- Every run records host load per process (`tools/procload.py`), temperature, CPU frequency and governor, power source, container CPU sets and the telemetry profile.
- Every results table is produced by a tool (`tools/m3-aggregate.py`), never by hand. Runs with an instrument failure (probe or controller off rate, empty capture) are excluded and listed; failed results (step outside tolerance, radio link failure) stay in and are flagged.

## Data

Raw data (CSV, pcap) is not in git. SHA-256 manifests are in `data/manifests/`; raw files are GitHub Release assets; Zenodo at publication. See [`docs/DATA.md`](docs/DATA.md).

## Adding a drone

Copy `compose/subscribers/drone-001.json`, change `ueId`, `permanentKeyValue`, `opcValue` and `gpsis`, and run `compose/provision-subscribers.sh`. Subscribers live in versioned files, never only in the MongoDB.

## Roadmap

| Milestone | Content | State |
|---|---|---|
| M0 | Host and repository | done |
| M1 | 5G core and first UE | done |
| M2 | Drone over 5G, validated probe | done |
| M3 | Trace-driven abstract radio | done |
| M3.1 | RLS control out of the data queue | done |
| M4a | K cells and cell switch (H0), no load | v1, next |
| Demo | QGroundControl demonstration profile | v1 |
| Artifact | Artifact README, evaluation VM, minimal test, tag `v1.0` | v1 |
| M4c | Pluggable background-load interface | optional in v1 |
| After v1 | M4b application profiles, M4d load models, M5 θ₁, M6 θ₂, M7 USSF, M8 automation | planned |

## Known limitations

- The radio is abstract: UERANSIM has no scheduler, and the radio link is a UDP flow (port 4997) shaped with `tc`.
- RLS control is modelled by its mean rate only (see above).
- Ubuntu 22.04 is used instead of the planned 24.04 (same 6.8 kernel).
- Secure Boot must stay off, or DKMS-built modules must be signed. Keep `gcc-12` installed for DKMS rebuilds.
- `cell`, `drone` and `ue` share another container's network namespace (`network_mode: service:...`). If `ueransim` or `ue` restarts, the dependents lose their network; `check.sh` catches this by requiring zero restarts.
- Cells do not borrow from each other (`rate = ceil` per class), but the HTB classes are never the limit (1 Gb/s): the `netem` leaf of each cell does the limiting. The number of cells is capped at 9 (netem handle numbering).
- `pyroute2` 0.9.5 and 0.9.7 fail to change a `netem` rate (`ERANGE`); the controller uses the `tc` CLI (`docs/upstream/pyroute2-netem-erange.md`).

## License

MIT, see [`LICENSE`](LICENSE). Third-party components keep their own licenses (to be verified before the artifact release): free5GC (Apache-2.0), UERANSIM (GPL-3.0), PX4 (BSD-3-Clause), MAVSDK (BSD-3-Clause), gtp5g (GPL-2.0).

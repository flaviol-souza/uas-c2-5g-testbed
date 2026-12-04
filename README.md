# uas-c2-5g-testbed

A reproducible 5G testbed for **command-and-control (C2) of BVLOS drones**, built for a PhD thesis at ITA.

A simulated drone (PX4 SITL + Gazebo) talks to a ground control station (GCS) **only through a real 5G core** (free5GC) and a simulated RAN (UERANSIM). The testbed measures how C2 latency behaves in that network. The measurements feed the thesis contributions on C2 delay under background load, QoS/handover thresholds (θ₁, θ₂), and flight-plan-driven network preparation.

> **Status:** Milestone M2 done (drone over 5G, MAVLink inside GTP-U, application-level latency probe). Next: M3 (Containernet topology and abstract radio). Work advances one stage at a time; see [`logbook.md`](logbook.md).

## Architecture

```
            ran (internal)            privnet                     dn (internal, N6)
  ┌────────────────────────┐   ┌──────────────────────┐   ┌────────────────────────┐
  │ drone (PX4 + Gazebo)   │   │ AMF SMF NRF PCF ...  │   │                        │
  │   shares the netns of  │   │ free5GC core         │   │  gcs  10.100.201.18    │
  │ ue (UERANSIM nr-ue)    │   │                      │   │  (MAVSDK, c2probe)     │
  │   uesimtunN ◄── PDU ──────►│ gNB (nr-gnb) ──N3──► UPF ──────────N6──────────►  │
  └────────────────────────┘   └──────────────────────┘   └────────────────────────┘
        radio link: UDP/4997        N2 (SCTP), N3 (GTP-U/2152)
```

- **The UE has no path to the GCS except the 5G user plane.** `ue` is only on `ran`; `gcs` is only on `dn`. The topology enforces this, not a route someone must remember.
- The PX4 container shares the network namespace of the `ue` container (`network_mode: service:ue`). PX4 sees the 5G tunnel like an onboard computer sees a modem.
- The UE opens two PDU sessions. Their roles are fixed:

| Session | S-NSSAI | UE pool | Use |
|---|---|---|---|
| PSI 2 | SST 1, SD 112233 | `10.61.0.0/16` | **C2** (MAVLink, latency probe) |
| PSI 1 | SST 1, SD 010203 | `10.60.0.0/16` | payload (reserved) |

  The interface name (`uesimtun0/1`) depends on which session comes up first. Scripts select the C2 interface by its pool prefix, never by name.
- The UPF does **not** NAT traffic from the UE pools to `dn`, so the GCS sees the drone's real IP (`10.61.x.x`).

## Requirements

| Item | Requirement |
|---|---|
| OS | Linux with a real kernel (native or full VM). WSL2 and Docker Desktop do **not** work: `gtp5g` is a kernel module. |
| Tested on | Ubuntu 22.04.5, kernel 6.8.0-149, 12 vCPU, 31 GB RAM |
| Sizing | 8 vCPU / 16 GB for one drone. More drones need a larger host. |
| CPU | AVX (MongoDB 4.4 used by free5GC) |
| Software | Docker Engine + Compose v2, `gcc-12` and kernel headers (for `gtp5g`) |
| Kernel modules | `sctp`, `gtp5g` v0.9.5 |

Exact versions and commits are pinned in [`VERSIONS.md`](VERSIONS.md). Change them only on purpose, and record the change in both `VERSIONS.md` and `logbook.md`.

## Repository layout

```
uas-c2-5g-testbed/
├── host/                       host preparation (kernel modules)
│   ├── load-modules.sh         loads sctp + gtp5g; aborts if the module does not match `uname -r`
│   ├── dkms-register-gtp5g.sh  registers gtp5g in DKMS (rebuilds on kernel updates)
│   └── dkms.conf
├── compose/                    free5GC + UE + drone + GCS
│   ├── env.sh                         paths and variables shared by the scripts (relative to the repo root)
│   ├── docker-compose.override.yaml   networks, ue, drone, gcs, log limits; layered over the submodule's compose
│   ├── gnbcfg.yaml, uecfg.yaml        UERANSIM configuration (mounted over the submodule's files)
│   ├── subscribers/*.json             one file per drone (subscription, slices, SM policy)
│   ├── provision-subscribers.sh       creates subscribers through the WebUI REST API
│   ├── up.sh  down.sh  check.sh       start, stop and test the testbed
│   └── baseline_rtt_etapa1.txt        raw ICMP baseline from stage 1
├── images/
│   ├── drone/                  PX4 v1.18.0 SITL + Gazebo Harmonic, headless
│   └── gcs/                    Python + MAVSDK (<4), tcpdump, iproute2
├── tools/c2probe.py            application-level C2 latency probe (the thesis KPI)
├── third_party/free5gc-compose git submodule, pinned to v4.3.0 (never edited)
├── docs/                       project plan and execution roadmap
├── results/                    measurement output (git-ignored)
├── VERSIONS.md                 pinned versions and commits
└── logbook.md                  dated lab notebook: decisions, problems, measurements
```

`free5gc-compose` is a **git submodule** pinned to an exact commit. Clone with submodules:

```bash
git clone --recurse-submodules git@github.com:flaviol-souza/uas-c2-5g-testbed.git
# or, in an existing clone:
git submodule update --init --recursive
```

Never edit files inside `third_party/`. Our changes live in `compose/` and are layered over the submodule by `docker compose -f`. At run time the free5GC NRF rewrites `cert/nrf.pem` inside the submodule; the submodule is marked `ignore = dirty` in `.gitmodules` for that reason. To update free5GC on purpose: `git -C third_party/free5gc-compose checkout <tag>`, then commit the new pointer here and record it in `VERSIONS.md` and `logbook.md`.

## Quick start

```bash
# 1. Kernel modules (once per boot, or after a kernel update)
./host/dkms-register-gtp5g.sh           # once: DKMS registration
./host/load-modules.sh

# 2. Start everything: core, subscribers, UE, drone, GCS
./compose/up.sh                         # ~2 min; PX4 needs another ~45 s

# 3. Run the checks
./compose/check.sh                      # prints "TUDO OK" ("ALL OK") on success

# 4. Smoke test: heartbeat, position, arm
docker exec gcs python3 /gcs/smoke_test.py

# 5. Stop and remove containers and networks
./compose/down.sh                       # saves logs to results/<run>/, then removes containers; --purge also drops the MongoDB volume
```

`up.sh` runs in three phases, because the subscriber must exist before the UE registers:

1. core and gNB;
2. UPF NAT exemption and subscriber provisioning;
3. `ue`, `drone`, `gcs`.

Options: `C2_CORE_ONLY=1` starts only the core; `FREE5GC_SKIP_PROVISION=1` skips provisioning.

Both `host/` scripts need only access to the Docker daemon (the `docker` group), not `sudo`. They run a privileged container that mounts `/usr/src`, `/var/lib/dkms` and `/lib/modules`. This is equivalent to root on the host, which is acceptable for a lab host only. See the security note in `VERSIONS.md`.

## What `check.sh` verifies

- All containers are up; the gNB received the NG Setup response; the UE has its PDU sessions.
- `ue` and `gcs` share no Docker network; a ping forced through the UE's `eth0` does not reach the GCS.
- The C2 session is the one in `10.61.0.0/16`, the route to the GCS goes through it, and the UPF does not NAT UE traffic toward `dn`.
- A capture shows **no** MAVLink in clear text on the UE's `eth0`, MAVLink on the C2 tunnel, and GTP-U (UDP/2152) on the host.

It exits non-zero on any failure, so a silent bypass of the 5G path stops the experiment.

## Measuring C2 latency

The thesis KPI is the C2 delay at the **application layer**, not ICMP. `tools/c2probe.py` is a UDP echo between the GCS (client) and the drone (server) at a fixed rate. Each packet carries a sequence number and timestamps.

```bash
# server, inside the drone's namespace
docker exec -d drone python3 /tools/c2probe.py server

# client, on the GCS: 25 Hz, 100-byte packets, 200 s, per-packet CSV
docker exec gcs python3 /tools/c2probe.py client \
    --dst 10.61.0.1 --rate 25 --size 100 --duration 200 \
    --out /results/m2_baseline_2026-12-04/baseline_100B_25Hz.csv
```

- Packet sizes follow 3GPP TS 22.125: about 100 B (steer to waypoints) and 24 B (direct stick, the minimum).
- It reports RTT and the one-way delays (GCS→drone, drone→GCS) with p50, p99, p99.9 and max, plus loss.
- Timestamps use `CLOCK_MONOTONIC`, which is one clock for all containers (they share the kernel), so one-way delays are valid. It is immune to NTP steps and is not comparable to wall-clock time.
- **The probe checks itself.** At the end it prints the send rate it actually achieved and exits with code 3 if that rate is more than 5% off the requested one. A measurement that exits non-zero is invalid.
- **Calibrate the instrument** before trusting tail values: run server and client in the same namespace over loopback (`--dst 127.0.0.1`). That measures the noise of Python and host scheduling alone.
- Use the pool IP the UE actually received (`docker exec ue ip -4 -br a`). It is not fixed.

Baseline of the current topology (no tc, no background load, PX4 + Gazebo running; 25 Hz for 200 s = 5000 samples per run; achieved rate 25.000 Hz; 0 loss; 2026-12-04):

| Packet | RTT p50 | RTT p99 | RTT p99.9 | RTT max | GCS→drone p99 | drone→GCS p99 |
|---|---|---|---|---|---|---|
| 100 B | 0.376 ms | 0.941 ms | 2.073 ms | 4.905 ms | 0.573 ms | 0.401 ms |
| 24 B | 0.340 ms | 1.041 ms | 2.972 ms | 8.753 ms | 0.531 ms | 0.388 ms |
| *loopback, no 5G (instrument noise)* | *0.068 ms* | *0.122 ms* | *0.251 ms* | *2.117 ms* | | |

p99.9 over 5000 samples rests on 5 points; use 30 000 samples or more before quoting it. The Gazebo real-time factor, sampled every 10 s during the three runs, stayed between 0.988 and 1.008. Raw data and SHA-256 sums are listed in `logbook.md`. An earlier baseline was measured in a burst, not at 25 Hz; see the correction in the logbook.

## Adding a drone

Copy `compose/subscribers/drone-001.json`, then change `ueId`, `permanentKeyValue`, `opcValue` and `gpsis`. Run `compose/provision-subscribers.sh`. Subscribers live in versioned files, never only in the MongoDB.

## Reproducibility rules

- Every manual change must become a versioned script. Check it with `down.sh --purge`, `up.sh`, `check.sh`.
- Latency baselines use a destination **inside** the testbed, on the data network side, with thousands of samples. Never measure against external hosts.
- Record each experiment in `logbook.md`: date, versions, host load, command, result. Raw data goes in `results/`, outside git.
- Do not mix 5G problems with topology problems. A new layer starts only when the previous milestone's check passes.

## Roadmap

| Milestone | Content | State |
|---|---|---|
| M0 | Host and repository | done |
| M1 | free5GC core and first UE | done |
| M2 | Drone over 5G, MAVLink in GTP-U, KPI probe | done (pending: MAVLink TIMESYNC cross-check, `tshark` GTP dissection) |
| M3 | Containernet topology, abstract radio with `tc` | next |
| M4 | Cells, background load, handover | planned |
| M5 | θ₁: edge agent requests QoS | planned |
| M6 | θ₂: cell controller switches cells | planned |
| M7 | USSF with flight-plan windows | planned |
| M8 | Experiment automation | planned |

## Known limitations

- The radio is abstract: UERANSIM has no scheduler, and the radio link is a UDP flow (port 4997) that will be shaped with `tc`.
- Ubuntu 22.04 is used instead of the planned 24.04. The kernel is 6.8 in both cases.
- Stage 1 ICMP baseline (`compose/baseline_rtt_etapa1.txt`) was taken on the earlier single-network topology and is kept for history. Use the `c2probe` baseline.
- Secure Boot must stay off, or DKMS-built modules must be signed.
- Keep `gcc-12` installed. DKMS needs it to rebuild `gtp5g` on the next kernel update.

## License

MIT, see [`LICENSE`](LICENSE). Third-party components keep their own licenses (listed from memory; verify before publishing): free5GC (Apache-2.0), UERANSIM (GPL-3.0), PX4 (BSD-3-Clause), MAVSDK (BSD-3-Clause), gtp5g (GPL-2.0).

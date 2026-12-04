# uas-c2-5g-testbed

A reproducible 5G testbed for **command-and-control (C2) of BVLOS drones**, built for a PhD thesis at ITA.

A simulated drone (PX4 SITL + Gazebo) talks to a ground control station (GCS) **only through a real 5G core** (free5GC) and a simulated RAN (UERANSIM). The testbed measures how C2 latency behaves in that network. The measurements feed the thesis contributions on C2 delay under background load, QoS/handover thresholds (θ₁, θ₂), and flight-plan-driven network preparation.

> **Status:** Milestone M2 closed (drone over 5G, MAVLink inside GTP-U, application-level latency probe cross-checked against MAVLink TIMESYNC). M3 closed (abstract radio on the gNB `ran` link, validated with a capacity step trace). Next: M4. Work advances one stage at a time; see [`logbook.md`](logbook.md).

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
├── images/
│   ├── drone/                  PX4 v1.18.0 SITL + Gazebo Harmonic, headless
│   └── gcs/                    Python + MAVSDK (<4), tcpdump, iproute2
├── tools/                      c2probe.py (the thesis KPI), timesync_check.py, m2-crosscheck.sh, data scripts
├── data/manifests/             SHA-256 manifests, run metadata, image package lists (in git)
├── third_party/free5gc-compose git submodule, pinned to v4.3.0 (never edited)
├── docs/                       project plan, execution roadmap, DATA.md (data policy)
├── results/                    raw measurement output (git-ignored; published as GitHub Release assets)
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

## CPU power mode

Deep CPU idle states add delay between packets, which matters at ~0.3 ms. `host/perf-mode.sh` can pin the `performance` governor and disable deep C-states (`status`, `verify`, `set`, `restore`). It is off by default; enable it with `C2_PERF_MODE=1 ./compose/up.sh`, and enforce it in the checks with `C2_REQUIRE_PERF=1 ./compose/check.sh`. Every run records the current CPU power state in its metadata (`tools/run-meta.sh`). `tools/perf-ab.sh` measures the baseline under both conditions.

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

### Cross-check against the real C2 (M2 closing)

`tools/m2-crosscheck.sh` runs `c2probe` and MAVLink `TIMESYNC` (PX4 answers with the timestamp it received) **at the same time**, both at 25 Hz, over the same 5G path. Phase B adds 10 ms with `tc netem` on the UE's C2 tunnel and always removes it afterwards.

| Phase | c2probe RTT p50 / p99 | MAVLink TIMESYNC RTT p50 / p99 |
|---|---|---|
| A: no perturbation | 0.294 / 0.496 ms | 0.364 / 0.521 ms |
| B: +10 ms netem | 10.364 / 10.462 ms | 10.394 / 10.551 ms |
| shift A→B (p50) | +10.070 ms | +10.030 ms |

Both instruments follow the injected delay to within 0.04 ms, and TIMESYNC sits about 0.03–0.07 ms above the probe (PX4 processing). The probe measures what the C2 sees.

`tools/pcap-mavlink-summary.sh` decodes the capture of that run: 20 502 GTP-U packets on two TEIDs; inner flow `10.61.0.1:18570 → 10.100.201.18:14550` with 17 502 packets, all starting with `0xfd` (MAVLink v2) and decoding to `ATTITUDE`, `LOCAL_POSITION_NED`, `GLOBAL_POSITION_INT`, `TIMESYNC` and others. The `tshark` in the GCS image (4.4.19) has no MAVLink dissector, so it decodes GTP and the inner UDP, and `pymavlink` decodes the MAVLink payload.

### Abstract radio (M3)

One cell is one HTB class on the gNB's `ran` link, with a `netem rate R limit N` leaf that models serialization and queueing. Downlink is shaped on egress of the gNB `ran` interface, uplink on ingress through `ifb0`. Only RLS (UDP/4997) is shaped; N3 and the UPF are never shaped (`check.sh` verifies this). `tools/cellctl.py` runs in the `cell` container, in the gNB network namespace, and follows a capacity trace every 100 ms.

RLS control traffic (heartbeats, system information) is an emulator artifact: by default (`--control bypass`) it goes to its own class outside the data queue, and its mean rate (645 b/s down, 525 b/s up) is deducted from the data capacity. This removed the heartbeat tail: the p99 of the 100 kb/s step fell from 37.1 ms to 32.2–32.8 ms. `tools/m3-outliers.py` explains every probe point above the step median + 1 ms from the `ran` capture, or marks it "not explained".

The overhead arithmetic and the predictions are in [`tools/overhead.md`](tools/overhead.md). Step test `tools/m3-step.sh` (1 Mb/s → 100 kb/s → 1 Mb/s): predicted added RTT 3.136 / 31.360 / 3.136 ms, measured 3.098 / 31.353 / 3.105 ms (error −1.2 / −0.0 / −1.0%), no radio link failure.

### C2 telemetry profile

`C2_TELEMETRY_PROFILE` selects the MAVLink streams the drone sends to the GCS (`tools/telemetry/<profile>.txt`), derived from 3GPP TS 22.125 Table 7.2-1. Measured payload: `px4-default` 123.8 kb/s, `waypoints` 1.08 kb/s, `stick` 22.1 kb/s. The applied profile is recorded in every run's metadata.

## Data

Raw data (CSV, pcap) is not in git. Manifests with SHA-256 are in `data/manifests/`; raw files are GitHub Release assets. See [`docs/DATA.md`](docs/DATA.md).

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
| M2 | Drone over 5G, MAVLink in GTP-U, KPI probe | **done** |
| M3 | Abstract radio: `tc` HTB + netem on the gNB `ran` link (compose, no Containernet) | **done** (one cell, no load) |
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

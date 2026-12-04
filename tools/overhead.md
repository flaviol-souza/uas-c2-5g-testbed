# Overhead on the `ran` link and expected delays (M3)

One place for the arithmetic. The M3 prediction depends on it, and it was written **before** the step test was run.

## What crosses the `ran` link

Radio link simulation (RLS) of UERANSIM: UDP port 4997 between `nr-ue` and `nr-gnb`. User data travels as an RLS `PDU_TRANSMISSION`.

Sources, UERANSIM `master` (commit `4f45e18f80b0684f7d6e29f1fea0f579e9243d68`, read 2026-12-04; the image binary reports `v3.3.0`, built from `master` by `third_party/free5gc-compose/ueransim/Dockerfile`):

- `src/lib/rls/rls_pdu.cpp`, `EncodeRlsMessage`: header = 1 (compat) + 3 (version) + 1 (type) + 8 (sti) = **13 B**. `PDU_TRANSMISSION` adds pduType 1 + pduId 4 + payload 4 + length 4 = **13 B**. `PDU_TRANSMISSION_ACK` adds 4 + 4 per id. `HEARTBEAT` adds 12 B; `HEARTBEAT_ACK` adds 4 B.
- `src/ue/rls/udp_task.cpp` lines 21-23 and `src/gnb/rls/udp_task.cpp` lines 23-25: `LOOP_PERIOD = 1000` ms (a heartbeat every second), `RECEIVE_TIMEOUT = 200` ms, `HEARTBEAT_THRESHOLD = 2000` ms. A cell is dropped when no heartbeat ack arrives for more than 2000 ms.

## Frame sizes seen by `tc` (egress qdisc length = Ethernet frame without FCS)

| Frame | Computation | Bytes |
|---|---|---|
| Probe, 100 B payload | 14 eth + 20 IP + 8 UDP + 26 RLS + (20 IP + 8 UDP + 100) | **196** |
| Probe, 24 B payload | same, payload 24 | **120** |
| RLS PDU ack (1 id) | 14 + 20 + 8 + (13 + 4 + 4) | **63** |
| RLS heartbeat | 14 + 20 + 8 + (13 + 12) | **67** |
| RLS heartbeat ack | 14 + 20 + 8 + (13 + 4) | **59** |

(The inner 20 + 8 + payload is the user IP packet that the UE carries. Assumption to verify with a capture on `ran`: the PDU ack is one id, sent right after the PDU is received.)

## Model and why HTB alone is not enough

HTB and TBF work by credit. An isolated packet that finds credit goes out immediately, so a 25 Hz probe sees **no** extra delay from them. `netem rate` instead computes a per-packet transmission time (`size / rate`) and holds the packet that long, so it models serialization of every packet. M3 therefore uses:

- HTB: capacity sharing between cells (one class per cell). In M3 the class ceiling is far above the trace, so it never limits.
- Leaf `netem rate R limit N packets`: serialization and queue. `R` follows the trace; `N` is fixed and recorded (an experimental factor from M4 on).

## Expected added delay

Per direction, one probe frame: `t = 196 B × 8 / R`. Both directions are shaped (downlink on the egress of the gNB `ran` interface, uplink on the IFB).

Round trip added by the shaping, `RTT_added = t_down(probe) + t_up(ack) + t_up(reply)`:

- `t_up(ack)`: the UE acks the received PDU (63 B frame) just before its reply leaves, so the reply waits behind the ack.
- the gNB's ack of the reply travels downlink after the reply and does not delay the probe.

| Trace step | R | t_down (196 B) | t_up(ack) (63 B) | t_up(reply) (196 B) | RTT_added **with ack** | RTT_added **without ack** |
|---|---|---|---|---|---|---|
| high | 1 Mb/s | 1.568 ms | 0.504 ms | 1.568 ms | **3.640 ms** | 3.136 ms |
| low | 100 kb/s | 15.680 ms | 5.040 ms | 15.680 ms | **36.400 ms** | 31.360 ms |

Expected measured RTT = baseline RTT (≈ 0.3 ms, run-to-run spread ≈ 0.1 ms) + `RTT_added`. Acceptance (from the M3 plan): within ±10% of `RTT_added` in each step, with the baseline subtracted. If the measured value falls between the "with ack" and "without ack" columns, the model for the ack is wrong, not the shaper: capture on `ran` and fix the model, then record that here.

## Rate floor and queue size

- Heartbeat plus ack cost about 126 B/s (≈ 1 kb/s). The risk is not bandwidth but queue drops or a backlog above the 2000 ms threshold.
- Queue limit `N = 50` packets of up to 196 B ≈ 9.8 kB. Worst backlog = 9.8 kB × 8 / R: **0.78 s at 100 kb/s**, below 2 s. Floor for M3: **R ≥ 100 kb/s**. Lower rates need a smaller `N`.
- `N = 50` is fixed for M3. From M4 it becomes an experimental factor.

## Revision 1 (2026-12-04, before the formal step test; the original prediction above is kept)

Development runs on the real stack changed three things in the model. The formal step test uses this revision.

1. **No PDU ack on the uplink.** A capture on `ran` (UE → gNB, 10 s, probe running) shows only RLS type 6 (250 data PDUs = the probe replies) and type 4 (13 heartbeats), and no ack frames. So the reply does not queue behind an ack, and the **"without ack" column is the model**: `RTT_added = 2 × 196 B × 8 / R`: **3.136 ms at 1 Mb/s, 31.36 ms at 100 kb/s**. The formal run captures `ran` in both directions and reports the RLS message types, so this assumption is checked again with the data.
2. **Only RLS is radio.** The first runs had a stall of about 100 ms once per second on the uplink. Cause: the filter matched every packet from the UE's IP, and the drone container shares the UE's network namespace. Gazebo's multicast discovery (`239.255.0.7`, about 67 packets/s) left through `eth0` and filled the 50-packet queue once per second. Fixes: the `tc` filters now match UDP port 4997 only (RLS), and the drone runs with `GZ_IP=127.0.0.1` so Gazebo stays local. `check.sh` verifies that `ran` carries nothing but RLS.
3. **PX4 telemetry is background load.** The MAVLink stream measured about 593 kb/s and 445 packets/s on the uplink (167 B average). It saturates a 1 Mb/s link (59% load) and a 100 kb/s link (6x over). The M3 step test is "no load" by definition, so the step test **stops the GCS MAVLink link** (`px4-mavlink stop -u 18570`). From M4 on, this stream is a real load that the experiments must account for.

Baseline subtracted from the measurement: the probe RTT with both directions shaped at **100 Mb/s** on the same boot (this includes the cost of the `tc` path itself, about 0.17 ms over the unshaped RTT).

## Result (2026-12-04, run `m3_step_2026-12-04`)

| Step | R | predicted `RTT_added` | measured (median − reference) | error |
|---|---|---|---|---|
| 0–30 s | 1 Mb/s | 3.136 ms | 3.098 ms | −1.2% |
| 30–60 s | 100 kb/s | 31.360 ms | 31.353 ms | −0.0% |
| 60–90 s | 1 Mb/s | 3.136 ms | 3.105 ms | −1.0% |

RLS message types on `ran` during the run confirm Revision 1: type 6 (`PDU_TRANSMISSION`, 154 B UDP payload = 26 RLS + 128 inner) 2450 per direction, type 4 (heartbeat, 25 B) from the UE and type 5 (heartbeat ack, 17 B) from the gNB about once per second, and **no PDU acks**. Secondary line at ≈ 37 ms in the 100 kb/s step, once per second: the probe waits behind a heartbeat frame (67 B → 5.36 ms at 100 kb/s; 31.8 + 5.4 ≈ 37.2 ms). Three isolated points near 47–49 ms: consistent with waiting behind one of the ten larger gNB→UE RLS frames (114 B payload) plus a heartbeat; not verified packet by packet.

## Revision 2 (2026-12-04): RLS control outside the data queue — written BEFORE the validation runs

**Why not strict priority.** The proposal was a strict-priority class for RLS control. The captures show it would not remove the tail. In every "behind the UE heartbeat" point (27 per run), the heartbeat reaches the gNB **0.11 to 0.31 ms before** the probe reply, into an empty queue, so it is already being transmitted. A non-preemptive priority scheduler cannot pull it back; the reply would still wait 5.36 ms. The same holds for MIB+SIB1: the MIB enters first. Strict priority only helps when control arrives while data is already queued, which is not the case observed. (Also, `netem rate` computes each packet's departure at enqueue time, so it cannot reorder by priority.)

**Model adopted ("bypass").** RLS control (heartbeat 4, heartbeat ack 5, PDU ack 7, PDU with `pduType` RRC = 1) goes to its own HTB class `root:20`, **outside** the data serializer, so it never queues with the C2. Its mean rate is **deducted** from the data capacity, so the cell still pays for it. Rates measured in the 5 captures `m3_rep_2026-12-04_{1..5}` (spread < 2%):

| Direction | Control frames | Mean rate | Constant in `cellctl.py` |
|---|---|---|---|
| UE → gNB | heartbeat 67 B, 1/s | 523–557 b/s | `CTRL_BPS_UP = 525` |
| gNB → UE | heartbeat ack 59 B, 1/s; MIB 71 B + SIB1 156 B every 10 s | 642–645 b/s | `CTRL_BPS_DOWN = 645` |

Classification is by u32 on the RLS header (type at byte 32 from the IP header, `pduType` at byte 41; IPv4 without options). Documented deviation for the thesis: *the emulator's RLS control traffic is kept out of the user-data queue, as signalling in a real cell is not queued behind user data; its average capacity is deducted from the cell.* The previous behaviour stays available as `--control shared`.

**Prediction for the step test** (`RTT_added = 196·8/(R − 645) + 196·8/(R − 525)`):

| Step | R | predicted `RTT_added` (shared) | predicted `RTT_added` (bypass) |
|---|---|---|---|
| 1 Mb/s | 1 000 000 b/s | 3.136 ms | **3.138 ms** |
| 100 kb/s | 100 000 b/s | 31.360 ms | **31.545 ms** (+0.59%) |

Expected changes with bypass: points "behind the UE heartbeat" ≈ 0 (were 27 per run); SI broadcast / RRC ≈ 0; p99 of the 100 kb/s step falls from ≈ 37.1 ms to within ~1 ms of the median. The +0.59% at 100 kb/s is above the spread of the shared runs (± 0.15%), so the deduction is testable. Validation plan, interleaved in the same boot: bypass, shared, bypass, shared, bypass.

### Revision 2 result (runs `m3_ctl_2026-12-04_{1..5}`, interleaved bypass/shared, same boot)

| | bypass (n = 3) | shared (n = 2) |
|---|---|---|
| 100 kb/s step: added RTT | 31.576 ± 0.021 ms (predicted 31.545; error +0.10%) | 31.449 ± 0.035 ms (predicted 31.360; error +0.28%) |
| 100 kb/s step: p99 | 32.24 / 32.43 / 32.76 ms | 37.14 / 37.17 ms |
| points behind the UE heartbeat | 0 | 27, 28 |

Deduction effect: +0.127 ms measured vs +0.185 ms predicted (same sign, 69% of the predicted size; the gap is below the session-to-session spread).

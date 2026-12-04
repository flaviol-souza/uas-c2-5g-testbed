#!/usr/bin/env python3
"""m3-outliers.py <run_dir> — explains each probe outlier in the step test.

Project rule: no outlier is left without an explanation or without the "not explained" mark.

Inputs in <run_dir>: probe.csv, analysis.json (m3-analyze.py), cell_updates.csv and
ran_frames.tsv (tshark of ran_rls.pcap: epoch, ip.src, frame.len, udp.payload).
Outputs: outliers.txt, outliers.json.

Outlier: RTT > step median + THRESH_MS (outside the step guard window).

pcap times (capture on the gNB eth0, ran network): the gNB->UE frame is recorded AFTER the qdisc
(time it leaves the queue); the UE->gNB frame, BEFORE the ingress/ifb (time it reaches the gNB).

Classes (the first that applies; several may be listed):
  SI broadcast (MIB+SIB1)  GCS->drone: the request left the queue right after 2 RRC frames from the gNB
                           (UERANSIM src/gnb/rrc/task.cpp:19, every 10 s; broadcast.cpp:115-116)
  RRC                      GCS->drone: other RRC frames ahead
  heartbeat ack            GCS->drone: gNB heartbeat ack ahead
  UE heartbeat             drone->GCS: UE heartbeat reached the gNB just before the reply (queue on the ifb)
  UE/drone side            drone->GCS: the reply reached the gNB late (processing in the UE/drone/host)
  tc update                the controller applied a change less than 100 ms away
  probable: host load      no queue on the ran, and the sample's second has host CPU >= p75 of the run
                           (procload.csv); correlation, not proof: the largest processes go in the detail
  not explained (...)      none of the above; candidate: host event
"""
import csv
import json
import re
import statistics as st
import struct
import sys
from pathlib import Path

THRESH_MS = 1.0
# Host-load criterion, FIXED BEFORE the next measurements (2026-12-04): a point with no queue on the ran
# is "probable: host load" only if some NON-testbed process used >= HOST_LOAD_PCT of one core in a 1 s
# procload sample overlapping [t - 1 s, t + 1 s]. Reported as its own class, never merged with "not explained".
HOST_LOAD_PCT = 50.0
HOST_LOAD_WINDOW_S = 1.0
# Fallback for runs whose procload.csv has no `container` column: testbed processes by name.
# (`ruby` is Gazebo's `gz sim` launcher.)
TESTBED_COMMS = {"px4", "ruby", "gz", "nr-gnb", "nr-ue", "upf", "amf", "smf", "nrf", "ausf", "udm", "udr",
                 "pcf", "nssf", "chf", "webui", "mongod", "mavsdk_server", "tcpdump", "tc"}
TESTBED_PREFIXES = ("python3", "gz-", "px4-")
EXCESS_MS = 0.5        # minimum excess in one direction to attribute the cause to it
TC_WINDOW_S = 0.100


def is_unexplained(label):
    """True for 'not explained (...)' and for the Portuguese label 'não explicado (...)' of old results."""
    return label.startswith(("not explained", "não explicado"))


def parse_frames(path):
    frames = []
    for line in open(path):
        p = line.rstrip("\n").split("\t")
        if len(p) < 4 or not p[3]:
            continue
        b = bytes.fromhex(p[3].replace(":", ""))
        f = {"t": float(p[0]), "src": p[1], "len": int(p[2]), "type": b[4], "seq": None, "kind": f"rls{b[4]}"}
        if b[4] == 4:
            f["kind"] = "heartbeat"
        elif b[4] == 5:
            f["kind"] = "heartbeat_ack"
        elif b[4] == 6:
            pdutype, inner = b[13], b[26:]
            if pdutype == 1:
                f["kind"] = "rrc"
            elif len(inner) >= 32 and inner[0] >> 4 == 4 and inner[9] == 17:
                sp, dp = struct.unpack("!HH", inner[20:24])
                if 14999 in (sp, dp):
                    f["kind"] = "probe"
                    f["seq"] = struct.unpack("!I", inner[28:32])[0]
                else:
                    f["kind"] = f"udp:{dp}"
            else:
                f["kind"] = "data"
        frames.append(f)
    return frames


def main(run):
    run = Path(run)
    an = json.loads((run / "analysis.json").read_text())
    t0 = an["t0_monotonic_ns"]
    steps = an["steps"]
    frames = parse_frames(run / "ran_frames.tsv")
    meta = (run / "meta.txt").read_text() if (run / "meta.txt").exists() else ""
    bypass = "rls_control=bypass" in meta   # RLS control outside the data queue: it must not delay the C2
    if bypass:
        # control frames stay in the capture (before the ifb) but do not compete for the data queue
        frames_q = [f for f in frames if f["kind"] not in ("heartbeat", "heartbeat_ack", "rrc")]
    else:
        frames_q = frames
    ue_ip = next(f["src"] for f in frames if f["kind"] == "heartbeat")
    dl = [f for f in frames_q if f["src"] != ue_ip]
    ul = [f for f in frames_q if f["src"] == ue_ip]
    dep = {f["seq"]: f["t"] for f in dl if f["kind"] == "probe"}
    arr = {f["seq"]: f["t"] for f in ul if f["kind"] == "probe"}

    probe = []
    for r in csv.DictReader(open(run / "probe.csv")):
        if r["t_recv_ns"]:
            ts, rx, rc, pr = (int(r[k]) for k in ("t_send_ns", "t_srv_rx_ns", "t_recv_ns", "proc_ns"))
            probe.append({"seq": int(r["seq"]), "ts": ts, "t": (ts - t0) / 1e9, "rtt": (rc - ts) / 1e6,
                          "up": (rx - ts) / 1e6, "down": (rc - rx - pr) / 1e6})
    # monotonic -> pcap epoch alignment (only for the ±100 ms tc window)
    offset = min(dep[p["seq"]] - p["ts"] / 1e9 for p in probe if p["seq"] in dep)
    applies = [(int(r["actual_ns"]) / 1e9 + offset, int(r["down_bps"]))
               for r in csv.DictReader(open(run / "cell_updates.csv")) if r["applied"] == "1"]

    # Per-process host load (tools/procload.py), if recorded in this run.
    # A process is "non-testbed" if it is not in a testbed container (procload `container` column vs
    # `testbed_container=` lines in meta.txt); runs recorded before that column existed fall back to
    # the process name (TESTBED_COMMS).
    testbed_ids = set(re.findall(r"^testbed_container=([0-9a-f]{64})", meta, re.M))
    load = {}
    if (run / "procload.csv").exists():
        for x in csv.DictReader(open(run / "procload.csv")):
            d = load.setdefault(int(x["t_mono_ns"]), {"procs": []})
            cid = x.get("container")
            if cid is not None and testbed_ids:
                testbed = cid in testbed_ids
            else:
                testbed = x["comm"].split("/")[0] in TESTBED_COMMS or x["comm"].startswith(TESTBED_PREFIXES)
            d["procs"].append((float(x["cpu_pct"]), x["comm"], testbed))
    load_ts = sorted(load)

    def host_load_near(t_ns):
        """Non-testbed processes at or above HOST_LOAD_PCT in any 1 s sample within ±HOST_LOAD_WINDOW_S."""
        lo, hi = t_ns - HOST_LOAD_WINDOW_S * 1e9, t_ns + (HOST_LOAD_WINDOW_S + 1.0) * 1e9
        hits = []
        for ts_ in load_ts:
            if lo <= ts_ <= hi:   # a sample at ts_ covers [ts_ - 1 s, ts_]
                hits += [(v, c) for v, c, tb in load[ts_]["procs"] if not tb and v >= HOST_LOAD_PCT]
        return sorted(hits, reverse=True)

    results = []
    for s in steps:
        win = [p for p in probe if s["start"] + an["guard_s"] <= p["t"] < s["end"]]
        gaps = [arr[p["seq"]] - dep[p["seq"]] for p in win if p["seq"] in dep and p["seq"] in arr]
        med_gap = st.median(gaps) if gaps else 0.0
        for p in win:
            if p["rtt"] <= s["median"] + THRESH_MS:
                continue
            ex_up, ex_dn = p["up"] - s["median_up"], p["down"] - s["median_down"]
            causes, detail = [], []
            td, ta = dep.get(p["seq"]), arr.get(p["seq"])
            if td is None or ta is None:
                causes.append("not explained (frame not captured)")
            if td is not None and ex_up > EXCESS_MS:
                own = 196 * 8 / s["rate"]
                ahead = [f for f in dl if td - (ex_up / 1e3 + own + 0.001) <= f["t"] < td and f["kind"] != "probe"]
                kinds = [f["kind"] for f in ahead]
                wait = sum(f["len"] * 8 / s["rate"] for f in ahead) * 1e3
                if kinds.count("rrc") >= 2:
                    causes.append("SI broadcast (MIB+SIB1)")
                elif "rrc" in kinds:
                    causes.append("RRC")
                elif "heartbeat_ack" in kinds:
                    causes.append("heartbeat ack")
                if ahead:
                    detail.append(f"GCS->drone: ahead {kinds} ({sum(f['len'] for f in ahead)} B = up to {wait:.2f} ms)")
            if td is not None and ta is not None and ex_dn > EXCESS_MS:
                ue_side = (ta - td - med_gap) * 1e3
                own = 196 * 8 / s["rate"]
                ahead = [f for f in ul if ta - (ex_dn / 1e3 + own + 0.001) <= f["t"] < ta and f["kind"] != "probe"]
                if ue_side > 0.5 * ex_dn:
                    causes.append("UE/drone side")
                    detail.append(f"drone->GCS: reply reached the gNB +{ue_side:.2f} ms late")
                elif any(f["kind"] == "heartbeat" for f in ahead):
                    causes.append("UE heartbeat")
                    detail.append(f"drone->GCS: ahead {[f['kind'] for f in ahead]}")
            if td is not None and any(abs(t - td) < TC_WINDOW_S for t, _ in applies):
                causes.append("tc update")
            if not causes and load:
                hits = host_load_near(p["ts"])
                if hits:
                    causes.append("probable: host load")
                    detail.append(f"non-testbed process >= {HOST_LOAD_PCT:.0f}% of a core within ±{HOST_LOAD_WINDOW_S:.0f} s: "
                                  + ", ".join(f"{c} {v:.0f}%" for v, c in hits[:3]))
            if not causes:
                side = "GCS->drone" if ex_up >= ex_dn else "drone->GCS"
                causes.append(f"not explained ({side}, no queue on ran; candidate: host event)")
            results.append({"seq": p["seq"], "t_s": round(p["t"], 3), "rate_bps": s["rate"],
                            "rtt_ms": round(p["rtt"], 3), "step_median_ms": round(s["median"], 3),
                            "excess_up_ms": round(ex_up, 3), "excess_down_ms": round(ex_dn, 3),
                            "causes": causes, "detail": detail})

    # Base rate of the host-load criterion over ALL probe samples of the trace: if it fires on most
    # samples, the "probable: host load" class does not discriminate and must not be read as a cause.
    base_rate = None
    if load:
        sample = [p for p in probe if p["t"] >= 0][::5]
        base_rate = sum(1 for p in sample if host_load_near(p["ts"])) / max(1, len(sample))

    counts = {}
    for r in results:
        counts[r["causes"][0]] = counts.get(r["causes"][0], 0) + 1
    unexplained = sum(1 for r in results if is_unexplained(r["causes"][0]))
    lines = [f"RLS control mode: {'bypass (control outside the data queue)' if bypass else 'shared'}",
             f"outliers (RTT > step median + {THRESH_MS} ms): {len(results)}; "
             f"not explained: {unexplained}"]
    for k, v in sorted(counts.items(), key=lambda x: -x[1]):
        lines.append(f"  {v:4d}  {k}")
    if base_rate is not None:
        lines.append(f"host-load criterion base rate (all samples): {100 * base_rate:.0f}%"
                     + ("  <- above 10%: the host-load class does not discriminate in this run" if base_rate > 0.10 else ""))
    lines.append("detail (all not explained and up to 3 of each other class):")
    shown = {}
    for r in results:
        c = r["causes"][0]
        if is_unexplained(c) or shown.get(c, 0) < 3:
            shown[c] = shown.get(c, 0) + 1
            lines.append(f"  seq={r['seq']:5d} t={r['t_s']:7.3f}s R={r['rate_bps'] / 1e3:.0f}k RTT={r['rtt_ms']:.2f} "
                         f"(median {r['step_median_ms']:.2f}) up+{r['excess_up_ms']:.2f} down+{r['excess_down_ms']:.2f} "
                         f"-> {' + '.join(r['causes'])}  {'; '.join(r['detail'])}")
    (run / "outliers.txt").write_text("\n".join(lines) + "\n")
    (run / "outliers.json").write_text(json.dumps({"threshold_ms": THRESH_MS, "counts": counts,
                                                   "host_load_criterion": {"pct_of_core": HOST_LOAD_PCT,
                                                                           "window_s": HOST_LOAD_WINDOW_S,
                                                                           "base_rate": base_rate},
                                                   "unexplained": unexplained, "points": results}, indent=1))
    print("\n".join(lines))


if __name__ == "__main__":
    main(sys.argv[1])

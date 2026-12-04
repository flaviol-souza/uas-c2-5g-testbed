# M3: repeated step test (2 runs, 1 distinct boot(s))

| Run | boot | ref. (ms) | step 1 error | step 2 error | step 3 error | losses | outliers | not explained | host load (base rate) |
|---|---|---|---|---|---|---|---|---|---|
| m3_ctl_2026-12-04_2 | bb321115 | 0.451 | +0.5% | +0.4% | +0.4% | 0 | 56 | 1 | 23 (77%) |
| m3_ctl_2026-12-04_4 | bb321115 | 0.462 | +0.3% | +0.2% | -0.0% | 0 | 44 | 0 | 9 (50%) |

| Step | R | predicted (ms) | added: mean ± sd (ms) | error: mean ± sd | error min / max | all within ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.136 | 3.149 ± 0.005 | +0.41% ± 0.16 | +0.3% / +0.5% | yes |
| 2 (30–60 s) | 100 kb/s | 31.360 | 31.449 ± 0.035 | +0.28% ± 0.11 | +0.2% / +0.4% | yes |
| 3 (60–90 s) | 1000 kb/s | 3.136 | 3.142 ± 0.009 | +0.20% ± 0.28 | -0.0% / +0.4% | yes |

| Transition | T90: mean ± sd (ms) | T90 min / max | tc apply: mean / max (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 12.9 ± 4.6 | 9.7 / 16.2 | 2.53 / 2.61 |
| 60 s: 100 → 1000 kb/s | 13.0 ± 4.7 | 9.7 / 16.3 | 3.35 / 3.95 |

T90 has a resolution of 40 ms (probe period); without load the queue does not fill and T90 only measures the sampling.

| Outlier class (all runs) | points |
|---|---|
| UE heartbeat | 55 |
| probable: host load | 32 |
| UE/drone side | 9 |
| SI broadcast (MIB+SIB1) | 3 |
| not explained (GCS->drone, no queue on ran; candidate: host event) | 1 |

# M3: repeated step test (5 runs, 1 distinct boot(s))

| Run | boot | ref. (ms) | step 1 error | step 2 error | step 3 error | losses | outliers | not explained | host load (base rate) |
|---|---|---|---|---|---|---|---|---|---|
| m3_rep_2026-12-04_1 | bb321115 | 0.436 | +0.1% | +0.3% | +0.3% | 0 | 31 | 3 | 0 (n/a) |
| m3_rep_2026-12-04_2 | bb321115 | 0.470 | -1.4% | +0.1% | -1.3% | 0 | 32 | 3 | 0 (n/a) |
| m3_rep_2026-12-04_3 | bb321115 | 0.447 | -0.2% | +0.2% | -0.3% | 0 | 33 | 5 | 0 (n/a) |
| m3_rep_2026-12-04_4 | bb321115 | 0.465 | -0.5% | +0.2% | -0.3% | 0 | 30 | 3 | 0 (n/a) |
| m3_rep_2026-12-04_5 | bb321115 | 0.480 | -0.1% | +0.5% | -0.4% | 0 | 31 | 1 | 0 (n/a) |

| Step | R | predicted (ms) | added: mean ± sd (ms) | error: mean ± sd | error min / max | all within ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.136 | 3.122 ± 0.019 | -0.43% ± 0.60 | -1.4% / +0.1% | yes |
| 2 (30–60 s) | 100 kb/s | 31.360 | 31.438 ± 0.048 | +0.25% ± 0.15 | +0.1% / +0.5% | yes |
| 3 (60–90 s) | 1000 kb/s | 3.136 | 3.124 ± 0.018 | -0.39% ± 0.58 | -1.3% / +0.3% | yes |

| Transition | T90: mean ± sd (ms) | T90 min / max | tc apply: mean / max (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 19.0 ± 5.1 | 14.2 / 27.7 | 2.67 / 2.79 |
| 60 s: 100 → 1000 kb/s | 19.0 ± 5.1 | 14.3 / 27.7 | 2.80 / 3.45 |

T90 has a resolution of 40 ms (probe period); without load the queue does not fill and T90 only measures the sampling.

| Outlier class (all runs) | points |
|---|---|
| UE heartbeat | 135 |
| not explained (GCS->drone, no queue on ran; candidate: host event) | 12 |
| not explained (drone->GCS, no queue on ran; candidate: host event) | 3 |
| UE/drone side | 3 |
| RRC | 3 |
| heartbeat ack | 1 |

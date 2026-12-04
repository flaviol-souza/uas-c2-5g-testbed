# M3: repeated step test (3 runs, 1 distinct boot(s))

| Run | boot | ref. (ms) | step 1 error | step 2 error | step 3 error | losses | outliers | not explained | host load (base rate) |
|---|---|---|---|---|---|---|---|---|---|
| m3_ctl_2026-12-04_1 | bb321115 | 0.445 | +1.2% | +0.1% | +0.6% | 0 | 21 | 1 | 17 (66%) |
| m3_ctl_2026-12-04_3 | bb321115 | 0.441 | +0.7% | +0.2% | +0.6% | 0 | 13 | 0 | 11 (57%) |
| m3_ctl_2026-12-04_5 | bb321115 | 0.457 | -0.6% | +0.0% | -0.4% | 0 | 9 | 2 | 6 (42%) |

| Step | R | predicted (ms) | added: mean ± sd (ms) | error: mean ± sd | error min / max | all within ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.138 | 3.152 ± 0.029 | +0.46% ± 0.94 | -0.6% / +1.2% | yes |
| 2 (30–60 s) | 100 kb/s | 31.545 | 31.576 ± 0.021 | +0.10% ± 0.07 | +0.0% / +0.2% | yes |
| 3 (60–90 s) | 1000 kb/s | 3.138 | 3.146 ± 0.018 | +0.25% ± 0.58 | -0.4% / +0.6% | yes |

| Transition | T90: mean ± sd (ms) | T90 min / max | tc apply: mean / max (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 17.3 ± 0.7 | 16.4 / 17.8 | 2.53 / 2.67 |
| 60 s: 100 → 1000 kb/s | 17.3 ± 0.7 | 16.4 / 17.8 | 2.63 / 3.09 |

T90 has a resolution of 40 ms (probe period); without load the queue does not fill and T90 only measures the sampling.

| Outlier class (all runs) | points |
|---|---|
| probable: host load | 34 |
| UE/drone side | 6 |
| not explained (GCS->drone, no queue on ran; candidate: host event) | 2 |
| not explained (drone->GCS, no queue on ran; candidate: host event) | 1 |

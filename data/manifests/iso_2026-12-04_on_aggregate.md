# M3: repeated step test (3 runs, 1 distinct boot(s))

| Run | boot | ref. (ms) | step 1 error | step 2 error | step 3 error | losses | outliers | not explained | host load (base rate) | result flags |
|---|---|---|---|---|---|---|---|---|---|---|
| iso_2026-12-04_on_1 | bb321115 | 0.530 | -0.3% | +0.9% | -0.0% | 0 | 1 | 1 | 0 (4%) | - |
| iso_2026-12-04_on_2 | bb321115 | 0.605 | -3.3% | -0.0% | -3.0% | 0 | 3 | 2 | 1 (14%) | - |
| iso_2026-12-04_on_3 | bb321115 | 0.537 | -3.0% | -0.0% | -3.6% | 0 | 34 | 2 | 25 (43%) | - |

| Step | R | predicted (ms) | added: mean ± sd (ms) | error: mean ± sd | error min / max | all within ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.138 | 3.068 ± 0.052 | -2.22% ± 1.66 | -3.3% / -0.3% | yes |
| 2 (30–60 s) | 100 kb/s | 31.545 | 31.636 ± 0.167 | +0.29% ± 0.53 | -0.0% / +0.9% | yes |
| 3 (60–90 s) | 1000 kb/s | 3.138 | 3.068 ± 0.060 | -2.22% ± 1.91 | -3.6% / -0.0% | yes |

| Transition | T90: mean ± sd (ms) | T90 min / max | tc apply: mean / max (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 16.5 ± 0.5 | 15.9 / 16.8 | 2.43 / 2.65 |
| 60 s: 100 → 1000 kb/s | 16.5 ± 0.5 | 15.9 / 16.9 | 2.51 / 2.66 |

T90 has a resolution of 40 ms (probe period); without load the queue does not fill and T90 only measures the sampling.

| Outlier class (all runs) | points |
|---|---|
| probable: host load | 26 |
| UE/drone side | 7 |
| not explained (GCS->drone, no queue on ran; candidate: host event) | 5 |

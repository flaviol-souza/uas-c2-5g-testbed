# M3: repeated step test (3 runs, 1 distinct boot(s))

| Run | boot | ref. (ms) | step 1 error | step 2 error | step 3 error | losses | outliers | not explained | host load (base rate) | result flags |
|---|---|---|---|---|---|---|---|---|---|---|
| iso_2026-12-04_off_1 | bb321115 | 0.366 | +0.6% | +0.2% | +0.9% | 0 | 1 | 0 | 1 (14%) | - |
| iso_2026-12-04_off_2 | bb321115 | 0.386 | -0.5% | -0.1% | -0.2% | 0 | 1 | 1 | 0 (16%) | - |
| iso_2026-12-04_off_3 | bb321115 | 0.460 | -2.7% | -0.1% | -2.6% | 0 | 2 | 0 | 2 (18%) | - |

| Step | R | predicted (ms) | added: mean ± sd (ms) | error: mean ± sd | error min / max | all within ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.138 | 3.111 ± 0.053 | -0.87% ± 1.68 | -2.7% / +0.6% | yes |
| 2 (30–60 s) | 100 kb/s | 31.545 | 31.542 ± 0.059 | -0.01% ± 0.19 | -0.1% / +0.2% | yes |
| 3 (60–90 s) | 1000 kb/s | 3.138 | 3.118 ± 0.057 | -0.62% ± 1.82 | -2.6% / +0.9% | yes |

| Transition | T90: mean ± sd (ms) | T90 min / max | tc apply: mean / max (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 17.1 ± 1.5 | 16.0 / 18.8 | 2.41 / 2.45 |
| 60 s: 100 → 1000 kb/s | 17.0 ± 1.5 | 16.0 / 18.8 | 2.42 / 2.45 |

T90 has a resolution of 40 ms (probe period); without load the queue does not fill and T90 only measures the sampling.

| Outlier class (all runs) | points |
|---|---|
| probable: host load | 3 |
| not explained (drone->GCS, no queue on ran; candidate: host event) | 1 |

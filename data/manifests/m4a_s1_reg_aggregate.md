# M3: repeated step test (5 runs, 1 distinct boot(s))

| Run | boot | ref. (ms) | step 1 error | step 2 error | step 3 error | losses | outliers | not explained | host load (base rate) | result flags |
|---|---|---|---|---|---|---|---|---|---|---|
| m4a_s1_reg_1 | bb321115 | 0.427 | +0.2% | +0.1% | +0.2% | 0 | 4 | 0 | 1 (32%) | - |
| m4a_s1_reg_2 | bb321115 | 0.429 | +0.2% | +0.1% | -0.2% | 0 | 6 | 0 | 3 (48%) | - |
| m4a_s1_reg_3 | bb321115 | 0.453 | -0.6% | +0.1% | -1.2% | 0 | 3 | 0 | 1 (33%) | - |
| m4a_s1_reg_4 | bb321115 | 0.437 | -0.1% | +0.0% | +0.1% | 0 | 3 | 1 | 2 (23%) | - |
| m4a_s1_reg_5 | bb321115 | 0.465 | -0.3% | +0.1% | -1.1% | 0 | 12 | 2 | 9 (53%) | - |

Excluded runs (instrument failure; not in any statistic below):

- m4a_s1_reg_2_down_before: no analysis.json
- m4a_s1_reg_3_down_before: no analysis.json
- m4a_s1_reg_4_down_before: no analysis.json
- m4a_s1_reg_5_down_before: no analysis.json

| Step | R | predicted (ms) | added: mean ± sd (ms) | error: mean ± sd | error min / max | all within ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.138 | 3.135 ± 0.011 | -0.11% ± 0.36 | -0.6% / +0.2% | yes |
| 2 (30–60 s) | 100 kb/s | 31.545 | 31.570 ± 0.014 | +0.08% ± 0.04 | +0.0% / +0.1% | yes |
| 3 (60–90 s) | 1000 kb/s | 3.138 | 3.124 ± 0.021 | -0.43% ± 0.66 | -1.2% / +0.2% | yes |

| Transition | T90: mean ± sd (ms) | T90 min / max | tc apply: mean / max (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 15.7 ± 0.6 | 14.8 / 16.2 | 2.51 / 2.93 |
| 60 s: 100 → 1000 kb/s | 15.8 ± 0.6 | 14.8 / 16.3 | 2.58 / 2.77 |

T90 has a resolution of 40 ms (probe period); without load the queue does not fill and T90 only measures the sampling.

| Outlier class (all runs) | points |
|---|---|
| probable: host load | 16 |
| UE/drone side | 9 |
| not explained (drone->GCS, no queue on ran; candidate: host event) | 2 |
| not explained (GCS->drone, no queue on ran; candidate: host event) | 1 |

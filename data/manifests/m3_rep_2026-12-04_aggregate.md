# M3: teste de degrau repetido (5 execuções, 1 boot(s) distinto(s))

| Execução | boot | ref. (ms) | erro degrau 1 | erro degrau 2 | erro degrau 3 | perdas | fora do padrão | não explicados | carga do host (base rate) |
|---|---|---|---|---|---|---|---|---|
| m3_rep_2026-12-04_1 | bb321115 | 0.436 | +0.1% | +0.3% | +0.3% | 0 | 31 | 3 | 0 (n/d) |
| m3_rep_2026-12-04_2 | bb321115 | 0.470 | -1.4% | +0.1% | -1.3% | 0 | 32 | 3 | 0 (n/d) |
| m3_rep_2026-12-04_3 | bb321115 | 0.447 | -0.2% | +0.2% | -0.3% | 0 | 33 | 5 | 0 (n/d) |
| m3_rep_2026-12-04_4 | bb321115 | 0.465 | -0.5% | +0.2% | -0.3% | 0 | 30 | 3 | 0 (n/d) |
| m3_rep_2026-12-04_5 | bb321115 | 0.480 | -0.1% | +0.5% | -0.4% | 0 | 31 | 1 | 0 (n/d) |

| Degrau | R | previsto (ms) | adicionado: média ± dp (ms) | erro: média ± dp | erro mín. / máx. | todas dentro de ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.136 | 3.122 ± 0.019 | -0.43% ± 0.60 | -1.4% / +0.1% | sim |
| 2 (30–60 s) | 100 kb/s | 31.360 | 31.438 ± 0.048 | +0.25% ± 0.15 | +0.1% / +0.5% | sim |
| 3 (60–90 s) | 1000 kb/s | 3.136 | 3.124 ± 0.018 | -0.39% ± 0.58 | -1.3% / +0.3% | sim |

| Transição | T90: média ± dp (ms) | T90 mín. / máx. | aplicação do tc: média / máx. (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 19.0 ± 5.1 | 14.2 / 27.7 | 2.67 / 2.79 |
| 60 s: 100 → 1000 kb/s | 19.0 ± 5.1 | 14.3 / 27.7 | 2.80 / 3.45 |

T90 tem resolução de 40 ms (período da sonda); sem carga, a fila não enche e T90 mede só a amostragem.

| Classe do ponto fora do padrão (todas as execuções) | pontos |
|---|---|
| heartbeat do UE | 135 |
| não explicado (ida, sem fila na ran; candidato: evento do host) | 12 |
| não explicado (volta, sem fila na ran; candidato: evento do host) | 3 |
| lado do UE/drone | 3 |
| RRC | 3 |
| heartbeat ack | 1 |

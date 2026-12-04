# M3: teste de degrau repetido (3 execuções, 1 boot(s) distinto(s))

| Execução | boot | ref. (ms) | erro degrau 1 | erro degrau 2 | erro degrau 3 | perdas | fora do padrão | não explicados | carga do host (base rate) |
|---|---|---|---|---|---|---|---|---|
| m3_ctl_2026-12-04_1 | bb321115 | 0.445 | +1.2% | +0.1% | +0.6% | 0 | 21 | 1 | 17 (66%) |
| m3_ctl_2026-12-04_3 | bb321115 | 0.441 | +0.7% | +0.2% | +0.6% | 0 | 13 | 0 | 11 (57%) |
| m3_ctl_2026-12-04_5 | bb321115 | 0.457 | -0.6% | +0.0% | -0.4% | 0 | 9 | 2 | 6 (42%) |

| Degrau | R | previsto (ms) | adicionado: média ± dp (ms) | erro: média ± dp | erro mín. / máx. | todas dentro de ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.138 | 3.152 ± 0.029 | +0.46% ± 0.94 | -0.6% / +1.2% | sim |
| 2 (30–60 s) | 100 kb/s | 31.545 | 31.576 ± 0.021 | +0.10% ± 0.07 | +0.0% / +0.2% | sim |
| 3 (60–90 s) | 1000 kb/s | 3.138 | 3.146 ± 0.018 | +0.25% ± 0.58 | -0.4% / +0.6% | sim |

| Transição | T90: média ± dp (ms) | T90 mín. / máx. | aplicação do tc: média / máx. (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 17.3 ± 0.7 | 16.4 / 17.8 | 2.53 / 2.67 |
| 60 s: 100 → 1000 kb/s | 17.3 ± 0.7 | 16.4 / 17.8 | 2.63 / 3.09 |

T90 tem resolução de 40 ms (período da sonda); sem carga, a fila não enche e T90 mede só a amostragem.

| Classe do ponto fora do padrão (todas as execuções) | pontos |
|---|---|
| provável: carga do host | 34 |
| lado do UE/drone | 6 |
| não explicado (ida, sem fila na ran; candidato: evento do host) | 2 |
| não explicado (volta, sem fila na ran; candidato: evento do host) | 1 |

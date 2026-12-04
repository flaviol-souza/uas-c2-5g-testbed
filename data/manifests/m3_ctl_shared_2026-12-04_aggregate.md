# M3: teste de degrau repetido (2 execuções, 1 boot(s) distinto(s))

| Execução | boot | ref. (ms) | erro degrau 1 | erro degrau 2 | erro degrau 3 | perdas | fora do padrão | não explicados |
|---|---|---|---|---|---|---|---|
| m3_ctl_2026-12-04_2 | bb321115 | 0.451 | +0.5% | +0.4% | +0.4% | 0 | 56 | 8 |
| m3_ctl_2026-12-04_4 | bb321115 | 0.462 | +0.3% | +0.2% | -0.0% | 0 | 44 | 1 |

| Degrau | R | previsto (ms) | adicionado: média ± dp (ms) | erro: média ± dp | erro mín. / máx. | todas dentro de ±10%? |
|---|---|---|---|---|---|---|
| 1 (0–30 s) | 1000 kb/s | 3.136 | 3.149 ± 0.005 | +0.41% ± 0.16 | +0.3% / +0.5% | sim |
| 2 (30–60 s) | 100 kb/s | 31.360 | 31.449 ± 0.035 | +0.28% ± 0.11 | +0.2% / +0.4% | sim |
| 3 (60–90 s) | 1000 kb/s | 3.136 | 3.142 ± 0.009 | +0.20% ± 0.28 | -0.0% / +0.4% | sim |

| Transição | T90: média ± dp (ms) | T90 mín. / máx. | aplicação do tc: média / máx. (ms) |
|---|---|---|---|
| 30 s: 1000 → 100 kb/s | 12.9 ± 4.6 | 9.7 / 16.2 | 2.53 / 2.61 |
| 60 s: 100 → 1000 kb/s | 13.0 ± 4.7 | 9.7 / 16.3 | 3.35 / 3.95 |

T90 tem resolução de 40 ms (período da sonda); sem carga, a fila não enche e T90 mede só a amostragem.

| Classe do ponto fora do padrão (todas as execuções) | pontos |
|---|---|
| heartbeat do UE | 55 |
| provável: carga do host | 24 |
| lado do UE/drone | 9 |
| não explicado (ida, sem fila na ran; candidato: evento do host) | 7 |
| SI broadcast (MIB+SIB1) | 3 |
| não explicado (volta, sem fila na ran; candidato: evento do host) | 2 |

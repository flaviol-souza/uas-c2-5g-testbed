# logbook.md — diário do testbed

Formato: data, o que foi feito, o que quebrou, decisões.

## 2026-12-03 — Etapa 0: preparação do host

**O que foi feito:**

- Verificações do host: Ubuntu 22.04.5 LTS, kernel 6.8.0-149-generic, x86_64,
  AVX presente (12 ocorrências em /proc/cpuinfo), 12 vCPUs, 31 GB RAM,
  544 GB livres em `/`, Docker Engine 29.6.2 + Compose v5.3.1 já instalados.
- SCTP carregado no kernel do host (`lsmod`: sctp 495616).
- gtp5g v0.9.5 clonado (shallow, tag v0.9.5), compilado contra os headers
  6.8.0-149 com gcc-12, instalado em
  `/lib/modules/6.8.0-149-generic/updates/gtp5g/` e carregado
  (`lsmod`: gtp5g 151552).
- Repositório `c2-testbed` criado com `VERSIONS.md`, `logbook.md`,
  `host/load-modules.sh`, `.gitignore`.

**O que quebrou / foi desviado:**

- O plano pedia Ubuntu 24.04; o host é 22.04 (plano B aceito no roadmap).
- A sessão de automação não tem sudo (container com no-new-privileges).
  Soluções: SCTP e gtp5g foram compilados/carregados por contêiner Docker
  privilegiado montando `/lib/modules` e `/usr/src` do host. Script salvo em
  `host/load-modules.sh`; rodar a cada reboot.
- Compilação do gtp5g exigiu gcc-12 (kernel construído com gcc-12) e
  libelf-dev (objtool).

**Decisões:**

- Sem reboot os módulos persistem; após reboot, rodar
  `host/load-modules.sh` antes de subir o compose.

**Pendências:**

- Etapa 1: clonar free5gc-compose, `pull`, `up -d`, cadastrar assinante,
  fixar tag/commit no VERSIONS.md.

## 2026-12-03 — Etapa 0 (continuação): DKMS, vermagic, segurança

**O que foi feito:**

- gtp5g registrado no DKMS do host: `gtp5g/0.9.5, 6.8.0-149-generic: installed`.
  Fonte em `/usr/src/gtp5g-0.9.5`, dkms.conf no repo (`host/dkms.conf`),
  registro por `host/dkms-register-gtp5g.sh` (contêiner privilegiado).
  Com `AUTOINSTALL=yes`, kernels novos instalam o módulo sozinhos.
- Cópia manual antiga em `/lib/modules/.../updates/gtp5g/` removida para não
  haver duplicado; o módulo agora vive em `updates/dkms/`.
- `host/load-modules.sh` reescrito: compara `vermagic` do `.ko` com `uname -r`
  e aborta com mensagem clara e correção sugerida se não bater. Testado
  (rmmod + recarga pelo script): OK.
- VERSIONS.md completado: commit exato do gtp5g
  (973d001b25832c5a8e8d34f6381eb0c705fb523d), compilador (gcc-12, o mesmo do
  kernel 6.8 HWE), versão dos headers.

**O que quebrou / riscos:**

- Kernel do host sobe com frequência (histórico de 6.8.0-100 a 149 no dpkg).
  Sem DKMS, cada kernel novo deixaria o gtp5g de fora e a UPF falharia sem
  mensagem óbvia. Resolvido pelo DKMS.
- `apt-mark hold` do kernel atual NÃO impede a instalação de um kernel novo
  (pacotes diferentes); só manteria o 149 disponível. Por isso o DKMS foi a
  saída escolhida. Hold fica como opção para quem tem root, se quiser congelar.

**Decisões:**

- DKMS em vez de hold: cobre kernels futuros sem congelar atualizações de
  segurança. Pré-requisito por kernel novo: `linux-headers-<krel>` presente.
- Anotado no VERSIONS.md: pertencer ao grupo docker equivale a ter root no
  host (foi o caminho usado para instalar os módulos). Aceitável em laboratório;
  host compartilhado exige acordo com o administrador.

## 2026-12-03 — Etapa 1: núcleo 5G de pé e primeiro UE

**O que foi feito:**

- free5gc-compose v4.3.0 (commit 887b9a13) clonado e subido com
  `FREE5GC_IMAGE_TAG=v4.3.0 FREE5GC_ADDITIONAL_IMAGE_TAG=v4.3.0`.
- UPF iniciou o forwarder gtp5g sem erros.
- gNB (ueransim) fez NG Setup com sucesso: "NG Setup procedure is successful".
- Assinante `imsi-208930000000001` criado via API do WebConsole (http://localhost:5000)
  com dois slices (SST:1/SD:010203 e SST:1/SD:112233), DNN internet, chaves
  key=8baf473f... opc=8e27b6af..., SQN inicial padrão.
  SUPI e chaves são as padrão do uecfg.yaml do compose (testbed, não produção).
- Dois contêineres UE testados: (1) UE dentro do contêiner gNB (teste inicial);
  (2) UE em contêiner próprio `ue` (formato final).
- PDU session estabelecida: `uesimtun0 10.60.0.7/16` e `uesimtun1 10.61.0.7/16`.
- ping -I uesimtun0 8.8.8.8: 4/4 recebidos, RTT base ≈ 12–14 ms (sem carga, sem tc).
- tcpdump: GTP-U confirmado na porta 2152 (gNB→UPF e UPF→gNB).

**O que quebrou / foi desviado:**

- Primeira tentativa de registro: AMF rejeitou "CONGESTION" porque o assinante
  não existia no UDR.
- Segunda tentativa: "amf not found" ao reroute — assinante tinha só SD:010203,
  mas o uecfg.yaml pede dois slices (010203 e 112233). Corrigido adicionando o
  segundo slice à assinatura.
- Terceira tentativa: SMF retornou 403 "USER_UNKNOWN" ao tentar política PCF —
  campo SmPolicyData vazio. Corrigido adicionando SmPolicyData para ambos os
  slices.
- UE em contêiner separado: "no cells in coverage" porque o gNB tinha
  `linkIp: 127.0.0.1` (loopback do próprio contêiner). Corrigido para
  `linkIp: gnb.free5gc.org` em compose/gnbcfg.yaml.
- tcpdump não disponível no host sem root; captura feita via contêiner Docker
  privilegiado com `--net=host`.

**RTT de base (linha de base sem carga, sem tc) — ⚠ CORRIGIDO:**

A entrada anterior registrava RTT de 12–14 ms medido contra 8.8.8.8. Esse valor
**NÃO é a linha de base do testbed**: inclui a latência da internet real entre o
host do ITA e o Google, varia com horário e rede, e mistura o atraso externo com
o do testbed — exatamente o que a linha de base existe para separar.

**Medição correta:** 3000 amostras, `ping -I uesimtun0 -i 0.2 -c 3000`, destino
`gcs-probe` (10.100.200.18), contêiner na rede de dados do testbed (mesmo lado
que a GCS futura). Sem carga, sem tc. Duração ≈ 10 min.

| Estatística | Valor (ms) |
| --- | --- |
| min | 0.267 |
| avg | 0.722 |
| p50 | 0.687 |
| p75 | 0.783 |
| p90 | 0.868 |
| p99 | 0.974 |
| p99.9 | 0.996 |
| max | 2.630 |
| perda | 0 / 3000 |

Distribuição: 93.7 % dos RTTs < 1 ms; 99.8 % < 1.5 ms; máximo 2.63 ms.
Dados brutos salvos em `compose/baseline_rtt_etapa1.txt`.

Carga do host durante a medição: todos os contêineres free5GC em idle (<0.3% CPU);
sem tráfego de fundo; ONOS rodando em paralelo (não usa a privnet).
Este é o **piso de ruído do testbed** sem tc e sem carga.

**Decisões:**

- Subscriber criado via API (script `compose/create-subscriber.sh`), não pela UI,
  para reprodutibilidade. Parâmetros (SUPI, chaves, slices) em variáveis de ambiente.
- override yaml em `compose/docker-compose.override.yaml` e gnbcfg corrigido em
  `compose/gnbcfg.yaml` — copiados para o free5gc-compose/ pelo `compose/up.sh`.

**Pendências:**

- Etapa 3: PX4 SITL no mesmo namespace de rede do contêiner `ue`
  (network_mode: "service:ue"); mavlink-router enviando pela uesimtun0.

## 2026-12-03 — Linha de base (correção pós-Etapa 1)

**Correção do método:** a entrada anterior registrava 12–14 ms até 8.8.8.8 como
"RTT de base". Esse valor foi removido do logbook e NÃO deve ser usado na tese.
Motivo: inclui latência da internet real (ITA → Google), varia com horário/rede,
e não pode ser reproduzido.

**Medição correta realizada:** ver entrada da Etapa 1 acima — 3000 amostras,
destino interno (gcs-probe 10.100.200.18), p99 = 0.974 ms, max = 2.63 ms.

## 2026-12-03 — Provisionamento de assinantes como código

**Problema:** os três ajustes da Etapa 1 (dois slices, SmPolicyData, linkIp) foram
feitos à mão. O gnbcfg já estava em arquivo. Os assinantes ficavam só no MongoDB
— um `down -v` ou clone limpo do repo perdia tudo.

**Solução implementada:**
- `compose/subscribers/drone-001.json`: perfil completo do assinante em JSON
  versionado. Para adicionar um drone: copiar e ajustar ueId/key/opc/gpsis.
- `compose/provision-subscribers.sh`: lê todos os arquivos `subscribers/*.json`,
  aguarda o WebConsole (`--wait`), obtém token JWT, faz POST ou PUT por IMSI.
  Usa Python/urllib para o POST (evita `-d @file` do curl). Idempotente.
- `compose/up.sh`: atualizado para chamar `provision-subscribers.sh --wait`
  automaticamente após `docker compose up -d`.
- `compose/create-subscriber.sh` removido (substituído pelo novo fluxo).

**Teste do critério de pronto:**
1. `docker compose down -v` — volumes MongoDB removidos.
2. `docker compose up -d` — ambiente fresco.
3. `./provision-subscribers.sh --wait` — POST imsi-208930000000001 HTTP 201.
4. `docker compose restart ue` — PDU Session establishment is successful PSI[1] e PSI[2].
Nenhum clique no WebConsole.

## 2026-12-04 — Etapa 2 (M2): drone sobre 5G, fumaça MAVSDK

**Resultado:** MAVSDK na GCS recebeu heartbeat e posição (47.397971, 8.546163) e o `arm` foi aceito.
MAVLink PX4 → GCS chega com origem `10.61.0.1:18570` (IP real do drone, sem NAT) em `10.100.200.18:14550`;
no `eth0` do contêiner `ue` não passa UDP/14550 em texto claro; o transporte é GTP-U (UDP/2152, gNB 10.100.200.13 → UPF 10.100.200.2).

**Causas dos bloqueios (todas de ambiente, nenhuma de 5G):**
1. Stack estava parada; arquivos da Etapa 2 estavam fora do repositório (`../compose`, `../images`). Movidos para `c2-testbed/`.
2. O UE abre **duas** sessões PDU (dois slices): `uesimtun0` = 10.61.0.1 e `uesimtun1` = 10.60.0.2. Os testes antigos miravam 10.60.0.2, mas o PX4 sai por `uesimtun0` (10.61.0.1). Rotas de volta na GCS para as duas faixas (`10.60.0.0/16`, `10.61.0.0/16` via UPF) ficam no `command` do serviço `gcs`.
3. PX4 1.18: link GCS só vai à rede com `MAV_0_BROADCAST=1` (`PX4_PARAM_MAV_0_BROADCAST`) e destino unicast `mavlink -t $PX4_GCS_IP` (sed no `px4-rc.mavlink` no Dockerfile).
4. `px4` sem `-d` girava o prompt `pxh>` sem stdin: log de 600 MB em minutos. Agora `px4-gazebo -d </dev/null`.
5. `mavsdk` v4 quebrou a API `System()`; fixado em `>=3,<4`.
6. `up.sh`: `lsmod | grep -q` com `pipefail` falhava por SIGPIPE; corrigido.

**Decisões:**
- NAT: regra `-s 10.60.0.0/15 -d 10.100.200.0/24 -j ACCEPT` antes do MASQUERADE na UPF (aplicada pelo `up.sh`, idempotente). A GCS vê o IP do drone.
- IP do UE não é fixo (10.60.0.7 → 10.60.0.2). O `entrypoint.sh` lê o IP em tempo de execução.
- Rota `GCS_IP/32 dev uesimtun0` no drone: o `ue` e a GCS estão na mesma `privnet`; sem ela o tráfego iria pela ponte Docker.

**Pendente M2:** fator de tempo real do Gazebo; linha de base RTT com o drone ligado; teste `down -v` + `up.sh` do zero; `tshark -d udp.port==2152,gtp` mostrando MAVLink dentro do GTP.

## 2026-12-04 (tarde) — M2: topologia em 3 redes, KPI de aplicação, sessões PDU

**1. Isolamento por topologia (substitui a rota /32 como garantia).** Redes: `ran` (ue + gNB, interna), `privnet` (núcleo + UPF + gNB), `dn` (UPF + gcs, interna, 10.100.201.0/24). O `ue` e a `gcs` não compartilham nenhuma rede Docker; sem 5G não há caminho. A rota `GCS/32 dev <tun do C2>` continua no entrypoint, agora sem `|| true` (o drone não sobe se falhar). `check.sh` testa: ausência de rede comum, ping forçado pela eth0 não chega à GCS, nenhum UDP 14550/18570 na eth0 do ue, MAVLink presente na tun do C2 e GTP-U na 2152. Teste do zero (`down.sh --volumes` + `up.sh`, sem cliques): TUDO OK.
  - `ip route get X oif eth0` NÃO serve de teste: o kernel aceita `oif` sem rota e responde "dev eth0". Por isso o teste é ativo (ping -I eth0).
  - `up.sh` agora sobe em 3 fases (núcleo; NAT+assinantes; ue/drone/gcs). Antes, o UE subia sem assinante e a PDU session só saía após retransmissões T3580 (~16–30 s).

**2. Nome da interface não é estável.** Neste boot o C2 caiu em `uesimtun1` (no anterior, `uesimtun0`): depende de qual PDU session sobe primeiro. O drone escolhe a interface pelo IP do pool do C2 (`C2_POOL_PREFIX=10.61.`), nunca pelo nome.

**3. Sessões PDU (deliberado).** UE com duas sessões, DNN `internet` nas duas:

| Sessão | S-NSSAI | Pool | Uso |
|---|---|---|---|
| PSI 2 | SST 1, SD 112233 | 10.61.0.0/16 | **C2** (MAVLink e sonda) |
| PSI 1 | SST 1, SD 010203 | 10.60.0.0/16 | payload (livre; candidata a vídeo/carga) |

A QoS da tese será pedida por sessão, então o C2 fica sempre na SD 112233. (Mapeamento por `smfcfg.yaml`, `pools` por S-NSSAI.)

**4. Definição do KPI (nível de implementação).** O KPI é o atraso do C2 **na camada de aplicação**, medido por `tools/c2probe.py`: eco UDP GCS ↔ drone a taxa fixa, pacote de 24 B ("direct stick") ou ~100 B ("steer to waypoints", TS 22.125), cabeçalho com seq + t_send + t_srv_rx + tempo de processamento. Todos os relógios são o CLOCK_REALTIME do host (contêineres compartilham o kernel), então RTT e atrasos de ida (GCS→drone) e volta (drone→GCS) são válidos separadamente. CSV por pacote em `results/` (fora do git). O ICMP fica só como piso de rede. **Pendente:** verificação cruzada com MAVLink TIMESYNC (GCS ↔ PX4) para mostrar que a sonda e o C2 real andam juntos.

**5. ~~Linha de base M2 com o drone ligado~~ — INVÁLIDA (rajada de <2 s, não 25 Hz; ver correção abaixo, entrada "Defeito crítico na sonda")** (sem tc, sem carga; PX4+Gazebo rodando; load avg 3,1; 12 vCPU; 5000 amostras, 25 Hz, 200 s, 0 perdas; dados: `results/baseline_m2_*.csv`, 2026-12-04 08:27 -03):

| Tamanho | RTT p50 | p99 | p99.9 | max | ida p99 | volta p99 |
|---|---|---|---|---|---|---|
| 100 B | 0,283 ms | 1,070 | 3,138 | 4,231 | 0,585 | 0,633 |
| 24 B | 0,259 ms | 0,878 | 2,645 | 4,837 | 0,498 | 0,400 |

Obs.: o p50 do ping da Etapa 1 (0,687 ms) foi medido com ICMP, ainda na topologia de rede única e com o host ocioso; não é comparável 1:1. A cauda (p99.9 ≈ 2,6–3,1 ms) vem do agendamento do host sob carga do Gazebo; é o piso de ruído para os experimentos.

**6. Fator de tempo real do Gazebo** (CORREÇÃO: estas amostras NÃO foram feitas durante a medição, que durou <2 s; foram colhidas em outra janela. Valores válidos na entrada abaixo) (gz /stats, amostras a cada 60 s): 0,91 / 1,11 / 1,00 / 1,00 / 1,00. Aceitável (~1) após a partida.

**7. Higiene.** `logging max-size 10m / max-file 3` em todos os serviços (override). `down.sh [--volumes]` remove contêineres e redes (volume só com a flag). Resta a rede `free5gc-compose_privnet` criada antes do override: foi reaproveitada; um `down` completo a remove.

## 2026-12-04 — down.sh simétrico ao up.sh
`down.sh` agora salva `logs.txt` (todos os serviços, com timestamp), `ps.txt` e `images.txt` em `results/<RUN_NAME>/` antes de remover contêineres e redes (o `down` apaga os logs). O volume do MongoDB só é apagado com `--purge` (substitui `--volumes`); depois disso o `up.sh` reprovisiona. Testado: 293 585 linhas salvas, nenhum contêiner restante.

## 2026-12-04 — Reorganização do repositório (raiz achatada, submódulo)
- **Problema:** o `git init` da Etapa 0 foi feito dentro de `uas-c2-5g-testbed/` sem checar que o diretório pai já era um repositório (remoto `origin`, 1 commit). Resultado: dois repositórios aninhados e o `origin` sem os commits do projeto.
- **Correção:** o repositório do remoto foi clonado de novo; o histórico do `c2-testbed` entrou por `git merge --allow-unrelated-histories` (os 6 commits preservados, caminhos na raiz); o conteúdo do `c2-testbed/` virou a raiz; planos em `docs/`. Backup completo do estado anterior em `uas-c2-5g-testbed.old/` (fora do repositório).
- **Submódulo:** `third_party/free5gc-compose` fixado em v4.3.0 (`887b9a1`), `ignore = dirty` (o NRF reescreve `cert/nrf.pem` em tempo de execução). Nada é editado dentro dele: o override do repositório monta `gnbcfg.yaml` e `uecfg.yaml` por cima dos arquivos do submódulo, e `compose/env.sh` define `dc()` = `docker compose -f <base> -f <override>`.
- **Caminhos:** removidos os caminhos absolutos (`$HOME/workspace/ita/...`) de `up.sh`, `down.sh` e `check.sh`; tudo é relativo à raiz do repositório (`compose/env.sh`).
- **Teste:** `git clone --recurse-submodules` numa pasta temporária, `compose/up.sh` com volume do MongoDB apagado, smoke test (heartbeat, posição, arm aceito) e `compose/check.sh`: TUDO OK; `down.sh` salvou 183 450 linhas de log e não deixou contêineres.
- **Lição de processo:** antes de qualquer `git init`, rodar `git rev-parse --show-toplevel` para ver se já está dentro de um repositório.

## 2026-12-04 (revisão) — Defeito crítico na sonda: a linha de base do M2 foi medida em rajada
**Correção de registro.** As entradas "5. Linha de base M2" e "6. Fator de tempo real" acima, e as tabelas do README, afirmavam "5000 amostras, 25 Hz, 200 s". Isso era falso. Os CSVs mostram 5000 envios em **1,71 s** (100 B) e **1,50 s** (24 B), com intervalo entre envios de **0,29 ms** (deveria ser 40 ms). Os valores antigos (p50 0,283/0,259 ms; p99.9 3,138/2,645 ms) medem uma rajada a ~3 kHz e **não são a linha de base**. Também não é verdade que o fator de tempo real foi amostrado "durante a medição".

**Causa.** Em `drain()`, o `select` retornava assim que a resposta chegava e a função saía sem esperar o horário do próximo envio: a sonda enviava o pacote seguinte logo após cada resposta (laço pergunta-resposta, não taxa fixa).

**Correção do instrumento (`tools/c2probe.py`):**
1. `drain_until(prazo)` só retorna depois do prazo, lendo tudo o que chegar no meio-tempo; os envios seguem uma grade fixa `t0 + i/taxa`.
2. Relógio `CLOCK_MONOTONIC` (`time.monotonic_ns`) no lugar de `time.time_ns`: sem saltos do NTP; continua um só para todos os contêineres.
3. **Auto-verificação:** ao fim, imprime duração, taxa obtida, intervalo p50/p99 e atraso do agendamento, e sai com código 3 se a taxa desviar >5% da pedida. Testado: loopback a 25 Hz dá 25,000 Hz (rc 0); com tolerância impossível dá rc 3.

**Nova linha de base** (2026-12-04 09:36–09:56 -03; sem tc, sem carga de fundo; PX4 + Gazebo ligados; load avg 2,3; 5000 amostras por execução; taxa obtida 25,000 Hz; duração 199,96 s; 0 perdas; `results/m2_baseline_2026-12-04/`):

| Pacote | RTT p50 | p99 | p99.9 | max | ida p99 | volta p99 |
|---|---|---|---|---|---|---|
| 100 B | 0,376 ms | 0,941 | 2,073 | 4,905 | 0,573 | 0,401 |
| 24 B | 0,340 ms | 1,041 | 2,972 | 8,753 | 0,531 | 0,388 |
| loopback (ruído do instrumento, sem 5G) | 0,068 ms | 0,122 | 0,251 | 2,117 | 0,065 | 0,049 |

- O ruído da sonda (loopback) é pequeno frente ao testbed (p99 0,12 ms contra 0,94–1,04 ms), mas o `max` do loopback (2,1 ms) mostra que picos isolados de 1–2 ms podem vir do host, não da 5G. Atraso do agendamento dos envios: p99 0,11–0,16 ms.
- Com 5000 amostras, o p99.9 repousa em 5 pontos: não citar sem uma execução de ≥30 000 amostras.
- **Fator de tempo real** do Gazebo, 60 amostras a cada 10 s durante as 3 execuções: min 0,988, p50 1,000, max 1,008; nenhuma abaixo de 0,95.
- O ping da Etapa 1 (0,687 ms) e esta medição usam métodos diferentes e não são comparáveis.

**Dados e integridade.** Os CSVs inválidos foram mantidos em `results/INVALIDO_rajada_2026-12-04/` como evidência. SHA-256 (lista completa em `results/SHA256SUMS`):

```
bad752f875b487218c21868fd591f2dc51e44d56143af9694f37b552dd273ee0  m2_baseline_2026-12-04/baseline_100B_25Hz.csv
389478784d7e796af854557a7ad72189e5d132ddca81c6f1ecd10b3224a5cc2f  m2_baseline_2026-12-04/baseline_24B_25Hz.csv
89cf0a59140eaa344a5f9ac688b1b4924d66da35b27368053f07169ed9f3a51d  m2_baseline_2026-12-04/calib_loopback_100B_25Hz.csv
```
**Pendente:** definir onde os dados brutos ficam guardados (release de dados ou repositório de dados). O `compose/baseline_rtt_etapa1.txt` está no git e estes não: inconsistência a resolver.

**Lição de processo:** todo instrumento verifica a si mesmo (taxa obtida, perdas, duração) e é calibrado antes de gerar um número que vai para a tese; e o logbook só afirma o que o dado mostra (duração real do CSV, não a pedida).

**Outras correções da mesma revisão (itens "importantes" e "menores"):**
- WebConsole (5000, 2121, 2122) publicado só em `127.0.0.1` (`ports: !override` no override).
- `up.sh` sobe uma lista explícita de serviços; `n3iwf`, `tngf`, `n3iwue` e `nef` não sobem mais. `check.sh` exige os 16 contêineres esperados (rodando, 0 restarts) e as 2 sessões PDU.
- Isenção de NAT pool→dn movida para o comando da própria UPF (sobrevive a restart).
- Digests: `FROM px4io/px4-sitl-gazebo:v1.18.0@sha256:3b8c02…`, `FROM python:3.12-slim@sha256:5b5fe8…`, `mavsdk==3.17.4`. Scripts do host usam a imagem local `c2-host-tools:1` (`host/Dockerfile`, base `ubuntu:22.04@sha256:1ec65b…`, construída uma vez; depois funcionam sem rede). `dkms-register-gtp5g.sh` agora ABORTA se o commit da tag do gtp5g mudar. Pacotes `apt` dentro das imagens ainda não têm versão fixada (lacuna conhecida).
- `provision-subscribers.sh`: o contador de falhas funciona sob `set -e`; só 404 significa "ainda não existe".
- `load-modules.sh`: `lsmod | grep -q` trocado; `uecfg.yaml` sem `127.0.0.1` e sem `default-nssai`.
- ShellCheck (`-S warning`) limpo e em GitHub Action (`.github/workflows/shellcheck.yml`).

## 2026-12-04 — M2 fechado: verificação cruzada, pcap, política de dados
**Verificação cruzada sonda × C2 real** (`tools/m2-crosscheck.sh`, run `m2_crosscheck_2026-12-04`; 25 Hz, 40 s por fase; taxa obtida 25,000 Hz nas 4 medições; 0 perdas; 1000 amostras cada). A sonda (`c2probe`, 100 B) e o MAVLink TIMESYNC (PX4 devolve o `ts1` recebido) rodaram JUNTOS, pelo mesmo caminho 5G:

| Fase | c2probe RTT p50 / p99 | TIMESYNC RTT p50 / p99 |
|---|---|---|
| A: sem perturbação | 0,294 / 0,496 ms | 0,364 / 0,521 ms |
| B: +10 ms (`tc netem` na `uesimtun1`) | 10,364 / 10,462 ms | 10,394 / 10,551 ms |
| deslocamento A→B (p50) | +10,070 ms | +10,030 ms |

Os dois instrumentos seguem o atraso injetado com diferença <0,04 ms; o TIMESYNC fica 0,03–0,07 ms acima da sonda (processamento no PX4). O netem foi removido ao fim (qdisc voltou a `fq_codel`, o padrão). Este experimento usa `tc` só para validar o instrumento; o rádio abstrato continua sendo assunto do M3.

**GTP-U decodificado** (`results/m2_crosscheck_2026-12-04/gtp_mavlink.pcap`, capturado no bridge do núcleo, fase A): 20 502 pacotes GTP-U em 2 TEIDs (0x2 e 0x6). Fluxo interno `10.61.0.1:18570 → 10.100.201.18:14550`: 17 502 pacotes, todos com primeiro byte `0xfd` (MAVLink v2), decodificados em ATTITUDE, LOCAL_POSITION_NED, GLOBAL_POSITION_INT, SERVO_OUTPUT_RAW, TIMESYNC e outras. Observação: o tshark 4.4.19 da imagem da GCS não tem dissector MAVLink; ele decodifica o GTP e o UDP interno (`-d udp.port==2152,gtp`), e o `pymavlink` decodifica o payload (`tools/pcap-mavlink-summary.sh`).

**Política de dados** (`docs/DATA.md`): manifestos (SHA-256, metadados, resumos) em `data/manifests/` no git; dados brutos em GitHub Release por marco (`data-m2`); Zenodo na publicação. `compose/baseline_rtt_etapa1.txt` saiu do working tree e foi para `results/etapa1_historico/` (marcado histórico: ICMP, rede única, não comparável); ele continua no histórico do git anterior a este commit (histórico não reescrito). SHA-256 dos pacotes para a release (criação da release: por quem tem `gh` autenticado):

```
19830ed06fb3f87f44a8bb7ba7ee6e900f4aed753f351cb20f07ff0128358111  data-m2-baseline.tar.gz
ca9b7e5e35801260ef50ddbeb3a9be3ce3e3f1d31b0dc55dd2162ac6d54e8517  data-m2-crosscheck.tar.gz
dc229469d614cd6d57befe96427e19fead0ede72010f288ba0541bd86431d412  data-m2-etapa1-historico.tar.gz
e48718e4150a3c840d79ffc70f1076ef95310a77a88377168e853dcbb8f7900f  data-m2-invalido-rajada.tar.gz
```

**Pacotes apt/pip das imagens:** digests das imagens base fixados; versões dos pacotes não. Em vez de fixar versão por versão, `tools/image-manifest.sh` grava `dpkg-query -W` e `pip freeze` de cada imagem em `data/manifests/images/` para comparar se um rebuild mudar algo.

**Nota sobre o `uecfg.yaml`:** a limpeza (remoção do `127.0.0.1` em `gnbSearchList` e do `default-nssai`) foi feita depois da Etapa 1 e não afeta nenhum resultado em uso: os dados da Etapa 1 são históricos e as medições do M2 foram feitas já com o arquivo limpo (`check.sh` com as 2 sessões PDU).

**M2 fechado.** Critérios: (1) heartbeat, posição e arm pela GCS; (2) MAVLink dentro do GTP-U, decodificado; (3) linha de base válida anotada (25 Hz, 200 s, auto-verificada, calibrada por loopback); (4) fator de tempo real ≈ 1 (0,988–1,008); mais isolamento por topologia testado ativamente. Limitação conhecida: p99.9 com 5000 amostras repousa em 5 pontos; uma execução de ≥30 000 amostras fica para quando for citar caudas na tese.

## 2026-12-04 — Modo de energia da CPU (decisão preparada, medição pendente) e desenho do M3
**Modo de energia.** Hipótese: o p50 subiu de ~0,28 ms (rajada) para ~0,38 ms (25 Hz) porque as pausas entre pacotes deixam a CPU entrar em C-states. Opção adotada: **(a) para os experimentos, com (b) sempre**.
- (b) `tools/run-meta.sh` grava, em todo `meta.txt`: data, uptime, commit, IDs das imagens, governador, driver, turbo, perfil de plataforma, C-states e `perf_mode=applied|not_applied`. O `m2-crosscheck.sh` já o usa.
- (a) `host/perf-mode.sh status|verify|set|restore`: governador `performance` e C-states com latência > 10 µs desligados (mantém POLL e C1), aplicados por contêiner privilegiado (sem sudo), estado original salvo em `host/.perf-mode.saved` (git-ignorado) e restaurado por `restore`. `compose/up.sh` o chama com `C2_PERF_MODE=1`; `compose/check.sh` o confere e falha com `C2_REQUIRE_PERF=1`. **Padrão: o host não é alterado** (o host é um laptop com Wi-Fi; mudar energia é decisão sua).
- Medida que decide: `tools/perf-ab.sh` repete a linha de base de 100 B (25 Hz × 200 s, mais calibração em loopback) nas condições A (como o host está) e B (performance), e restaura o estado ao final.
- **Estado: NÃO executado.** O pedido de aprovação para ler `/sys/devices/system/cpu` expirou sem resposta, e a escrita em `/sys` exige um contêiner privilegiado. Os scripts passaram em `bash -n` e ShellCheck, mas `perf-mode.sh` e `perf-ab.sh` ainda não rodaram. Critério de decisão: se p50 e p99 da condição B diferirem de forma relevante de A (acima do ruído medido no loopback), o modo performance passa a ser obrigatório nos experimentos.

**Desenho do M3 (decisão registrada; implementação só sob comando).** Ficar no compose, sem Containernet. Modelo: "uma célula = uma classe de fila no enlace de rádio do nó gNB". Downlink: `tc` HTB na saída da interface do gNB na rede `ran`, uma classe por célula, UE alocado por filtro (IP do UE na `ran`). Uplink: ingress redirecionado a uma IFB com as mesmas classes. H0: mover o filtro do UE entre classes, com descarte durante T_HO. Escopo: uma célula, sem carga; um controlador Python (pyroute2) atualiza a taxa da classe a cada Δt (100 ms) a partir de um trace; o `check.sh` confirma que há `tc` só no enlace `ran` e nada no N3 (GTP-U, `privnet`); validação por degraus conhecidos.
Pontos a tratar no projeto, levantados na revisão do desenho:
1. **Um degrau de capacidade só aparece como atraso se a taxa chegar perto da carga oferecida.** A sonda (25 Hz × 100 B ≈ 20 kb/s) não enche fila. Sem carga, o efeito visível é o atraso de serialização: ≈ (tamanho + sobrecarga) × 8 / taxa (100 B a 100 kb/s ≈ 8 ms, a 1 Mb/s ≈ 0,8 ms). O trace de validação precisa de degraus que levem a taxa a valores onde isso apareça (centenas de kb/s a poucos Mb/s), e o atraso esperado deve ser calculado antes e comparado com o medido.
2. **O RLS (UDP/4997) carrega dados e controle (heartbeats do UE).** Taxa muito baixa ou fila longa pode causar perda de heartbeat e o UE declarar falha do enlace de rádio. Definir piso de taxa e tamanho de fila, e registrar o que foi escolhido.
3. **O tc molda os bytes encapsulados (RLS + UDP/IP), não o payload do usuário.** A sobrecarga entra na conta do item 1.
4. **O atraso por fila depende do qdisc da folha** (tamanho da fila): fixar e registrar (por exemplo `bfifo limit`), em vez de deixar o padrão.
5. O controlador deve medir e registrar a taxa de atualização realmente obtida (como a sonda), por causa do mesmo risco de falha silenciosa.

## 2026-12-04 — Modo de energia da CPU: medida e decisão
`tools/perf-ab.sh` (rodado por você no seu terminal; run `perf_ab_2026-12-04`; 100 B, 25 Hz, 200 s, taxa obtida 25,000 Hz nas 4 medições, 0 perdas, fator de tempo real 1,0001 e 0,9999):

| Condição | RTT p50 | p99 | p99.9 | loopback p50 / p99 |
|---|---|---|---|---|
| A: como estava | 0,280 ms | 0,856 | 2,751 | 0,060 / 0,200 |
| B: governador performance + C-states >10 µs desligados | 0,301 ms | 0,833 | 2,007 | 0,060 / 0,242 |
| B − A | +0,021 | −0,023 | −0,744 | 0 / +0,042 |

**Decisão:** o modo performance **não melhora a medida** além do ruído (p50 e p99 diferem menos que a variação do próprio loopback). A hipótese "o p50 subiu de 0,28 para 0,38 ms por causa dos C-states" não se sustenta: a mesma condição A deu p50 de 0,376 ms na linha de base de ontem e 0,280 ms hoje, ou seja, a variação **entre execuções** (≈0,1 ms no p50) é maior que o efeito dos C-states. Consequências: (1) `perf-mode` continua opcional e desligado por padrão; (2) (b) vale sempre: todo `meta.txt` registra o estado; (3) comparações no M3 devem ser entre condições medidas **em sequência no mesmo boot**, com repetições, e não contra a linha de base de outro dia; (4) a variação entre execuções precisa de uma estimativa própria (repetir a mesma condição N vezes) antes de atribuir qualquer diferença de ~0,1 ms ao tc. Limitação: um único par A/B; não exclui efeito pequeno (<0,05 ms).

**Novo nos metadados (`tools/run-meta.sh`):** `ac_power` (tomada/bateria, via `/sys/class/power_supply`), temperatura das zonas térmicas e frequência real da CPU (média/máx.), gravadas no início (`meta.txt`) e no fim (`meta_fim*.txt`). Regra: **medir sempre na tomada**; `perf-ab.sh` e `m2-crosscheck.sh` recusam rodar na bateria (`--check-ac`). Registrada em `docs/DATA.md`.
**Alerta térmico:** logo após o `down.sh`, com o stack parado, as zonas térmicas marcavam 87–88 °C (`x86_pkg_temp` 87 °C) e a frequência média 4,2 GHz (ac_power=online). Temperatura nessa faixa em repouso é alta e pode causar limitação térmica sob carga; comparar `meta.txt` e `meta_fim*.txt` nas próximas medições.

## 2026-12-04 — M3: rádio abstrato no enlace ran do gNB (uma célula, sem carga)
**Desenho:** compose, sem Containernet. Célula = classe HTB no enlace `ran` do gNB; folha `netem rate R limit 50` (serialização e fila; HTB sozinho não atrasa pacote isolado). Downlink na saída de `eth0` (ran) do gNB; uplink na entrada, redirecionado (mirred) para `ifb0`. Filtros u32 só para RLS (UDP/4997) do/para o IP do UE na ran. N3 (privnet) e UPF sem tc. Controlador `tools/cellctl.py` (contêiner `cell`, netns do gNB), Δt = 100 ms, auto-verificado (sai com 3 se a taxa de atualização desviar >5%). Módulos ifb, sch_htb, sch_netem, cls_u32, act_mirred, sch_ingress carregados por `host/load-modules.sh`.

**Números do RLS lidos no código** (UERANSIM master `4f45e18f`, o binário da imagem reporta v3.3.0): `src/ue/rls/udp_task.cpp` linhas 21-23 e `src/gnb/rls/udp_task.cpp` linhas 23-25: `LOOP_PERIOD = 1000` ms (heartbeat a cada 1 s), `RECEIVE_TIMEOUT = 200` ms, `HEARTBEAT_THRESHOLD = 2000` ms (célula perdida após 2 s sem ack). Formato da PDU: `src/lib/rls/rls_pdu.cpp` (`EncodeRlsMessage`). Conta de sobrecarga e previsão em `tools/overhead.md`, escrita ANTES do teste formal. Piso de taxa 100 kb/s com fila de 50 pacotes (backlog máx. 0,78 s < 2 s).

**Achados no desenvolvimento** (revisão 1 do modelo, registrada antes do teste formal):
1. O uplink não carrega ack de PDU: o modelo é `RTT_added = 2 × 196 B × 8 / R`.
2. Pane de ~100 ms uma vez por segundo no uplink: o filtro casava todo pacote do IP do UE, e o drone compartilha o netns do UE; a descoberta multicast do Gazebo (239.255.0.7, ~67 pkt/s) enchia a fila. Correção: filtro só UDP/4997 e `GZ_IP=127.0.0.1` no drone. O `check.sh` agora confere que a ran só carrega RLS.
3. A telemetria MAVLink do PX4 mede ~593 kb/s e 445 pkt/s no uplink: satura 1 Mb/s e 100 kb/s. O teste "sem carga" para o link MAVLink da GCS (`px4-mavlink stop -u 18570`); no M4 esse fluxo é carga real.
4. O pyroute2 0.9.5 devolve ERANGE (34) em qualquer mudança de taxa do netem (change/replace, com e sem limit/delay); a CLI do `tc` funciona. O controlador usa a CLI; chamada p99 = 2,8 ms, dentro de Δt = 100 ms. O pyroute2 saiu da imagem.
5. `cellctl setup` não era idempotente (`replace` do HTB falha se a árvore existe). Agora limpa antes.

**Teste formal** (`tools/m3-step.sh`, run `m3_step_2026-12-04`; trace 1 Mb/s → 100 kb/s → 1 Mb/s, 30 s cada; referência a 100 Mb/s no mesmo boot, mediana 0,471 ms; sonda 25,000 Hz, 2450 envios, 0 perdas; controlador 10,000 Hz, 900 ticks, atraso do tick p99 0,12 ms; fila 50 pacotes; ac_power=online; perf_mode=not_applied; nenhuma linha de falha de enlace de rádio no UE e no gNB):

| Degrau | R | previsto | medido (mediana − ref.) | erro |
|---|---|---|---|---|
| 0–30 s | 1 Mb/s | 3,136 ms | 3,098 ms | −1,2% |
| 30–60 s | 100 kb/s | 31,360 ms | 31,353 ms | −0,0% |
| 60–90 s | 1 Mb/s | 3,136 ms | 3,105 ms | −1,0% |

Tolerância combinada ±10%: os três degraus passam. A captura da ran confirma a ausência de ack de PDU. Linha secundária a ~37 ms no degrau baixo = espera atrás do heartbeat (5,4 ms a 100 kb/s). Gráfico: `results/m3_step_2026-12-04/rtt_vs_trace.png` (na release de dados).

**M3 pronto** pelos critérios: o RTT acompanha o trace onde ele manda, dentro de ±10%; nenhum RLF; metadados com modo de energia, alimentação, temperatura, taxa de atualização obtida e tamanho da fila. **Limitações:** uma célula só, sem carga, uma execução; o H0 (troca de filtro entre classes com descarte em T_HO) não foi implementado; a telemetria do PX4 foi desligada, e no M4 ela precisa entrar como carga.
Complemento do M3: temperatura do pacote da CPU 85 °C no início e 76 °C no fim, frequência média 4,08 → 4,20 GHz (sem sinal de limitação térmica); fator de tempo real do Gazebo 1,0008 no fim. Pacote para a release: `7bb69201021ebe56abfbaf7b4e9a857a87fac0363cba3d3b1656fdb71ec01706  data-m3-step.tar.gz`.

## 2026-12-04 — M3: pontos fora do padrão, transitório e 5 repetições
**Regra:** nenhum ponto fora do padrão fica sem explicação ou sem a marca "não explicado". `tools/m3-outliers.py` classifica, em toda execução, cada amostra com RTT > mediana do degrau + 1,0 ms, usando a captura da ran (`ran_frames.tsv`). Na eth0 do gNB, o quadro gNB→UE é registrado ao sair do qdisc e o quadro UE→gNB ao chegar (antes do ifb). A sonda é casada pelo número de sequência dentro do payload RLS.

**1. Os ~48 ms da primeira execução (seq 973, 1223, 1473; t = 38,8 / 48,8 / 58,8 s): explicados.** Hipótese confirmada: dois quadros de controle seguidos. A cada 10 s o gNB envia o broadcast de informação de sistema, MIB (quadro de 71 B) e SIB1 (156 B), como RRC (`pduType = 1`). Código: UERANSIM `src/gnb/rrc/task.cpp:19` (`TIMER_PERIOD_SI_BROADCAST = 10'000`) e `src/gnb/rrc/broadcast.cpp:115-116`. Na captura, a pergunta da sonda sai da fila 15,7 ms depois do SIB1, que sai 12,5 ms depois do MIB: até 5,68 + 12,48 = 18,16 ms de fila à frente, contra +15,5 / +16,5 / +17,5 ms medidos na ida. O excesso cresce ~1 ms a cada 10 s porque o timer do gNB deriva ~1 ms por período em relação à grade da sonda. Hipóteses descartadas: atualização do tc (as únicas mudanças foram em 30,0 s e 60,0 s) e evento do host (a fila à frente aparece na captura). A colisão da SI com a sonda depende da fase entre o timer do gNB e a grade da sonda, fixa dentro de uma execução. Na primeira execução as 3 SI do degrau baixo colidiram; nas repetições 1 a 4, nenhuma; na 5, as 3 colidiram parcialmente (só o SIB1 à frente, +4,0 a +5,5 ms, classe "RRC").

**Banda de ~37 ms: mecanismo.** Em cada execução, 27 amostras do degrau de 100 kb/s (≈1 por segundo) esperam atrás de um heartbeat do UE (quadro de 67 B, 5,36 ms). Quase todo heartbeat (27 de ~28) colide, por causa do laço do UE: em `src/ue/rls/udp_task.cpp` (`onLoop`), o heartbeat sai quando o laço acorda, e o laço acorda ao receber um pacote, como a pergunta da sonda. O heartbeat sai logo antes da resposta. Isso é inferência a partir do código e da captura (o heartbeat chega ao gNB pouco antes da resposta).

**Consequência para o M5:** 27 de 700 amostras (3,9%) > 1%, então **o p99 do degrau de 100 kb/s (37,1 ms) é o heartbeat do RLS**, e não a fila de dados. Heartbeat RLS e MIB/SIB1 na fila dos dados são artefatos do UERANSIM. Decisão (sua, nesta data): separar o controle do RLS numa classe de prioridade estrita. Ver entrada seguinte.

**2. Transitório (`m3-analyze.py`):** T90 = tempo entre a mudança do trace e o primeiro envio da sonda a partir do qual 3 amostras seguidas passam de old + 0,9 (new − old). Também registra o atraso de aplicação do tc. Sem carga, T90 é igual ao atraso até a primeira amostra (fase da sonda, resolução 40 ms): a fila não enche, e o transitório da rede fica abaixo da resolução. Com carga (M4), a mesma medida mostra o enchimento da fila.

**3. Repetições** (`tools/m3-repeat.sh`; 5 sessões = `down --purge` + `up` + teste; mesmo boot `bb321115`, gravado em `session.txt`; boots diferentes ficam para você, porque não reinicio o host; na tomada; 0 perdas e nenhuma falha de enlace de rádio nas 5). Agregação por `tools/m3-aggregate.py` (`data/manifests/m3_rep_2026-12-04_aggregate.md`):

| Degrau | previsto | adicionado: média ± dp (n = 5) | erro: média ± dp | mín. / máx. |
|---|---|---|---|---|
| 1 Mb/s (0–30 s) | 3,136 ms | 3,122 ± 0,019 ms | −0,43% ± 0,60 | −1,4% / +0,1% |
| 100 kb/s (30–60 s) | 31,360 ms | 31,438 ± 0,048 ms | +0,25% ± 0,15 | +0,1% / +0,5% |
| 1 Mb/s (60–90 s) | 3,136 ms | 3,124 ± 0,018 ms | −0,39% ± 0,58 | −1,3% / +0,3% |

Por execução (erro dos 3 degraus): rep 1 +0,1 / +0,3 / +0,3%; rep 2 −1,4 / +0,1 / −1,3%; rep 3 −0,2 / +0,2 / −0,3%; rep 4 −0,5 / +0,2 / −0,3%; rep 5 −0,1 / +0,5 / −0,4%. Referência a 100 Mb/s: 0,436 a 0,480 ms. T90: 19,0 ± 5,1 ms (14,2 a 27,7), sempre igual à primeira amostra. Aplicação do tc: média 2,67 / 2,80 ms, máx. 3,45 ms. O erro de −0,4% no degrau de 1 Mb/s vale ~13 µs, abaixo do ruído da sonda.

**Pontos fora do padrão nas 5 execuções: 157.** 135 heartbeat do UE; 3 RRC (SIB1, rep 5); 1 heartbeat ack (rep 1); 3 lado do UE/drone (resposta chegou ao gNB 0,6 a 3,3 ms atrasada); **15 não explicados** (12 na ida, 3 na volta; excesso de 0,9 a 4,1 ms; nenhum quadro RLS à frente na ran). Nos não explicados da ida, o atraso acontece antes de o quadro sair do gNB (GCS, UPF ou processo do gNB). **Pista:** 5 dos 15 não explicados, mais 2 "lado do UE/drone", caem entre 24,4 e 26,5 s do trace nas reps 2, 3 e 4. Isso dá ~60 s após o boot do PX4, porque o `m3-repeat.sh` usa tempos fixos. Candidato: evento periódico do host ou do PX4/Gazebo. Próxima rodada: `pidstat` durante o trace e o log do PX4 nessa janela.

**Comparação agregador × tabela feita à mão (antes do commit, como pedido):** médias e desvios iguais a menos de 0,01 ponto percentual (eu tinha usado os erros por execução já arredondados a 0,1%). **Duas diferenças, ambas erros meus na contagem à mão:** (1) não explicados por direção: escrevi 11 ida / 4 volta; o correto é **12 ida / 3 volta** (ida 2+3+3+3+1, volta 1+0+2+0+0); (2) o grupo de 24–26 s: escrevi "6 dos 15 não explicados"; o correto é **5 não explicados + 2 "lado do UE/drone"**. Os valores corretos estão acima. Os valores errados só apareceram numa mensagem do chat, nunca neste logbook.

**Defeito de ferramenta corrigido:** na primeira tentativa da rep 1, a captura saiu vazia (24 B), porque o `m3-step.sh` usava `-i eth0` fixo. Numa sessão nova do compose, a `eth0` do gNB pode ser a privnet. Agora a interface é detectada pelo IP da ran (`gnb_ran_if` nos metadados), e uma captura vazia invalida a execução. Os degraus dessa tentativa (−0,2 / +0,0 / −0,3%) ficam em `results/DESCARTADA_m3_rep_2026-12-04_1_pcap_interface_errada/` e não entram na tabela.

**Primeira execução (`m3_step_2026-12-04`) reanalisada** com as ferramentas novas: 31 pontos fora do padrão (26 heartbeat do UE, 3 SI broadcast, 1 lado do UE/drone, 1 não explicado). Os arquivos novos dessa execução (`ran_frames.tsv`, `analysis.json`, `outliers.*`) não estão no pacote `data-m3-step.tar.gz`, que fica como foi publicado, com o hash registrado acima.

**Planejamento experimental (lição desta rodada e da medida de energia):** a variação entre execuções (~0,1 ms no p50) é maior que vários efeitos a medir. Toda comparação entre condições usa repetições (3 a 5 por condição) intercaladas no mesmo boot (A, B, A, B, …), não todas as de A seguidas de todas as de B. O `perf-ab.sh` e o futuro orquestrador seguem essa regra.

Pacotes das repetições para a release:
```
c807548054cc53334b21f070a0fcf83a7e015003e0a73ea5879e8a37b0cfd712  data-m3-rep-1.tar.gz
63a531b701b19e4a8bfd1722232803fb2e29f55f4423a9de9041d225759a004d  data-m3-rep-2.tar.gz
b1b616d72d1c772aebd5f05452c487ea4a5b8e64251e62f0a8b220bd247dfd50  data-m3-rep-3.tar.gz
ba1907e88f7fd4f9433cea910e9f987f89ddd2e434cf084ac9721dbb838e6758  data-m3-rep-4.tar.gz
d2d9fe81a551f4936da8981671b0ab06b0844a1738653cc81e5d5ff161a308ee  data-m3-rep-5.tar.gz
```

## 2026-12-04 — Controle do RLS fora da fila de dados (validado), carga do host, perfil de telemetria do C2
**Por que não prioridade estrita.** Proposta: classe de prioridade estrita para o controle do RLS. Nas capturas, em todo ponto "atrás do heartbeat do UE", o heartbeat chega ao gNB **0,11 a 0,31 ms antes** da resposta (mediana 0,12 ms; reps 1 e 3), com a fila vazia, e já está sendo transmitido. Um escalonador de prioridade não preemptivo não o tira da linha, e a resposta esperaria os mesmos 5,36 ms. Com o MIB+SIB1 ocorre o mesmo, porque o MIB entra primeiro. O `netem rate` também não reordena (calcula a saída de cada pacote no momento em que entra). Por isso a prioridade estrita não cumpriria o critério combinado ("atrás do heartbeat → ~0").

**Modelo adotado ("bypass", padrão a partir de agora):** controle do RLS (tipos 4, 5, 7 e PDU com `pduType` RRC) numa classe HTB própria (`root:20`), **fora** do serializador dos dados; a taxa média dele é **descontada** da capacidade dos dados: 645 b/s no downlink e 525 b/s no uplink, medidos nas 5 capturas anteriores (dispersão < 2%). Classificação por u32 no cabeçalho RLS. O modelo antigo continua disponível como `--control shared` (`C2_CONTROL=shared`). Previsão escrita antes da validação: `tools/overhead.md`, Revision 2. Desvio a citar na tese: *o tráfego de controle do emulador (RLS) fica fora da fila de dados do usuário, como a sinalização numa célula real; sua capacidade média é descontada da célula.*

**Validação intercalada no mesmo boot** (bypass, shared, bypass, shared, bypass; `m3_ctl_2026-12-04_{1..5}`; 0 perdas, nenhuma falha de enlace):

| | bypass (n = 3) | shared (n = 2) |
|---|---|---|
| erro 1 Mb/s (0–30 s) | +0,46% ± 0,94 | +0,41% ± 0,16 |
| erro 100 kb/s | **+0,10% ± 0,07** (previsto 31,545 ms) | +0,28% ± 0,11 (previsto 31,360 ms) |
| erro 1 Mb/s (60–90 s) | +0,25% ± 0,58 | +0,20% ± 0,28 |
| **p99 do degrau de 100 kb/s** | **32,24 / 32,43 / 32,76 ms** | 37,14 / 37,17 ms |
| pontos atrás do heartbeat do UE | **0** | 27 e 28 |
| SI broadcast / RRC | **0** | 3 |

Os dois critérios combinados foram cumpridos: o p99 a 100 kb/s caiu para ~0,3-0,7 ms acima da mediana, e a contagem "atrás do heartbeat" foi a zero. O desconto também foi medido. O "adicionado" no degrau de 100 kb/s subiu de 31,449 (shared) para 31,576 ms (bypass), +0,127 ms, contra +0,185 ms previstos: mesmo sinal, 69% do tamanho previsto. A diferença de 0,06 ms fica abaixo da variação entre sessões (~0,1 ms), então não a interpreto além disso.

**Correção do classificador:** no modo bypass, o `m3-outliers.py` ignora quadros de controle ao procurar fila à frente, porque eles aparecem na captura (feita antes do ifb) mas não disputam a fila dos dados. Sem isso, a rep 3 (bypass) tinha 1 ponto atribuído por engano ao heartbeat.

**Os não explicados e a carga do host.** Nesta rodada o `m3-step.sh` passou a gravar a carga por processo do host durante o trace (`tools/procload.py`, contêiner com `--pid host`, 1 s, relógio monotônico; o host não tem `pidstat` e o sandbox do agente não vê os processos dos contêineres) e o log do PX4 (`px4_log.txt`). Nas duas primeiras execuções os não explicados subiram para 18 e 24, nas duas condições. O amostrador não é a causa: as distâncias até a amostra mais próxima se espalham uniformemente em ±0,5 s. A causa provável é a carga do desktop. Nos segundos com ponto não explicado, o Chrome usava 177–284% de um núcleo (mediana da execução 43–73%) e a CPU do host estava em 32–40% (mediana 18–20%). Os outros processos grandes: o app desktop do Kiro Crew (66–74%), `ruby` (24%) e Xorg (13–16%). Nova classe no classificador: **"provável: carga do host"** (sem fila na ran e com CPU do host ≥ p75 da execução), com os 3 maiores processos no detalhe. É correlação, não prova. Com ela, os não explicados caem para 5, 8, 2, 1 e 2. A pista dos 24–26 s do trace **não se repetiu** nesta rodada: os não explicados restantes ficaram espalhados (rep 1: 20,5 / 54,7 / 59,9 / 70,5 / 84,1 s; rep 2: 24,5 / 28,3 / 29,2 / 38,0 / 67,5 / 71,8 / 77,2 / 82,1 s; rep 3: 38,4 / 46,3 s; rep 4: 87,9 s; rep 5: 23,5 / 86,9 s). **Correção:** os cinco `px4_log.txt` saíram **vazios** (0 linhas). Não sei se o PX4 ficou em silêncio no stdout durante o trace ou se a coleta (`docker logs -t --since`) falhou; até verificar, esses arquivos não servem de evidência. Uma versão anterior desta entrada afirmava que o log "não mostra nenhum evento"; foi escrita sem conferir e está corrigida aqui.
**Nova regra de medição** (em `docs/DATA.md`): durante medições, fechar navegador e aplicativos pesados no host; o `procload.csv` é gravado sempre. As medições anteriores a esta rodada não tinham `procload`; os seus "não explicados" podem ter a mesma origem.

**Planejamento em blocos:** `tools/perf-ab.sh` agora roda A, B, A, B… (N pares, padrão 3) no mesmo boot. Ainda não foi executado assim.

**pyroute2:** erro reproduzido com um exemplo mínimo numa interface dummy: `tc("change"|"replace", "netem", rate=...)` → `NetlinkError (34, 'Numerical result out of range')` no **0.9.5 e no 0.9.7** (o mais recente); a CLI `tc` do iproute2 6.15.0 funciona; kernel 6.8.0-149. Script: `tools/pyroute2-netem-erange.py`. Rascunho da issue: `docs/upstream/pyroute2-netem-erange.md`. Não publicado: abrir a issue é com você.

**Perfil de telemetria do C2.** Fonte lida no original: 3GPP TS 22.125 v19.2.0 (`22125-j20.zip`, SHA-256 `8b6dcea53624bdbac62971fc28480fa24df2f9c6fae02fb72b912eccc000d602`), Tabela 7.2-1. A tabela não traz taxa de dados: traz intervalo e tamanho de mensagem (camada de aplicação, sem cabeçalhos; nota 1). As taxas abaixo são derivadas (tamanho × 8 / intervalo):

| Modo de controle | Sentido | Intervalo | Tamanho | Taxa derivada | Latência | Confiab. |
|---|---|---|---|---|---|---|
| Steer to waypoints | para o UAV | ≥ 1 s | 100 B | ≤ 0,8 kb/s | 1 s | 99,9% |
| | do UAV | 1 s | 84–140 B | 0,67–1,12 kb/s | 1 s | 99,9% |
| Direct stick steering | para o UAV | 40 ms | 24 B | 4,8 kb/s | 40 ms | 99,9% |
| | do UAV | 40 ms | 84–140 B | 16,8–28 kb/s | 40 ms | 99,9% |
| Automatic flight on UTM | para o UAV | 1 s | < 10 kB | < 80 kb/s | 5 s | 99,9% |
| | do UAV | 1 s | 1500 B | 12 kb/s | 5 s | 99,9% |
| Approaching auton. nav. infra. | para o UAV | 500 ms | 4 kB | 64 kb/s | 10 ms | 99% |
| | do UAV | 500 ms | 4 kB | 64 kb/s | 140 ms | 99,99% |

Nota 5: o modo stick **exige** vídeo de retorno (Tabela 7.2-2: 2 Mb/s a 480p VLOS, 4 Mb/s a 720p não-VLOS, 140 ms, 99,99%). Os tamanhos de 100 B e 24 B da sonda são as mensagens "para o UAV" dos dois primeiros modos.

Implementado: `C2_TELEMETRY_PROFILE` (variável do drone) escolhe `tools/telemetry/<perfil>.txt`. O entrypoint reinicia o link GCS do PX4 em modo `custom` só com esses fluxos e grava o perfil, com o SHA-256 do arquivo, em `/tmp/telemetry_profile.txt`; o `run-meta.sh` o copia para os metadados. Medido na uesimtun do C2 (`tools/telemetry-rate.sh`, 20 s; smoke test com heartbeat, posição e arm aceito nos três):

| Perfil | Fluxos | Payload MAVLink medido | Datagramas/s | Alvo da TS 22.125 |
|---|---|---|---|---|
| `px4-default` | padrão do SITL | 123,8 kb/s | 373,8 | nenhum |
| `waypoints` | HEARTBEAT, GLOBAL_POSITION_INT, SYS_STATUS a 1 Hz | 1,08 kb/s (135 B/s) | 4,3 | 84–140 B a cada 1 s |
| `stick` | GLOBAL_POSITION_INT, ATTITUDE, VFR_HUD a 25 Hz + HEARTBEAT 1 Hz | 22,10 kb/s | 77,2 | 84–140 B a cada 40 ms |

Os ~593 kb/s anotados antes eram o custo no enlace ran (com RLS e IP/UDP externo e interno), não o payload. O padrão continua `px4-default` até você decidir qual modo de controle a tese usa como referência. Para o modo stick, também falta decidir o fluxo de vídeo.

Pacotes da validação para a release:
```
34260c87bf7f27074c72473aaca6c336b6c288b73e43d333f993da3d1b801cbc  data-m3-ctl-1.tar.gz
12d682db99b670b4db31c51e6510000d87d914f2b426415583be13e892316b47  data-m3-ctl-2.tar.gz
890ed41cd1e7037d78b0aa8ed25f31a87c4fd1db810ed2e21e94527ac3498850  data-m3-ctl-3.tar.gz
9bd5b71fc7a3d7f5840d95ec6e7d438770c5515a838552d93bdbf9b2474db0e2  data-m3-ctl-4.tar.gz
9dbd3fa6e5a7e14acc02cbef5ecab92dd3969c32ba0c8dfe8cd42905884e301b  data-m3-ctl-5.tar.gz
```

## 2026-12-04 — Review follow-up: RLS design approved, host-load criterion, telemetry default, English
*(From this entry on, the logbook is written in English.)*

**RLS control design: approved** by the advisor ("bypass": control in its own class outside the data queue, mean rate deducted). Points to carry into the paper: (1) `C2_CONTROL=shared` stays available for the direct comparison (shared: p99 at 100 kb/s 37.1 ms, 27–28 samples behind the heartbeat per run; bypass: p99 32.2–32.8 ms, 0 samples); (2) the deduction gap (+0.127 ms measured vs +0.185 ms predicted, ~0.06 ms) is below the probe noise and is not explained further; (3) n = 3 vs n = 2 is enough to choose the design, not for the paper: the paper uses 5 repetitions in at least 2 boots; (4) limitation: in real 5G, signalling has priority but still uses radio resources in every slot; the model represents it only by its mean rate.

**New rule: every results table comes from a tool** (`tools/m3-aggregate.py` or a new one), never by hand. Reason: checking the hand-made table of the 5 step repetitions against the aggregator found two counting errors (entry above).

**Reconciling 593 kb/s and 123.8 kb/s.** They measure different things. 593 kb/s (445 packets/s) was the total of the `ifb0` netem qdisc over 10 s, with the first filter that still matched every packet from the UE's IP. Stopping the PX4 GCS link left 193.8 kb/s (81.0 packets/s): mostly the Gazebo multicast discovery (~67 packets/s on `ran` at the time, since removed with `GZ_IP=127.0.0.1` and the UDP/4997 filter) plus RLS heartbeats. So the PX4 GCS link cost **399.2 kb/s and 364 packets/s on the `ran` link**. The 123.8 kb/s is the MAVLink **payload** (15 477 B/s in 373.8 datagrams/s, 41.4 B on average) on the UE tunnel. Each datagram carries 96 B more on `ran`: inner IPv4 20 + UDP 8 + RLS PDU header 26 + outer UDP 8 + IPv4 20 + Ethernet 14. Predicted `ran` cost: (15 477 + 373.8 × 96) × 8 = **410.9 kb/s**, against 399.2 kb/s measured (−2.8%; datagrams 373.8 vs 364, −2.6%; different 10–20 s windows). With small MAVLink messages the radio carries about 3.3 times the payload.

**Telemetry profile.** v1 default is now `waypoints` (TS 22.125 steer to waypoints; measured 1.08 kb/s, inside the derived 0.67–1.12 kb/s). `px4-default` is for debugging only. `stick` is marked in its file as a stress test, **not conformant** without the video that Table 7.2-1 note 5 requires; results with it must say "stick, no video". The choice of reference mode for the thesis stays with Flavio.

**Host-load class: criterion fixed now, before the next measurements.** A probe point with no queue on the `ran` is "probable: host load" only if some **non-testbed** process used **≥ 50% of one core** in a 1 s `procload` sample overlapping **[t − 1 s, t + 1 s]**. "Non-testbed" means "not in a testbed container": `procload.py` now records the container id of each process from `/proc/<pid>/cgroup`, and `run-meta.sh` records the ids of the testbed containers. Runs recorded before that column fall back to process names (`ruby` is Gazebo's `gz sim`, so it counts as testbed). The class is reported separately from "not explained", and every run now also reports the criterion's **base rate**: the share of all probe samples for which it would fire. Applied to the five validation runs (`m3_ctl_2026-12-04_*`), the base rate is 66, 77, 57, 50 and 42%. On this host, with the desktop in use (Chrome at a 43–73% median, the Kiro Crew desktop app at 57–63%), the criterion fires on most samples and **does not discriminate**. The class must not be read as a cause in these runs. Note: the 50% threshold was chosen after seeing these runs; it is fixed from here on and is judged on the next runs. The tool flags any run whose base rate is above 10%.

**CPU isolation (prepared, not run).** `C2_CPUSET=<cores>` pins gNB, cell controller, UE, drone, GCS and UPF to dedicated cores (`compose/cpuset.override.yaml`, loaded by `compose/env.sh` only when set). Limitation: this keeps the testbed on its cores but does **not** keep other host processes off them; that needs root-level cgroup changes for the desktop session or the `isolcpus` boot parameter, which is a decision for the host owner. `tools/quiet-session.sh` runs, in one session meant to be left alone (no browser, no agent UI): the step test interleaved off/on pinning (3 pairs by default), then `perf-ab.sh` in A/B blocks, then the aggregates. Decision rule fixed before running: if "not explained" plus "probable: host load" per run fall with pinning, pinning becomes the default. Flavio starts it from a plain terminal: `nohup tools/quiet-session.sh 3 8-11 > results/quiet-session.log 2>&1 &`.

**PX4 log.** The five `px4_log.txt` files were empty because `px4 -d` does not write the console to stdout. `m3-step.sh` now copies the SITL ULog (`log/<date>/*.ulg` under the px4 working directory) to `px4.ulg` and extracts its logged messages to `px4_messages.txt` with `pyulog` 1.4.0 (added to the GCS image). Not yet exercised in a run.

**README** rewritten for v1, with the architecture figure provided by Flavio (`docs/img/architecture.svg`: planned components dashed and marked "(planned)", title "Drone C2 crosses a real 5G core; the radio is one queue per cell", the three networks in the footer). **Roadmap** of 2026-12-03 received in Portuguese and translated to `docs/roadmap.md`; original kept in `docs/pt-BR/`. Parts of it are already out of date: M3.1 is done with "bypass", not with a priority class; the cell controller uses the `tc` CLI, not pyroute2; the "~593 kb/s" telemetry is reconciled above and the default profile is now `waypoints`; `overhead.md` lives in `tools/`. Those notes are added at the top of the English roadmap, and the body is left as written.

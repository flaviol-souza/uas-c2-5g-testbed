# Roadmap do testbed de emulação 5G para C2 de drones BVLOS

Dec 3, 2026 · @Flavio

## Objetivo e escopo

O testbed emula uma rede 5G com rádio abstrato, por onde drones simulados (PX4) trocam C2 e payload com uma estação de solo. Ele existe para medir se a rede, preparando pelo plano de voo e agindo pelo KPI, mantém o enlace de comando dentro do requisito R com probabilidade de violação ≤ ε, gastando menos recurso que a reserva permanente.

**O que o testbed precisa demonstrar** (uma contribuição da tese por linha):

| Contribuição | O que o testbed fornece |
| --- | --- |
| C2 — degradação | Distribuição da piora do KPI (M\_H) por classe de carga de fundo |
| C3 — limiares θ com garantia ε | Violação de R abaixo de ε com θ₁ (pedir QoS) e θ₂ (trocar de célula), contra as baselines |
| C4 — preparação pelo plano e escala | Custo de recurso e drones por célula contra reserva permanente e contra reagir só em R |

A C1 (tradução de SAIL e modo de controle para R e ε) é analítica e não depende do testbed; ela só fornece os valores de R e ε usados nos experimentos.

**Fora de escopo:**

- Camada física, MAC e escalonador de rádio reais (o rádio é abstrato, ver Arquitetura).
- O-RAN, RIC e xApps.
- USS e DSS reais: o USS é um script que envia a intenção operacional.
- Desvio de rota e ataques; o vento entra só como variação de tempo do voo.

**Princípio de engenharia:** cada peça existe porque alimenta uma medição. O que não alimenta uma contribuição não entra.

## Escopo da v1 e critérios de pronto

A v1 é a ferramenta que vai ao Salão de Ferramentas do SBRC 2027: C2 real de drone sobre um núcleo 5G real, rádio abstrato dirigido por trace, células com troca de célula e um KPI de C2 validado. A carga de fundo, os limiares θ e a USSF ficam fora: são da tese, não da ferramenta.

| Entra na v1 | Marco | Situação |
| --- | --- | --- |
| Host, núcleo 5G, drone sobre 5G, sonda validada, rádio dirigido por trace | M0–M3 | Concluído |
| Controle do RLS (heartbeats e SI) numa classe de prioridade | M3.1 | A fazer |
| K células e troca de célula (H0), sem carga | M4a | A fazer |
| Interface de carga plugável, validada só com UDP constante | M4c | Opcional: entra se couber no prazo |
| Modo de demonstração com QGroundControl | Demo | A fazer |
| Pacote do artefato: README de selos, VM de avaliação, teste mínimo | Artefato | A fazer |

**Fora da v1:** modelos de carga (multidão ou outro pedido pelo coorientador, M4d); perfis de aplicação a partir da TS 22.125 e do SAIL (C1, M4b); θ₁ (M5), θ₂ (M6) e USSF (M7); mais de um drone; vídeo do payload.

**Critérios de pronto da v1** (todos precisam passar; o que não passar sai do escopo, não atrasa a entrega):

*Funcionamento*

- [ ] Numa VM Ubuntu 22.04 limpa: `git clone --recurse-submodules`, preparação do host, `up.sh` e `check.sh` com TUDO OK, sem intervenção manual, em menos de 60 min incluindo downloads.
- [ ] O `check.sh` confere: C2 só pela 5G, rede `ran` só com RLS, `tc` só na `ran` e na `ifb0`, N3 e UPF sem moldagem, 2 sessões PDU, todos os contêineres sem reinício.
- [ ] Teste de fumaça: heartbeat, posição, armar e decolar.

*Validação (os resultados do artigo)*

- [ ] Sonda: ruído do instrumento por loopback e verificação cruzada com o TIMESYNC sob perturbação conhecida.
- [ ] Degrau de capacidade: 5 repetições em pelo menos 2 boots, erro médio dentro de ±2% em cada degrau.
- [ ] Controle do RLS separado: no degrau de 100 kb/s, os pontos atrás de heartbeat caem para perto de zero e o p99 fica perto do previsto.
- [ ] Isolamento entre células: um degrau na célula B não altera o RTT do drone na célula A além do ruído.
- [ ] Troca de célula: mesmo IP antes e depois; interrupção medida dentro de ±10% do T\_HO configurado (sonda a 200 Hz); o RTT passa a seguir a capacidade da nova célula; 5 repetições.
- [ ] Todo ponto fora do padrão classificado; os não explicados abaixo de 1% das amostras e listados.

*Reprodutibilidade e artefato (selos D, F, S e R)*

- [ ] Cada conjunto de dados do artigo numa release com tag, com SHA-256 conferido após o download.
- [ ] README no modelo da comissão de artefatos, com a seção de segurança (contêineres privilegiados, grupo docker).
- [ ] Um comando reproduz cada figura do artigo a partir dos dados brutos.
- [ ] Licenças de terceiros verificadas.

*Demonstração e artigo*

- [ ] Modo de demonstração com QGroundControl, num perfil separado; o `check.sh` normal continua passando.
- [ ] Vídeo de demonstração.
- [ ] Trabalhos relacionados levantados e a diferença da ferramenta escrita.
- [ ] Artigo revisado pelos orientadores.

**Prazo:** a chamada de 2027 ainda não foi publicada. A hipótese de trabalho é submissão entre fevereiro e março de 2027, com a v1 congelada (tag `v1.0`) duas semanas antes.

## Arquitetura

O núcleo 5G e o gNB são reais no protocolo; só o rádio é abstrato, como uma fila `tc` por célula dentro do nó gNB.

&#91;embedded content: arquitetura do testbed · 3 componentes próprios\]

A decisão fica com a rede, em três tempos: a USSF (no núcleo) prepara pelo plano, a borda age por θ₁ e o controlador de células age por θ₂. O USS só envia a intenção operacional. Para o núcleo, todas as células pertencem a um único gNB; por isso a troca de célula (H0) não aparece na sinalização.

## Pilha de software e versões

Tudo é software aberto; o Open5GCore ficou de fora por falta de licença. Fixe a versão de cada item no `VERSIONS.md` assim que ele funcionar (tag ou commit).

| Função | Software | Onde roda | Observação |
| --- | --- | --- | --- |
| Topologia | Docker Compose com 3 redes: `ran`, `privnet`, `dn` | Host | O Containernet foi descartado |
| Núcleo 5G | free5GC v4.3.0 (submódulo `third_party/free5gc-compose`) | Contêineres | A UPF depende do gtp5g 0.9.5 no kernel do host (DKMS) |
| gNB | UERANSIM `nr-gnb` (imagem v4.3.0) | Contêiner gNB | N2 e N3 reais; rádio simulado sobre UDP/4997 |
| UE do drone | UERANSIM `nr-ue` | Contêiner `ue` | 2 sessões PDU: C2 no pool 10.61, payload no 10.60 |
| Autopiloto e física | PX4 v1.18.0 SITL + Gazebo Harmonic, sem interface gráfica | Contêiner `drone`, na rede do `ue` | `GZ_IP=127.0.0.1` para o Gazebo não usar a `ran` |
| Rádio abstrato | `tc`: HTB divide as células, `netem rate` na folha (serialização e fila), IFB para o uplink | Contêiner gNB | Controlador por trace usa a CLI do `tc` (o pyroute2 0.9.5 falha ao mudar a taxa do netem) |
| GCS de medição | MAVSDK 3.17.4, `c2probe.py`, pymavlink (TIMESYNC) | Contêiner `gcs`, só na `dn` | Usada em todos os experimentos |
| GCS de demonstração | QGroundControl | Host, perfil `demo` | Nunca ligado durante medições: muda o tráfego do C2 |
| Traces de capacidade | Sintéticos na v1; gerador da Etapa A (TR 36.777) depois | Offline |  |
| Captura e diagnóstico | tcpdump/tshark, `m3-outliers.py` | Host e `gcs` | Todo ponto fora do padrão é classificado |
| Dados | Manifestos com SHA-256 no git; brutos em releases do GitHub; Zenodo na publicação | — | Ver `docs/DATA.md` |
| Carga de fundo | iperf3 ou D-ITG | Depois da v1 | Interface plugável no M4c |
| Validação do rádio | ns-3 + 5G-LENA | Depois da v1, opcional | Só para checar a abstração em poucos pontos |

O que é desenvolvido pela equipe está na seção Componentes a desenvolver.

## Requisitos do host

O ambiente precisa de um kernel Linux sob nosso controle: Linux nativo ou uma VM Linux completa. WSL2 e Docker Desktop não servem, porque o módulo gtp5g exige carregar um módulo no kernel do host.

| Item | Valor | Como verificar |
| --- | --- | --- |
| Sistema | Ubuntu 24.04 LTS, x86\_64 (plano B: 22.04) | `lsb_release -a`, `uname -m` |
| Kernel | 5.4 até 7.0.x (o 6.8 do 24.04 está coberto) | `uname -r` |
| Módulo gtp5g | v0.9.5, a versão pedida pelo free5gc-compose | `lsmod \| grep gtp5g` |
| SCTP (usado pelo N2) | Carregado | `sudo modprobe sctp && lsmod \| grep sctp` |
| CPU com AVX | Necessário para o MongoDB do free5GC | `grep -c avx /proc/cpuinfo` > 0 |
| Docker Engine + Compose v2 | Instalado pela documentação oficial | `docker compose version` |
| Recursos para 1 drone | 8 vCPUs, 16 GB de RAM, 80 GB de disco (estimativa) | `nproc`, `free -g` |

Cada drone extra (PX4 + Gazebo) pesa bastante; o cenário com 20 drones provavelmente pede um servidor. Em VM, reserve vCPUs dedicadas, porque o ruído de agendamento contamina as medidas de latência.

## Marcos

Os marcos M0 a M3 estão concluídos, com commits, releases de dados e registro no logbook. Tudo roda em `docker compose` com redes separadas (`ran`, `privnet`, `dn`). O Containernet foi descartado: as células são classes de fila no nó gNB, e não caminhos de rede diferentes.

1. **M0 — Host e repositório.** Concluído: gtp5g no DKMS, versões fixadas, submódulo do free5gc-compose.
2. **M1 — Núcleo e primeiro UE.** Concluído: sessões PDU, assinantes provisionados por código.
3. **M2 — Drone sobre 5G e sonda validada.** Concluído: MAVLink só dentro do GTP-U, isolamento por topologia, sonda com taxa verificada e cruzada com o TIMESYNC (release `data-m2`).
4. **M3 — Rádio abstrato dirigido por trace.** Concluído: degrau 1 Mb/s → 100 kb/s → 1 Mb/s, 5 repetições, erro médio de −0,4% a +0,3%.
5. **M3.1 — Controle do RLS em classe de prioridade** (v1).
   - Pronto quando: no degrau de 100 kb/s, os pontos atrás de heartbeat caem para perto de zero e o p99 fica perto do previsto.
6. **M4a — Células e troca de célula, sem carga** (v1).
   - Pronto quando: passam os critérios de isolamento entre células e de troca de célula da v1.
7. **Demo — QGroundControl** (v1).
   - Pronto quando: o QGC mostra o drone, arma e decola pelo modo de demonstração, e o `check.sh` normal continua passando.
8. **Artefato v1** (v1).
   - Pronto quando: passam os critérios de reprodutibilidade da v1 e a tag `v1.0` está criada.
9. **M4c — Interface de carga plugável** (opcional na v1).
   - Pronto quando: o atraso sobe na célula com UDP constante e não muda na outra.
10. **Depois da v1:** M4b perfis de aplicação (C1), M4d modelos de carga, M5 θ₁, M6 θ₂, M7 USSF e M8 automação de experimentos.

Ordem até a submissão: M3.1 → M4a → teste numa VM limpa (o maior risco do artefato, por isso cedo) → demo → artigo. O M4c só entra se sobrar prazo.

## Componentes a desenvolver

São cinco componentes próprios; o resto é configuração de software pronto. As interfaces abaixo são o contrato inicial e podem mudar até o M5.

| Componente | Linguagem | Recebe | Faz | Envia | Marco |
| --- | --- | --- | --- | --- | --- |
| **USSF** (função de rede nova) | Go, reaproveitando os modelos OpenAPI e o cliente de NRF do free5GC | Intenção operacional do USS (rota, horários, R, ε) por REST | Registra-se na NRF; calcula as janelas por célula (± δ); agenda preparação e liberação | Pedidos de sessão com QoS à PCF (Npcf\_PolicyAuthorization); agenda ao controlador de células | M5, M7 |
| **Agente de borda (θ₁)** | Python | KPI do C2 (atraso do MAVLink medido junto da UPF) | Compara o KPI com θ₁ da classe de carga vigente | Pedido de QoS à USSF/PCF; eventos para o log | M5 |
| **Controlador de células** | Python + pyroute2 | KPI da borda, capacidade e viabilidade de cada célula (trace), mensagens N2 de modificação de sessão | Mantém as filas por célula; aplica a QoS pedida; executa trocas por mobilidade e por θ₂ | Regras `tc`/nftables; eventos para o log | M4, M5, M6 |
| **Script do USS** | Python | Arquivo de cenário (rota, horários, aplicação) | Envia a intenção operacional | REST para a USSF | M7 |
| **Orquestrador de experimentos** | Python | Arquivo de configuração do experimento | Sobe a topologia, inicia o voo, a carga e as capturas; encerra e coleta | Pasta de resultados padronizada | M3 em diante, completo no M8 |

**Esquema comum de eventos** (todos os componentes gravam no mesmo formato, uma linha JSON por evento): `t` (relógio do host, em ns), `componente`, `drone_id`, `celula`, `evento` (por exemplo `kpi`, `theta1_cruzou`, `qos_pedido`, `qos_aplicado`, `troca_mobilidade`, `troca_theta2`, `janela_inicio`, `janela_fim`) e `valor`.

⚠ A NEF do free5GC lista apenas Traffic Influence; o serviço de sessão com QoS (AsSessionWithQoS) não está pronto. Por isso a USSF chama a PCF diretamente, como uma UAS NF especializada faria.

## Estrutura do repositório e convenções

O repositório é `uas-c2-5g-testbed` no GitHub, com a raiz achatada e o free5gc-compose como submódulo. Os dados brutos ficam fora do git; os manifestos com SHA-256 ficam dentro.

```
uas-c2-5g-testbed/
  README.md  VERSIONS.md  logbook.md  LICENSE
  host/              módulos do kernel (gtp5g no DKMS, sctp), modo de energia
  compose/           override do compose, configs do UE e do gNB, assinantes, up/down/check
  images/            Dockerfiles: drone (PX4 + Gazebo), gcs (MAVSDK, captura)
  tools/             c2probe, controlador do rádio, análise, outliers, hashes, pacotes de dados
  third_party/       free5gc-compose (submódulo, nunca editado)
  data/manifests/    SHA256SUMS, metadados e resumos de cada execução
  docs/              plano, DATA.md, overhead.md
  results/           saída bruta por execução (fora do git; publicada em releases)
```

**Convenções:**

- Cada execução grava a configuração usada, o commit do repositório e o `VERSIONS.md` junto dos resultados.
- Toda mudança de versão de um componente pronto entra no `VERSIONS.md` e no logbook.
- Código próprio tem testes mínimos para a lógica de decisão (θ₁, θ₂, janelas), separados da infraestrutura.
- Nomes de eventos e de colunas seguem o esquema comum de eventos.

## Medição, reprodutibilidade e qualidade

A tese mede caudas de latência, então o ruído do próprio ambiente precisa ser conhecido antes de qualquer conclusão sobre a rede.

- **Uma base de tempo:** todas as capturas e eventos usam o relógio do host em que tudo roda. Nada de comparar relógios de máquinas diferentes.
- **KPI do C2:** atraso de ida e volta do MAVLink, medido junto da UPF (lado da borda). O tcpdump no N3 confirma que o tráfego passou pelo GTP-U.
- **Linha de base sem carga:** em cada configuração do host, medir o RTT sem carga e sem `tc` antes dos experimentos. É o piso de ruído.
- **Saúde de cada execução:** registrar o fator de tempo real do Gazebo e o uso de CPU; uma execução abaixo do limite combinado é descartada e anotada.
- **Sementes e repetições:** cada configuração roda com sementes fixas; comparações entre estratégias usam as mesmas sementes (comparação pareada).
- **Calibração separada do teste:** os rastros usados para calibrar θ₁, θ₂ e δ nunca são os usados para medir a violação.
- **Artefato:** o repositório deve permitir que outra pessoa reproduza um gráfico a partir de um comando e de uma pasta de resultados.

## Riscos e verificações pendentes

Para a v1, o maior risco deixou de ser técnico: é a instalação numa máquina limpa pelo avaliador de artefatos, porque o gtp5g exige módulo de kernel e contêineres privilegiados.

| Risco | Impacto | Mitigação | Quando |
| --- | --- | --- | --- |
| Avaliador não consegue instalar (módulo de kernel, privilégios) | Perde os selos F e R | VM pronta ou instruções testadas numa VM limpa; teste mínimo de menos de 30 min | Logo após o M4a |
| Controle do RLS na fila de dados domina a cauda | Cauda reflete o emulador, não a rede | Classe de prioridade para o controle do RLS (M3.1) | Antes do M4a |
| Troca de célula com interrupção diferente da configurada | Validação do H0 falha | Medir com a sonda a 200 Hz; conferir na captura | M4a |
| Variação entre execuções maior que os efeitos medidos | Comparações sem significância | Execuções repetidas e intercaladas; pelo menos 2 boots | Sempre |
| Pontos não explicados na cauda | Revisor questiona o instrumento | `m3-outliers.py`; registrar carga por processo durante o trace | Sempre |
| Diferença da ferramenta pouco clara (free5GC + UERANSIM já é comum) | Rejeição no Salão de Ferramentas | Levantar trabalhos relacionados; destacar C2 real, rádio por trace e instrumento validado | Antes de escrever o artigo |
| Prazo da chamada de 2027 mais cedo que o previsto | Escopo não cabe | Cortar o M4c e a demo primeiro; nunca cortar validação nem artefato | Acompanhar o site do SBRC 2027 |
| Atualização de versão quebra o ambiente | Retrabalho | Digests e tags fixados; manifestos das imagens | Sempre |

## Decisões adiadas e glossário

Estas decisões não mudam a v1 e ficam para depois dela:

- [ ] Modelo de carga: multidão ou outro tipo pedido pelo coorientador (M4d).
- [ ] Perfis de aplicação: modo de controle da TS 22.125 e SAIL definindo o tráfego do C2 e o par (R, ε) (M4b, C1).
- [ ] Perfil de telemetria do PX4 para os experimentos com carga (hoje cerca de 593 kb/s no uplink).
- [ ] Granularidade da QoS: só o fluxo do C2 ou o drone inteiro.
- [ ] Método de calibração principal (conformal) e o papel da EVT como complemento.
- [ ] Escala máxima de drones no host atual.

**Glossário**

| Termo | Significado |
| --- | --- |
| C2 | Enlace de comando e controle entre a estação de solo e o drone |
| R | Requisito do KPI do C2 (por exemplo, latência máxima) |
| ε | Probabilidade tolerada de violar R |
| M\_H | Maior piora do KPI dentro do tempo H que uma ação leva para fazer efeito |
| θ₁ | Limiar do KPI que dispara o pedido de mais QoS (agente de borda) |
| θ₂ | Limiar do KPI que dispara a troca para uma célula preparada (controlador de células) |
| δ | Folga das janelas de preparação, para absorver variação de tempo do voo |
| T\_act | Tempo entre o pedido de QoS e o efeito na fila |
| T\_HO | Interrupção do tráfego durante a troca de célula |
| H0 | Troca de célula dentro do mesmo gNB emulado; o núcleo não a vê |
| USSF | Função de rede nova da tese, no estilo da UAS NF: recebe o plano e prepara a rede |
| UPF, PCF, SMF, NRF, NEF | Funções do núcleo 5G: plano de usuário, política, sessão, catálogo, exposição |
| N2, N3 | Interfaces gNB–núcleo: controle (NGAP sobre SCTP) e dados (GTP-U) |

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

## Arquitetura

O núcleo 5G e o gNB são reais no protocolo; só o rádio é abstrato, como uma fila `tc` por célula dentro do nó gNB.

&#91;embedded content: arquitetura do testbed · 3 componentes próprios\]

A decisão fica com a rede, em três tempos: a USSF (no núcleo) prepara pelo plano, a borda age por θ₁ e o controlador de células age por θ₂. O USS só envia a intenção operacional. Para o núcleo, todas as células pertencem a um único gNB; por isso a troca de célula (H0) não aparece na sinalização.

## Pilha de software e versões

Tudo é software aberto; o Open5GCore ficou de fora por falta de licença. Fixe a versão de cada item no `VERSIONS.md` assim que ele funcionar (tag ou commit).

| Função | Software | Onde roda | Observação |
| --- | --- | --- | --- |
| Topologia e enlaces | Containernet (Mininet + Docker) | Host | No Ubuntu 24.04 roda num venv; exige root |
| Núcleo 5G | free5GC (AMF, SMF, UPF, PCF, NRF, NEF, UDM, UDR, AUSF) | Contêineres | A UPF depende do módulo gtp5g no kernel do host |
| gNB | UERANSIM `nr-gnb` | Contêiner gNB | N2 e N3 reais; rádio simulado sobre UDP, porta 4997 |
| UE do drone | UERANSIM `nr-ue` | Contêiner do drone | Cria a interface `uesimtun0` |
| Autopiloto | PX4 SITL | Contêiner do drone (mesma rede do UE) | Uma instância por drone |
| Física do voo | Gazebo (versão suportada pelo PX4), sem interface gráfica | Junto do PX4 | Fica fora da rede emulada |
| Roteamento MAVLink | mavlink-router | Contêiner do drone | Envia a telemetria pela `uesimtun0` |
| Estação de solo | MAVSDK (automação) e QGroundControl (demonstração) | Lado da rede de dados |  |
| Payload | GStreamer (câmera do Gazebo) ou gerador sintético | Drone → borda | Atravessa o plano de usuário 5G |
| Carga de fundo | iperf3 ou D-ITG | Por célula, nos dois sentidos | Na mesma fila da célula |
| Rádio abstrato | Linux `tc` (HTB, fq\_codel, netem), nftables, `ip rule`, pyroute2 | Contêiner gNB | Uma fila por célula |
| Traces de capacidade | Gerador da Etapa A (modelos do TR 36.777) | Offline | Já existe |
| Medição | tcpdump/tshark, Prometheus, Grafana | Host | Uma base de tempo única |
| Análise | Python (pandas, SciPy) | Host |  |
| Validação (opcional) | ns-3 + 5G-LENA | Offline | Só para checar a abstração em poucos pontos |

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

São nove marcos em sequência; cada um só começa quando o anterior passa no seu critério de pronto. M0 a M2 rodam com `docker compose`, sem Containernet, para separar problemas de 5G de problemas de topologia.

1. **M0 — Host e repositório.** Preparar o host e criar o repositório `c2-testbed`.
   - Entregáveis: gtp5g e SCTP carregados; Docker instalado; repositório com `VERSIONS.md` e `logbook.md`.
   - Pronto quando: todas as verificações de Requisitos do host passam.
2. **M1 — Núcleo e primeiro UE.** free5GC com `free5gc-compose`, um assinante cadastrado, `nr-ue` num contêiner próprio.
   - Pronto quando: o UE estabelece a sessão PDU e um `ping -I uesimtun0` responde.
3. **M2 — Drone sobre 5G (teste de fumaça).** PX4 SITL na mesma rede do contêiner do UE; mavlink-router envia pela `uesimtun0`; MAVSDK na rede de dados.
   - Pronto quando: (a) o MAVSDK recebe heartbeat e posição; (b) um `tcpdump udp port 2152` mostra o MAVLink encapsulado em GTP-U; (c) o RTT de base está anotado no logbook.
4. **M3 — Migração para o Containernet e rádio abstrato.** Mesmos componentes em nós do Containernet; o tráfego UDP 4997 entre `nr-ue` e `nr-gnb` passa por um enlace moldado com `tc`.
   - Pronto quando: o atraso do MAVLink acompanha uma capacidade imposta por trace sintético.
5. **M4 — Células, carga e troca de célula.** K células como filas separadas dentro do nó gNB; multidão por célula nos dois sentidos; troca de célula forçada (handover H0) com interrupção T\_HO.
   - Pronto quando: o atraso do C2 sobe com a carga da célula; a captura mostra a interrupção da troca e o mesmo IP do UE antes e depois.
6. **M5 — θ₁ ponta a ponta.** A borda mede o KPI e, ao cruzar θ₁, pede QoS; o pedido percorre USSF/NEF → PCF → SMF → N2; o aplicador de QoS promove o fluxo na fila da célula.
   - Pronto quando: um gráfico KPI × tempo mostra a recuperação depois do pedido, com o T\_act medido de ponta a ponta.
7. **M6 — θ₂.** O controlador de células troca o drone para uma célula preparada e viável quando o KPI cruza θ₂.
   - Pronto quando: os registros separam trocas por mobilidade (trace) e trocas por θ₂, e um gráfico mostra o KPI parando antes de R.
8. **M7 — USSF e preparação pelo plano.** A USSF recebe a intenção operacional do USS, calcula as janelas por célula (± δ) e agenda a preparação e a liberação.
   - Pronto quando: um voo com vento mostra cada célula preparada só na sua janela e liberada depois.
9. **M8 — Automação de experimentos.** Um comando roda uma configuração (sementes, fatores, número de drones) e grava os resultados num formato fixo.
   - Pronto quando: uma varredura pequena (por exemplo, 3 sementes × 2 cargas) roda sem intervenção e gera os gráficos.

As estimativas de prazo ficam para depois do M2, quando o custo real de cada etapa estiver medido.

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

Um único repositório git, `c2-testbed`, guarda configuração, código próprio e resultados brutos (estes fora do git, com o caminho registrado).

```
c2-testbed/
  VERSIONS.md        versões fixadas: kernel, gtp5g, free5GC, UERANSIM, PX4, Gazebo
  logbook.md         diário datado: o que foi feito, o que quebrou, decisões
  host/              scripts de preparação do host (gtp5g, sctp, docker)
  compose/           M1–M2: override do free5gc-compose, configs do UE e do gNB
  topo/              M3+: topologia do Containernet
  images/            Dockerfiles: drone (nr-ue + PX4 + mavlink-router), gnb, gcs, edge
  ussf/              USSF (Go)
  edge/              agente de borda θ₁ (Python)
  cellctl/           controlador de células, θ₂ e aplicador de QoS (Python)
  uss/               script do USS e cenários de voo
  load/              geradores de carga de fundo
  traces/            traces de capacidade da Etapa A (ou o caminho até eles)
  experiments/       configurações de experimento (YAML)
  analysis/          notebooks e scripts de gráficos
  results/           saída por execução: <data>_<config>_<semente>/ (fora do git)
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

O maior risco é a QoS pedida pelo núcleo não ter efeito na fila da célula: o UERANSIM não tem escalonador, então o efeito precisa ser construído pelo controlador de células.

| Risco | Impacto | Verificação ou mitigação | Quando |
| --- | --- | --- | --- |
| A PCF do free5GC não atende o Npcf\_PolicyAuthorization | Bloqueia o M5 | Testar uma chamada direta à PCF; se faltar, implementar o mínimo na PCF ou um atalho documentado | Antes do M5 |
| A QoS instalada não chega à fila da célula | θ₁ dispara e o KPI não muda | Aplicador de QoS lê a mensagem N2 de modificação de sessão e promove o fluxo no `tc` | M5 |
| O tráfego UDP 4997 não pode ser roteado por caminhos diferentes até o mesmo gNB | Inviabiliza as células emuladas (M4) | Teste com duas rotas marcadas por nftables no M3 | M3 |
| O UERANSIM não faz handover | Troca entre gNBs fica irreal | Troca dentro do mesmo gNB (H0) como padrão; troca entre gNBs só como limite pessimista | Já decidido |
| Promover só o C2 dentro do túnel do UE é frágil | Prioridade vale para o drone inteiro | Marcar DSCP no drone e testar cedo; se falhar, promover o drone inteiro e declarar | M5 |
| Escala: vários PX4 + Gazebo derrubam o tempo real | N = 20 inviável no host | Medir o custo por drone no M4; usar servidor ou levar a escala para simulação | M4 |
| Ruído de agendamento em VM | Contamina a cauda de latência | Linha de base sem carga e vCPUs dedicadas | M2 em diante |
| Mudança de versão de componente pronto quebra o ambiente | Retrabalho | `VERSIONS.md` com tags fixas; atualizar só de propósito | Sempre |

## Decisões adiadas e glossário

Estas decisões não mudam a composição do ambiente e ficam para depois do M4:

- [ ] Valor ou distribuição de T\_HO (interrupção da troca de célula) e a fonte que o justifica.
- [ ] Granularidade da QoS: só o fluxo C2 ou o drone inteiro.
- [ ] Escala máxima de drones no host atual.
- [ ] Método de calibração principal (conformal) e o papel da EVT como complemento.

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

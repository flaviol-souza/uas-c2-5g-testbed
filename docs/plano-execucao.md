# Plano de execução — testbed C2/5G (etapas sob comando do usuário)

Registrado em 2026-12-03. Execução por etapas, cada uma só inicia sob comando explícito.
Projeto de doutorado: reprodutibilidade e documentação em primeiro lugar.

## Princípio

Menor caminho até o primeiro pacote MAVLink atravessar o plano de usuário 5G.
Sem Containernet no começo: free5GC em `docker compose` primeiro (já traz UERANSIM).
Problema de 5G não se mistura com problema de topologia.

## Etapa 0 — preparar o host (≈1 h)

- `uname -r` (anotar kernel), `grep -c avx /proc/cpuinfo` (>0, MongoDB)
- `sudo apt -y install git gcc g++ cmake autoconf libtool pkg-config libmnl-dev libyaml-dev`
- Docker Engine + Compose v2 pela doc oficial (não Docker Desktop)
- `sudo modprobe sctp && lsmod | grep sctp` (NGAP/N2 usa SCTP)
- gtp5g v0.9.5 (exigido pelo free5gc-compose; kernels 5.4–7.0.x, cobre o 6.8 do 24.04):
  `git clone --branch v0.9.5 --depth 1 https://github.com/free5gc/gtp5g.git`
  `make clean && make && sudo make install` → `lsmod | grep gtp5g`
- Criar repositório `c2-testbed/` sob git, com `VERSIONS.md` e `logbook.md`

Critério: todas as verificações passam; gtp5g aparece no lsmod.

## Etapa 1 — núcleo 5G de pé

- `git clone https://github.com/free5gc/free5gc-compose.git && cd free5gc-compose`
- `docker compose pull && docker compose up -d`
- `docker compose ps` → todos running; `docker logs amf|upf` sem erros PFCP/gtp5g
- Cadastrar assinante no WebConsole (normalmente http://localhost:5000; conferir porta/login)

Critério: contêineres rodando e AMF registra "NG Setup" com o gNB.

## Etapa 2 — primeiro UE com sessão PDU

- O serviço `ueransim` do compose funciona só como gNB; primeiro UE dentro dele:
  `docker exec -it ueransim bash`, `./nr-ue -c config/uecfg.yaml`
  → "PDU Session establishment is successful"
  `ip a show uesimtun0` (pool 10.60.x.x), `ping -I uesimtun0 -c 4 8.8.8.8`
- Depois mover o UE para contêiner próprio: assinante no WebUI, ID no campo
  `supi` do `config/uecfg.yaml`; `linkIp` do `config/gnbcfg.yaml` = `gnb.free5mc.org`
  (sic — conferir; deve ser `gnb.free5gc.org`); serviço `ue` com imagem
  `free5gc/ueransim:latest` e comando `./nr-ue -c ./config/uecfg.yaml`

Critério: ping sai pela `uesimtun0` de um contêiner `ue` separado.

## Etapa 3 — drone dentro do UE (mais iteração)

- PX4 SITL em contêiner com `network_mode: "service:ue"` → enxerga `uesimtun0`
- GCS em `privnet` (lado da rede de dados), `command: sleep infinity` + MAVSDK
- mavlink-router no namespace do drone: PX4 em `127.0.0.1:14550` → `IP_DA_GCS:14550`
- `ip route add IP_DA_GCS dev uesimtun0` (forçar caminho 5G)
- Downlink na GCS: `ip route add 10.60.0.0/16 via IP_DA_UPF`

Critério (teste de fumaça):
1. MAVSDK na GCS recebe heartbeat e posição
2. `tcpdump -i any udp port 2152` no host mostra MAVLink em GTP-U
3. RTT de base (sem carga, sem tc) anotado no logbook

## Etapa 4 — só depois, topologia de verdade (Containernet)

- gNB em nó próprio; rádio UDP/4997 ue↔gnb por enlace moldado com tc
- primeira "célula" emulada

## Observação desta sessão

O plano original diz "não tenho acesso à sua máquina" — nesta sessão do Kiro Crew
EU TENHO acesso ao host (Linux, /home/souza). Eu mesmo rodo as etapas e cole as
saídas aqui, sempre sob comando explícito do usuário por etapa.

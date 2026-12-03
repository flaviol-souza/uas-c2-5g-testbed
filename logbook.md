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

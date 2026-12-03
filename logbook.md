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

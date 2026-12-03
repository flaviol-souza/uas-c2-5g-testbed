# VERSIONS.md — versões fixadas do testbed

Toda mudança de versão entra aqui E no `logbook.md`. Atualizar só de propósito.

| Componente | Versão / tag | Commit | Observação |
| --- | --- | --- | --- |
| Host OS | Ubuntu 22.04.5 LTS (jammy) | — | plano B do roadmap (alvo era 24.04) |
| Kernel | 6.8.0-149-generic | — | x86_64, headers `linux-headers-6.8.0-149-generic` instalados no host |
| gtp5g | v0.9.5 | (tag v0.9.5, shallow clone) | compilado com gcc-12; instalado em `/lib/modules/6.8.0-149-generic/updates/gtp5g/gtp5g.ko` |
| SCTP | módulo in-tree do kernel | — | `/lib/modules/6.8.0-149-generic/kernel/net/sctp/sctp.ko` |
| Docker Engine | 29.6.2 | — | daemon no host, acesso pelo grupo docker |
| Docker Compose | v5.3.1 | — | plugin v2 |
| free5GC (free5gc-compose) | A FIXAR na Etapa 1 (tag + commit) | — | |
| UERANSIM (imagem do compose) | A FIXAR na Etapa 1 | — | |
| PX4 SITL | A FIXAR na Etapa 3 | — | |
| Gazebo | A FIXAR na Etapa 3 | — | |

## Nota de carregamento dos módulos (importante para reprodutibilidade)

A sessão de automação roda **sem sudo** (sandbox sem `no_new_privileges` desativado).
Módulos do kernel (SCTP, gtp5g) são carregados por um **contêiner Docker
privilegiado** — ver `host/load-modules.sh`. Os módulos NÃO sobrevivem a reboot:
executar o script de carga após cada reboot, antes de `docker compose up`.

Compilação do gtp5g: o kernel 6.8.0-149 foi construído com gcc-12
(x86_64-linux-gnu-gcc-12); usar gcc-12 e ter libelf-dev no ambiente de build.

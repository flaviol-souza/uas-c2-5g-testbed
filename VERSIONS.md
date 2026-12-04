# VERSIONS.md — versões fixadas do testbed

Toda mudança de versão entra aqui E no `logbook.md`. Atualizar só de propósito.

| Componente | Versão / tag | Commit | Observação |
| --- | --- | --- | --- |
| Host OS | Ubuntu 22.04.5 LTS (jammy) | — | plano B do roadmap (alvo era 24.04) |
| Kernel | 6.8.0-149-generic | — | x86_64; headers: `linux-headers-6.8.0-149-generic` 6.8.0-149.149~22.04.1 |
| Compilador do gtp5g | gcc-12 (Ubuntu 12.3.0-1ubuntu1~22.04.3) | — | o mesmo com que o kernel 6.8 HWE do 22.04 foi construído; outros gcc podem quebrar `modversions` |
| gtp5g | v0.9.5 | 973d001b25832c5a8e8d34f6381eb0c705fb523d | registrado no **DKMS** do host (`gtp5g/0.9.5`); instalado em `/lib/modules/<krel>/updates/dkms/gtp5g.ko` |
| SCTP | módulo in-tree do kernel | — | `/lib/modules/6.8.0-149-generic/kernel/net/sctp/sctp.ko` |
| Docker Engine | 29.6.2 | — | daemon no host, acesso pelo grupo docker |
| Docker Compose | v5.3.1 | — | plugin v2 |
| free5GC (free5gc-compose) | v4.3.0 | submódulo `third_party/free5gc-compose` (fonte da verdade: `git submodule status`) | imagens `free5gc/*:v4.3.0`; gtp5g 0.9.5 é a única versão suportada pela UPF |
| UERANSIM (imagem do compose) | v4.3.0 | — (imagem `free5gc/ueransim:v4.3.0`) | gNB e UE em contêineres separados |
| PX4 SITL | v1.18.0 | — | imagem `px4io/px4-sitl-gazebo:v1.18.0` (digest na seção Etapa 2 abaixo) |
| Gazebo | Harmonic (8.15.0) | — | incluído na imagem do PX4; mundo `default`, modelo `gz_x500` |

## Nota de carregamento dos módulos (importante para reprodutibilidade)

A sessão de automação roda **sem sudo** (sandbox com `no_new_privileges`).
Módulos do kernel (SCTP, gtp5g) são carregados por um **contêiner Docker
privilegiado** — ver `host/load-modules.sh`. O gtp5g é gerido pelo **DKMS**
(`host/dkms-register-gtp5g.sh`): kernels novos o instalam automaticamente
(`AUTOINSTALL=yes`), desde que os headers do kernel novo estejam presentes.
`host/load-modules.sh` compara o `vermagic` do `.ko` com `uname -r` e aborta
com mensagem clara se não bater, em vez de deixar a UPF falhar sem mensagem.

Compilação do gtp5g: kernel 6.8.0-149 construído com gcc-12
(x86_64-linux-gnu-gcc-12, Ubuntu 12.3.0); usar gcc-12 e ter libelf-dev no
ambiente de build.

## Nota de segurança

Pertencer ao grupo **docker** equivale, na prática, a ter root no host: qualquer
membro pode abrir um contêiner privilegiado e montar `/`, `/lib/modules`, etc.
Foi assim que os módulos de kernel foram instalados sem sudo. Para um testbed
de laboratório isso é aceitável. Se o host for compartilhado, combinar com quem
administra a máquina.

## Etapa 2 (M2)
| Item | Versão |
|---|---|
| PX4 SITL + Gazebo Harmonic | imagem `px4io/px4-sitl-gazebo:v1.18.0` (digest `sha256:3b8c020d54dc23f508e90ba39566611a2606138aface2a6404991648382e1a52`) |
| Mundo / modelo | `default` / `gz_x500` |
| MAVSDK-Python | `==3.17.4` (fixo; a v4 mudou a API) |

## Etapa 2 (M2) — ferramentas e imagens

| Componente | Versão | Observação |
| --- | --- | --- |
| pymavlink | 2.4.50 | imagem da GCS: verificação cruzada TIMESYNC e decodificação do pcap |
| tshark | 4.4.19 | pacote Debian na imagem da GCS; sem dissector MAVLink |
| Imagem base da GCS | `python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016` | |
| Imagem base dos scripts de host | `ubuntu:22.04@sha256:1ec65b2719518e27d4d25f104d93f9fac60dc437f81452302406825c46fcc9cb` | imagem local `c2-host-tools:1` |
| Pacotes apt/pip das imagens | não fixados por versão | listas gravadas em `data/manifests/images/` (`tools/image-manifest.sh`) |

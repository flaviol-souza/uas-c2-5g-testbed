# VERSIONS.md — pinned versions of the testbed

Every version change goes here AND in `logbook.md`. Update only on purpose.

| Component | Version / tag | Commit | Note |
| --- | --- | --- | --- |
| Host OS | Ubuntu 22.04.5 LTS (jammy) | — | roadmap plan B (target was 24.04) |
| Kernel | 6.8.0-149-generic | — | x86_64; headers: `linux-headers-6.8.0-149-generic` 6.8.0-149.149~22.04.1 |
| gtp5g compiler | gcc-12 (Ubuntu 12.3.0-1ubuntu1~22.04.3) | — | the same one the 22.04 HWE 6.8 kernel was built with; other gcc versions may break `modversions` |
| gtp5g | v0.9.5 | 973d001b25832c5a8e8d34f6381eb0c705fb523d | registered in the host's **DKMS** (`gtp5g/0.9.5`); installed at `/lib/modules/<krel>/updates/dkms/gtp5g.ko` |
| SCTP | in-tree kernel module | — | `/lib/modules/6.8.0-149-generic/kernel/net/sctp/sctp.ko` |
| Docker Engine | 29.6.2 | — | daemon on the host, access through the docker group |
| Docker Compose | v5.3.1 | — | plugin v2 |
| free5GC (free5gc-compose) | v4.3.0 | submodule `third_party/free5gc-compose` (source of truth: `git submodule status`) | images `free5gc/*:v4.3.0`; gtp5g 0.9.5 is the only version supported by the UPF |
| UERANSIM (compose image) | v4.3.0 | — (image `free5gc/ueransim:v4.3.0`) | gNB and UE in separate containers |
| PX4 SITL | v1.18.0 | — | image `px4io/px4-sitl-gazebo:v1.18.0` (digest in the Stage 2 section below) |
| Gazebo | Harmonic (8.15.0) | — | included in the PX4 image; world `default`, model `gz_x500` |

## Module loading note (important for reproducibility)

The automation session runs **without sudo** (sandbox with `no_new_privileges`).
Kernel modules (SCTP, gtp5g) are loaded by a **privileged Docker
container** — see `host/load-modules.sh`. gtp5g is managed by **DKMS**
(`host/dkms-register-gtp5g.sh`): new kernels install it automatically
(`AUTOINSTALL=yes`), as long as the new kernel's headers are present.
`host/load-modules.sh` compares the `.ko`'s `vermagic` with `uname -r` and aborts
with a clear message if they differ, instead of letting the UPF fail silently.

Building gtp5g: kernel 6.8.0-149 was built with gcc-12
(x86_64-linux-gnu-gcc-12, Ubuntu 12.3.0); use gcc-12 and have libelf-dev in the
build environment.

## Security note

Belonging to the **docker** group is, in practice, equivalent to having root on the host: any
member can open a privileged container and mount `/`, `/lib/modules`, etc.
That is how the kernel modules were installed without sudo. For a laboratory
testbed this is acceptable. If the host is shared, agree on it with whoever
administers the machine.

## Stage 2 (M2)
| Item | Version |
|---|---|
| PX4 SITL + Gazebo Harmonic | image `px4io/px4-sitl-gazebo:v1.18.0` (digest `sha256:3b8c020d54dc23f508e90ba39566611a2606138aface2a6404991648382e1a52`) |
| World / model | `default` / `gz_x500` |
| MAVSDK-Python | `==3.17.4` (pinned; v4 changed the API) |

## Stage 2 (M2) — tools and images

| Component | Version | Note |
| --- | --- | --- |
| pymavlink | 2.4.50 | GCS image: TIMESYNC cross-check and pcap decoding |
| tshark | 4.4.19 | Debian package in the GCS image; no MAVLink dissector |
| GCS base image | `python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016` | |
| Host scripts base image | `ubuntu:22.04@sha256:1ec65b2719518e27d4d25f104d93f9fac60dc437f81452302406825c46fcc9cb` | local image `c2-host-tools:1` |
| apt/pip packages of the images | not pinned by version | lists recorded in `data/manifests/images/` (`tools/image-manifest.sh`) |

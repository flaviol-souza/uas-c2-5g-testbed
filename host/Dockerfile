# host/Dockerfile — imagem local usada pelos scripts do host (carga de módulos e DKMS).
# Construída uma vez (host/common.sh); depois disso os scripts funcionam sem rede.
# Base fixada por digest (ubuntu:22.04 em 2026-12-04).
FROM ubuntu:22.04@sha256:1ec65b2719518e27d4d25f104d93f9fac60dc437f81452302406825c46fcc9cb

RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends kmod dkms gcc-12 libelf-dev \
 && rm -rf /var/lib/apt/lists/*

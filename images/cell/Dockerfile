# images/cell/Dockerfile — controlador de células (M3).
# Roda no namespace de rede do gNB (network_mode: service:ueransim) e aplica o tc no enlace `ran`.
FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016

RUN apt-get update -qq && apt-get install -y --no-install-recommends \
        iproute2 \
    && rm -rf /var/lib/apt/lists/*

# Sem pip: o controlador usa a CLI do tc (pyroute2 0.9.5 falha com ERANGE no netem; ver tools/cellctl.py)

CMD ["sleep", "infinity"]

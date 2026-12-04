# images/gcs/Dockerfile
# Ground Control Station: Python 3.12 + MAVSDK + iproute2.
# Roda na privnet do free5GC (lado N6).
# Precisa de cap_add: NET_ADMIN para adicionar rota de volta ao pool do UE.

FROM python:3.12-slim

RUN apt-get update -qq && apt-get install -y --no-install-recommends \
        iproute2 \
        tcpdump \
        tshark \
        iputils-ping \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir "mavsdk>=3,<4"  # v4 mudou a API (System() não é mais construível)

WORKDIR /gcs
COPY smoke_test.py /gcs/smoke_test.py

CMD ["sleep", "infinity"]

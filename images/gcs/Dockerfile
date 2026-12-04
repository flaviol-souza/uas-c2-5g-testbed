# images/gcs/Dockerfile
# Ground Control Station: Python 3.12 + MAVSDK + iproute2.
# Roda na privnet do free5GC (lado N6).
# Precisa de cap_add: NET_ADMIN para adicionar rota de volta ao pool do UE.

FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016

RUN apt-get update -qq && apt-get install -y --no-install-recommends \
        iproute2 \
        tcpdump \
        tshark \
        iputils-ping \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir mavsdk==3.17.4 pymavlink==2.4.50 pyulog==1.4.0  # mavsdk v4 mudou a API; pymavlink: verificação cruzada TIMESYNC

WORKDIR /gcs
COPY smoke_test.py /gcs/smoke_test.py

CMD ["sleep", "infinity"]

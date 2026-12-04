# images/cell/Dockerfile — cell controller (M3).
# Runs in the gNB network namespace (network_mode: service:ueransim) and applies tc on the `ran` link.
FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016

RUN apt-get update -qq && apt-get install -y --no-install-recommends \
        iproute2 \
    && rm -rf /var/lib/apt/lists/*

# No pip: the controller uses the tc CLI (pyroute2 0.9.5 fails with ERANGE on netem; see tools/cellctl.py)

CMD ["sleep", "infinity"]

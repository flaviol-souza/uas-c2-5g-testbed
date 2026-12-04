# images/drone/Dockerfile
# PX4 v1.18.0 SITL + Gazebo Harmonic, headless.
# Baseado na imagem oficial; adiciona iproute2 para configuração de rota 5G.
# O contêiner compartilha o namespace de rede do contêiner `ue` (network_mode: service:ue),
# portanto enxerga a uesimtun0.

FROM px4io/px4-sitl-gazebo:v1.18.0@sha256:3b8c020d54dc23f508e90ba39566611a2606138aface2a6404991648382e1a52

# iproute2: ip route add  |  jq: parse MAVLink params (diagnóstico)
RUN apt-get update -qq && apt-get install -y --no-install-recommends \
        iproute2 \
        jq \
    && rm -rf /var/lib/apt/lists/*

# Link GCS do PX4: unicast para $PX4_GCS_IP (mavlink -t). Sem isso o destino é 127.0.0.1.
RUN sed -i 's|^mavlink start -x -u \$udp_gcs_port_local -r 4000000 -f|mavlink start -x -u $udp_gcs_port_local -r 4000000 -f -t ${PX4_GCS_IP:-127.0.0.1}|' /opt/px4-gazebo/etc/init.d-posix/px4-rc.mavlink \
 && grep -q 'PX4_GCS_IP' /opt/px4-gazebo/etc/init.d-posix/px4-rc.mavlink

# entrypoint.sh configura a rota 5G e inicia o PX4
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]

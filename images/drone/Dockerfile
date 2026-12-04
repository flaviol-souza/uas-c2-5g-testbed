# images/drone/Dockerfile
# PX4 v1.18.0 SITL + Gazebo Harmonic, headless.
# Based on the official image; adds iproute2 for 5G route configuration.
# The container shares the network namespace of the `ue` container (network_mode: service:ue),
# so it sees uesimtun0.

FROM px4io/px4-sitl-gazebo:v1.18.0@sha256:3b8c020d54dc23f508e90ba39566611a2606138aface2a6404991648382e1a52

# iproute2: ip route add  |  jq: parse MAVLink params (diagnostics)
RUN apt-get update -qq && apt-get install -y --no-install-recommends \
        iproute2 \
        jq \
    && rm -rf /var/lib/apt/lists/*

# PX4 GCS link: unicast to $PX4_GCS_IP (mavlink -t). Without this the destination is 127.0.0.1.
RUN sed -i 's|^mavlink start -x -u \$udp_gcs_port_local -r 4000000 -f|mavlink start -x -u $udp_gcs_port_local -r 4000000 -f -t ${PX4_GCS_IP:-127.0.0.1}|' /opt/px4-gazebo/etc/init.d-posix/px4-rc.mavlink \
 && grep -q 'PX4_GCS_IP' /opt/px4-gazebo/etc/init.d-posix/px4-rc.mavlink

# entrypoint.sh configures the 5G route and starts PX4
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]

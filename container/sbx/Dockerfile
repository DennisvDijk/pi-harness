# Variant of pi-harness for Docker Sandboxes. Docker's kit contract requires a non-root `agent`
# user at UID 1000 with passwordless sudo and /home/agent. The sudo requirement means the agent
# CAN change /opt/pi-harness inside its sandbox: the boundary here is the sandbox microVM, its
# network policy and the host-side key injection, not the read-only harness of the compose profile.
#   docker build -f container/sbx/Dockerfile -t pi-harness-sbx:1.7.0 .   (after building pi-harness:1.7.0)
ARG BASE=pi-harness:1.8.0
FROM ${BASE}
USER root
RUN apt-get update && apt-get install -y --no-install-recommends sudo && rm -rf /var/lib/apt/lists/* \
 && groupmod -g 1000 agent && usermod -u 1000 -g 1000 agent \
 && chown -R agent:agent /home/agent /workspace \
 && echo 'agent ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/agent && chmod 0440 /etc/sudoers.d/agent
ENV PI_MODELS_FILE=models.env.json
USER agent

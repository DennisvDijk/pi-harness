# Pi in a container: the strongest isolation for autonomous runs (Pi's own security docs
# recommend isolating the whole process). Build from the bundle root:
#   docker build -f container/Dockerfile -t pi-harness:1.8.0 .
# For production, pin the base image by digest: --build-arg BASE_IMAGE=node:22-bookworm-slim@sha256:...
# Pi needs Node >= 22.19.
ARG BASE_IMAGE=node:22-bookworm-slim
FROM ${BASE_IMAGE}

ARG PI_VERSION=1.8.0
ARG PI_LSP_VERSION=0.49.13

# The full gate treats a missing scanner as FAIL, so the image ships them.
# gitleaks checksums from gitleaks_8.30.1_checksums.txt of the GitHub release. Changing the
# version means changing both checksums.
ARG GITLEAKS_VERSION=8.30.1
ARG GITLEAKS_SHA256_AMD64=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
ARG GITLEAKS_SHA256_ARM64=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080
ARG SEMGREP_VERSION=1.188.0
ARG TARGETARCH

RUN apt-get update \
 && apt-get install -y --no-install-recommends git jq ripgrep shellcheck ca-certificates curl python3-venv \
 && rm -rf /var/lib/apt/lists/*

RUN case "${TARGETARCH:-amd64}" in \
      amd64) GA=x64;   SUM="${GITLEAKS_SHA256_AMD64}" ;; \
      arm64) GA=arm64; SUM="${GITLEAKS_SHA256_ARM64}" ;; \
      *) echo "unsupported arch ${TARGETARCH}"; exit 1 ;; esac \
 && curl -fsSLo /tmp/gl.tgz "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_${GA}.tar.gz" \
 && echo "${SUM}  /tmp/gl.tgz" | sha256sum -c - \
 && tar -xzf /tmp/gl.tgz -C /usr/local/bin gitleaks && rm /tmp/gl.tgz \
 && python3 -m venv /opt/semgrep && /opt/semgrep/bin/pip install --no-cache-dir "semgrep==${SEMGREP_VERSION}" \
 && ln -s /opt/semgrep/bin/semgrep /usr/local/bin/semgrep

RUN npm install -g --ignore-scripts "@earendil-works/pi-coding-agent@${PI_VERSION}" \
 && npm cache clean --force

# The harness lives in /opt, owned by root: the agent user can read and run it, never change it.
COPY core /opt/pi-harness/core
COPY harness/sandbox.json /opt/pi-harness/sandbox.json
COPY agent /opt/pi-harness/agent
COPY container/models.container.json /opt/pi-harness/agent/models.json
COPY container/models.work.json /opt/pi-harness/agent/models.work.json
# For sandboxes that inject the key through their proxy (OpenShell, Docker Sandboxes): PI_MODELS_FILE=models.env.json
COPY container/models.env.json /opt/pi-harness/agent/models.env.json
COPY container/gateway /opt/pi-harness/gateway
COPY container/entrypoint.sh /opt/pi-harness/entrypoint.sh
RUN chmod -R a+rX,go-w /opt/pi-harness && chmod 0755 /opt/pi-harness/entrypoint.sh /opt/pi-harness/core/*.sh

# Pinned community package, installed at build time into /opt (read-only for the agent) and
# referenced as a local path, so Pi never installs or updates packages at runtime.
RUN npm install -g --ignore-scripts --prefix /opt/pi-harness/packages "@narumitw/pi-lsp@${PI_LSP_VERSION}" \
 && npm cache clean --force \
 && jq '.packages = ["/opt/pi-harness/packages/lib/node_modules/@narumitw/pi-lsp"]' \
      /opt/pi-harness/agent/settings.json > /tmp/s.json && mv /tmp/s.json /opt/pi-harness/agent/settings.json \
 && chmod -R a+rX,go-w /opt/pi-harness

RUN groupadd -g 10001 agent && useradd -u 10001 -g agent -m -s /bin/bash agent \
 && install -d -o agent -g agent /workspace     # owned by agent for sandboxes that upload into it
USER agent
# Pre-create the state dir so a fresh named volume takes over agent ownership.
RUN mkdir -p /home/agent/.pi/agent /home/agent/.pi/state /home/agent/.cache

ENV HARNESS_CORE_DIR=/opt/pi-harness/core \
    PI_CODING_AGENT_DIR=/home/agent/.pi/agent \
    PI_CODING_AGENT_SESSION_DIR=/home/agent/.pi/state/sessions \
    PI_TRUST_SANDBOX=off \
    PI_SANDBOX=container \
    PI_GATE_WAIVER=off \
    PI_OFFLINE=1 \
    PI_PACKAGES_DIR=/opt/pi-harness/packages/lib/node_modules \
    SEMGREP_SEND_METRICS=off \
    NO_UPDATE_NOTIFIER=1

WORKDIR /workspace
ENTRYPOINT ["/opt/pi-harness/entrypoint.sh"]
CMD ["pi", "--approve"]

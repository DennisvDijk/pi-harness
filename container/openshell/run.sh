#!/usr/bin/env bash
# Run the pi-harness image in an NVIDIA OpenShell sandbox. Based on the OpenShell docs (policy
# schema v1, provider profiles) and NVIDIA's Pi + vLLM playbook. Not executed in the bundle's CI:
# run `openshell profile lint` and inspect `openshell policy get <name> --full` on first use.
#
#   LITELLM_API_KEY=... WORKSPACE=~/pi-workspace bash container/openshell/run.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
NAME="${SANDBOX_NAME:-pi-ws}"
WORKSPACE="${WORKSPACE:?set WORKSPACE to your workspace repo}"
IMAGE="${IMAGE:-pi-harness:1.8.0}"

# Personal shed: home inference server only. Company LiteLLM is a work-profile provider and is not attached here.
# PI_PROFILE=work attaches litellm-gateway instead, and does not attach home inference server.
PROFILE="${PI_PROFILE:-home}"
if [ "$PROFILE" = "work" ]; then
  openshell profile lint -f "$HERE/litellm-gateway.yaml"
  openshell profile import -f "$HERE/litellm-gateway.yaml" || openshell profile update litellm-gateway -f "$HERE/litellm-gateway.yaml"
  openshell provider get litellm >/dev/null 2>&1 \
    || LITELLM_API_KEY="${LITELLM_API_KEY:?set LITELLM_API_KEY once, OpenShell stores it outside the sandbox}" \
       openshell provider create --name litellm --type litellm-gateway --from-existing
  PROVIDERS=(--provider litellm)
  MODELS=models.work.json
else
  openshell profile lint -f "$HERE/home-inference-vllm.yaml"
  openshell profile import -f "$HERE/home-inference-vllm.yaml" || openshell profile update home-inference-vllm -f "$HERE/home-inference-vllm.yaml"
  openshell provider get home-inference >/dev/null 2>&1 || openshell provider create --name home-inference --type home-inference-vllm
  PROVIDERS=(--provider home-inference)
  MODELS=models.env.json
fi

# The workspace is uploaded (a copy, not a live mount). Bring results back through git.
openshell sandbox create --name "$NAME" --from "$IMAGE" --policy "$HERE/policy.yaml" \
  "${PROVIDERS[@]}" --upload "$WORKSPACE:/workspace"
openshell sandbox exec -n "$NAME" --tty -- env PI_MODELS_FILE="$MODELS" PI_PROFILE="$PROFILE" /opt/pi-harness/entrypoint.sh pi --approve

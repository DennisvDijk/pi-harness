#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok() always succeeds, so "A && ok || bad" is safe here
# Acceptance tests for the container profile that need no image build:
#   1. compose.yaml: hardening flags and read-only overlays for every protected path
#   2. entrypoint.sh: agent config is restored from the read-only harness on every start
#   3. the workspace role of the e2e test with PI_TRUST_SANDBOX=off (the container setting)
# Building and running the image itself is a separate step: docker compose build && run.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; BUNDLE="$(cd "$HERE/.." && pwd)"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n      %s\n' "$1" "${2:-}"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# 1. compose
if command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
  cp -R "$BUNDLE/workspace-template" "$T/ws"; git -C "$T/ws" init -q; : >"$T/key"
  if WORKSPACE_DIR="$T/ws" LITELLM_KEY_FILE="$T/key" docker compose -f "$BUNDLE/container/compose.yaml" config --format json >"$T/c.json" 2>"$T/c.err"; then
    ok "compose.yaml is valid"
    S='.services.pi'
    jq -e "$S.read_only == true and $S.cap_drop == [\"ALL\"] and ($S.security_opt | index(\"no-new-privileges:true\")) and $S.user == \"10001:10001\"" "$T/c.json" >/dev/null \
      && ok "non-root, read-only root, no capabilities, no-new-privileges" || bad "hardening flags" "$(jq -c "$S | {read_only,cap_drop,security_opt,user}" "$T/c.json")"
    jq -e "[$S.volumes[] | .source // \"\"] | any(test(\"docker.sock\")) | not" "$T/c.json" >/dev/null && ok "no Docker socket mounted" || bad "docker socket"
    for p in AGENTS.md .pi/skills .pi/gates.sh .pi/trust.json tools .git/hooks .git/config; do
      jq -e --arg t "/workspace/$p" "$S.volumes[] | select(.target == \$t) | .read_only == true" "$T/c.json" >/dev/null \
        && ok "read-only overlay: $p" || bad "read-only overlay: $p"
    done
    jq -e --arg ws "$T/ws" "$S.volumes[] | select(.target == \"/workspace\") | (.read_only // false) == false" "$T/c.json" >/dev/null \
      && ok "rest of the workspace (knowledge, memory, tasks, artifacts) is writable" || bad "workspace rw"
    jq -e '.networks.sandbox.internal == true and (.services.pi.networks | keys) == ["sandbox"]' "$T/c.json" >/dev/null \
      && ok "pi only on the internal network (no route out)" || bad "pi networks" "$(jq -c '{n: .networks, pi: .services.pi.networks}' "$T/c.json")"
    jq -e '.services.pi.environment.HTTPS_PROXY == "http://egress:3128" and .services.pi.environment.HTTP_PROXY == "http://egress:3128"' "$T/c.json" >/dev/null \
      && ok "pi sends HTTP(S) through the egress proxy" || bad "proxy env"
    jq -e '.services.egress.read_only == true and .services.egress.cap_drop == ["ALL"] and (.services.egress.volumes[] | select(.target == "/etc/squid/allowlist.txt") | .read_only == true)' "$T/c.json" >/dev/null \
      && ok "egress proxy hardened, allowlist mounted read-only" || bad "egress hardening"
    ! grep -vE '^\s*(#|$)' "$BUNDLE/container/egress/allowlist.txt" | grep -qE '^\s*(\*|\.|all)\s*$' \
      && ok "default allowlist has no catch-all entry" || bad "allowlist catch-all"
    # Every protected path in the workspace trust.json has a read-only overlay.
    for p in $(jq -r '.protectedPaths[]' "$BUNDLE/workspace-template/.pi/trust.json"); do
      jq -e --arg t "/workspace/${p%/}" "$S.volumes[] | select(.target == \$t) | .read_only == true" "$T/c.json" >/dev/null \
        || bad "protectedPaths entry without read-only mount: $p"
    done
  else
    bad "compose.yaml is valid" "$(cat "$T/c.err")"
  fi
else
  printf 'skip  compose checks (docker compose not available)\n'
fi

# 2. entrypoint
# Checkout: agent/ next to test/. Installed (~/.pi/harness): the installed agent config.
if [ -d "$BUNDLE/agent/extensions/trust" ]; then AG="$BUNDLE/agent"; else AG="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"; fi
SB="$BUNDLE/harness/sandbox.json"; [ -f "$SB" ] || SB="$BUNDLE/sandbox.json"
R="$T/opt"; mkdir -p "$R/agent"
for i in AGENTS.md settings.json agents extensions skills; do cp -R "$AG/$i" "$R/agent/$i"; done
cp "$BUNDLE/container/models.container.json" "$R/agent/models.json"; cp "$SB" "$R/sandbox.json"
H="$T/home"; mkdir -p "$H"
run_ep() { HOME="$H" PI_HARNESS_ROOT="$R" PI_CODING_AGENT_DIR="$H/.pi/agent" PI_CODING_AGENT_SESSION_DIR="$H/.pi/state/sessions" bash "$BUNDLE/container/entrypoint.sh" true; }
run_ep && [ -f "$H/.pi/agent/extensions/trust/index.ts" ] && [ -f "$H/.pi/agent/models.json" ] && ok "entrypoint installs the agent config" || bad "entrypoint install"
echo "// tampered" >"$H/.pi/agent/extensions/trust/index.ts"; echo "evil" >"$H/.pi/agent/AGENTS.md"; mkdir -p "$H/.pi/agent/skills/evil"
mkdir -p "$H/.pi/state/sessions" && echo keep >"$H/.pi/state/sessions/s.jsonl"
run_ep
cmp -s "$H/.pi/agent/extensions/trust/index.ts" "$AG/extensions/trust/index.ts" && cmp -s "$H/.pi/agent/AGENTS.md" "$AG/AGENTS.md" && [ ! -d "$H/.pi/agent/skills/evil" ] \
  && ok "a restart undoes changes the agent made to its own config" || bad "entrypoint restore"
[ -f "$H/.pi/state/sessions/s.jsonl" ] && ok "sessions survive a restart" || bad "sessions kept"
grep -q 'http://gateway:8080/' "$R/agent/models.json" && grep -q '"injected"' "$R/agent/models.json" && ! grep -q 'litellm.example' "$R/agent/models.json" && ! grep -qiE 'sk-[a-z0-9]{10,}' "$R/agent/models.json" && ok "personal container models use the inject gateway and hold no key" || bad "models secret"

# 2b. model files and sandbox profiles (OpenShell, Docker Sandboxes)
cp "$BUNDLE/container/models.env.json" "$R/agent/models.env.json"
HOME="$H" PI_HARNESS_ROOT="$R" PI_CODING_AGENT_DIR="$H/.pi/agent" PI_MODELS_FILE=models.env.json bash "$BUNDLE/container/entrypoint.sh" true \
  && grep -q '"\$ANTHROPIC_API_KEY"' "$H/.pi/agent/models.json" && ok "PI_MODELS_FILE selects the env-placeholder models file" || bad "models.env.json"
HOME="$H" PI_HARNESS_ROOT="$R" PI_CODING_AGENT_DIR="$H/.pi/agent" PI_MODELS_FILE=../../etc/passwd bash "$BUNDLE/container/entrypoint.sh" true 2>/dev/null \
  && bad "PI_MODELS_FILE path traversal refused" || ok "PI_MODELS_FILE path traversal refused"
if python3 -c 'import yaml' 2>/dev/null; then
  OS="$BUNDLE/container/openshell"
  python3 - "$OS" "$BUNDLE/container/sbx/spec.yaml" <<'PY' && ok "OpenShell policy and sbx kit: no root, landlock enforced, no catch-all egress, key only via provider" || bad "sandbox profiles"
import sys, yaml
os_dir, spec = sys.argv[1], sys.argv[2]
pol = yaml.safe_load(open(f"{os_dir}/policy.yaml"))
assert pol["version"] == 1
assert pol["landlock"]["compatibility"] == "hard_requirement"
assert pol["process"]["run_as_user"] not in ("root", "0")
assert "/opt/pi-harness" in pol["filesystem_policy"]["read_only"]
for name, np in pol["network_policies"].items():
    for ep in np["endpoints"]:
        assert ep.get("access") != "full" and "*" not in ep["host"], name
        assert ep.get("enforcement", "enforce") == "enforce", name
prof = yaml.safe_load(open(f"{os_dir}/litellm-gateway.yaml"))
assert prof["credentials"][0]["env_vars"] == ["LITELLM_API_KEY"] and prof["binaries"]
k = yaml.safe_load(open(spec))
assert all("*" not in d for d in k["network"]["allowedDomains"])
PY
else
  printf 'skip  sandbox profile checks (python3-yaml not installed)\n'
fi
! grep -qiE '"apiKey": *"(sk-|[A-Za-z0-9]{24,})' "$BUNDLE/container/models.env.json" "$BUNDLE/container/models.container.json" \
  && ok "no literal keys in any container models file" || bad "literal key in models file"

# 3. e2e workspace role, container setting
if command -v node >/dev/null; then
  if E2E_ROLE=workspace E2E_SANDBOX=off HARNESS_CORE_DIR="$BUNDLE/core" node "$HERE/e2e.mjs" >"$T/e2e.out" 2>&1; then
    ok "e2e workspace role with PI_TRUST_SANDBOX=off ($(grep -c '^ok' "$T/e2e.out") checks)"
  else bad "e2e workspace role (sandbox off)" "$(tail -n 15 "$T/e2e.out")"; fi
fi

echo; echo "container profile: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

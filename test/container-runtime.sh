#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok() always succeeds, so "A && ok || bad" is safe here
# Runtime acceptance tests for the container profile. Needs Docker and the two images:
#   docker compose -f container/compose.yaml build
#   bash test/container-runtime.sh
# Uses a fake model gateway (test/fixtures) on the egress side, so no keys or internet needed.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; BUNDLE="$(cd "$HERE/.." && pwd)"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n      %s\n' "$1" "${2:-}"; }

command -v docker >/dev/null && docker compose version >/dev/null 2>&1 || { echo "skip  container runtime tests (docker compose not available)"; exit 0; }
for img in pi-harness:1.8.0 pi-harness-egress:1; do
  docker image inspect "$img" >/dev/null 2>&1 || { echo "skip  container runtime tests ($img not built: docker compose -f container/compose.yaml build)"; exit 0; }
done

T=$(mktemp -d)
export COMPOSE_PROJECT_NAME="pi-harness-test-$$"
export WORKSPACE_DIR="$T/ws" PROVIDER_KEY_FILE="$T/key" LITELLM_KEY_FILE="$T/key" MODEL_UPSTREAM_BASE="http://allowed.test:8000" EGRESS_ALLOWLIST="$BUNDLE/test/fixtures/allowlist.test.txt"
DC=(docker compose -f "$BUNDLE/container/compose.yaml" -f "$BUNDLE/test/fixtures/compose.egress-test.yaml")
cleanup() { "${DC[@]}" down -v --remove-orphans >/dev/null 2>&1; rm -rf "$T"; }
trap cleanup EXIT

if [ -f "$BUNDLE/install.sh" ]; then bash "$BUNDLE/install.sh" --workspace "$WORKSPACE_DIR" >/dev/null
else  # installed layout (~/.pi/harness): no install.sh next to the tests
  cp -R "$BUNDLE/workspace-template" "$WORKSPACE_DIR" && git -C "$WORKSPACE_DIR" init -q \
    && git -C "$WORKSPACE_DIR" -c user.email=t@t -c user.name=t add -A \
    && git -C "$WORKSPACE_DIR" -c user.email=t@t -c user.name=t commit -qm init
fi
[ -f "$WORKSPACE_DIR/tools/lint" ] || { bad "test workspace created" "$WORKSPACE_DIR"; exit 1; }
chmod -R a+rwX "$WORKSPACE_DIR"            # the container user (10001) must be able to write knowledge/memory/tasks
printf 'test-key-%s' "$$" >"$LITELLM_KEY_FILE"; chmod 644 "$LITELLM_KEY_FILE"
"${DC[@]}" up -d egress upstream >/dev/null 2>&1 || { bad "egress + fake gateway start" "$("${DC[@]}" logs 2>&1 | tail -n 20)"; exit 1; }
sleep 2
run() { "${DC[@]}" run --rm -T pi bash -c "$1" 2>/dev/null; }

# --- hardening
OUT=$(run 'id -u; grep -E "^(CapEff|NoNewPrivs)" /proc/self/status | tr -s "\t" " "; for p in tools/x AGENTS.md .git/config .pi/skills/x /opt/pi-harness/x /usr/local/bin/x; do touch "$p" 2>/dev/null && echo "WRITABLE $p"; done; touch memory/ok && echo MEMORY_RW; test -S /var/run/docker.sock && echo DOCKER_SOCK; cat /run/secrets/provider_key /run/secrets/litellm_key 2>/dev/null || echo KEY_ABSENT; echo')
[ "$(printf '%s\n' "$OUT" | sed -n 1p)" = 10001 ] && ok "runs as uid 10001" || bad "uid" "$OUT"
printf '%s' "$OUT" | grep -q 'CapEff: 0000000000000000' && printf '%s' "$OUT" | grep -q 'NoNewPrivs: 1' && ok "no capabilities, no-new-privileges" || bad "caps" "$OUT"
printf '%s' "$OUT" | grep -q WRITABLE && bad "protected paths and root filesystem are read-only" "$(printf '%s' "$OUT" | grep WRITABLE)" || ok "protected paths and root filesystem are read-only"
printf '%s' "$OUT" | grep -q MEMORY_RW && ok "workspace memory is writable" || bad "memory rw" "$OUT"
printf '%s' "$OUT" | grep -q DOCKER_SOCK && bad "no Docker socket" || ok "no Docker socket"
printf '%s' "$OUT" | grep -q KEY_ABSENT && ! printf '%s' "$OUT" | grep -q "test-key-$$" && ok "model key is not readable in the agent container" || bad "secret file readable" "$OUT"

# --- egress
OUT=$(run 'getent hosts example.com >/dev/null && echo DNS_EXTERNAL; getent hosts allowed.test >/dev/null && echo DNS_UPSTREAM;
  curl -s -o /dev/null -w "direct=%{http_code}\n" --noproxy "*" --max-time 5 http://allowed.test:8000/health;
  curl -s -o /dev/null -w "allowed=%{http_code}\n" --max-time 10 http://allowed.test:8000/health;
  curl -s -o /dev/null -w "blocked=%{http_code}\n" --max-time 10 http://blocked.test:8000/health;
  curl -s -o /dev/null -w "connect_blocked=%{http_code}\n" --max-time 10 https://blocked.test/ 2>/dev/null; echo "connect_blocked_rc=$?";
  curl -s -o /dev/null -w "connect_port=%{http_code}\n" --max-time 10 -p http://allowed.test:8443/ 2>/dev/null; echo "connect_port_rc=$?"')
printf '%s' "$OUT" | grep -q DNS_EXTERNAL && bad "no external DNS from the sandbox network" "$OUT" || ok "no external DNS from the sandbox network"
printf '%s' "$OUT" | grep -q DNS_UPSTREAM && bad "egress-side hosts not resolvable from the sandbox" || ok "egress-side hosts not resolvable from the sandbox"
printf '%s' "$OUT" | grep -q 'direct=000' && ok "no direct connection out (internal network)" || bad "direct egress" "$OUT"
printf '%s' "$OUT" | grep -q 'allowed=200' && ok "allowlisted host reachable through the proxy" || bad "allowed via proxy" "$OUT"
printf '%s' "$OUT" | grep -q 'blocked=403' && ok "host outside the allowlist refused (403)" || bad "blocked via proxy" "$OUT"
printf '%s' "$OUT" | grep -qE 'connect_blocked_rc=(56|7)' && ok "HTTPS tunnel to a host outside the allowlist refused" || bad "CONNECT blocked" "$OUT"
printf '%s' "$OUT" | grep -qE 'connect_port_rc=(56|7)' && ok "tunnel to a port not in ports.txt refused, even for an allowlisted host" || bad "CONNECT port" "$OUT"

# --- Pi end to end: model call through the proxy, key from the secret file
OUT=$(run 'timeout 120 pi --approve --offline -p "Reply with pong." --model fake/fake-1 </dev/null 2>&1 | tail -n 3')
printf '%s' "$OUT" | grep -q pong && ok "pi answers through the egress proxy (model call allowed)" || bad "pi via proxy" "$OUT"
AUTH=$("${DC[@]}" exec -T upstream cat /tmp/fake_llm_auth 2>/dev/null)
[ "$AUTH" = "Bearer test-key-$$" ] && ok "the gateway received the key from the secret file" || bad "key at gateway" "$AUTH"
"${DC[@]}" exec -T upstream sh -c ': > /tmp/fake_llm_auth' 2>/dev/null
OUT=$(run 'echo "Stable prompt prefixes keep the LiteLLM cache warm." | tools/memory/remember lesson "Prompt cache needs stable prefixes" --source "conversation 2026-12-06" >/dev/null;
  SEARCH_EMBED_URL=http://gateway:8080/v1 SEARCH_EMBED_MODEL=fake-embed tools/search/fts embed;
  SEARCH_EMBED_URL=http://gateway:8080/v1 SEARCH_EMBED_MODEL=fake-embed tools/search/fts --hybrid prompt cache | head -n 2')
printf '%s' "$OUT" | grep -qE 'embedded [1-9][0-9]* chunk' && printf '%s' "$OUT" | grep -q hybrid && ok "fts embeddings fetched from the gateway through the egress proxy" || bad "fts embeddings via proxy" "$OUT"
[ "$("${DC[@]}" exec -T upstream cat /tmp/fake_llm_auth 2>/dev/null)" = "Bearer test-key-$$" ] && ok "embedding calls carry the key from the secret file" || bad "embedding key"
OUT=$(run '/opt/pi-harness/entrypoint.sh true; ls ~/.pi/agent/extensions/trust/index.ts >/dev/null && echo TRUST_PRESENT; echo "// tampered" > ~/.pi/agent/extensions/trust/index.ts; echo done')
OUT2=$(run 'grep -q "tampered" ~/.pi/agent/extensions/trust/index.ts && echo STILL_TAMPERED || echo RESTORED')
printf '%s' "$OUT2" | grep -q RESTORED && ok "changes to the agent config do not survive a restart" || bad "restore on start" "$OUT2"

# --- the full harness selftest inside the image (policy, e2e in Pi, stack, workspace)
OUT=$("${DC[@]}" run --rm -T -v "$BUNDLE:/bundle:ro" pi bash -c 'cd /tmp && HARNESS_TEST_DIR=/bundle/test SKIP_CONTAINER_TESTS=1 bash /bundle/selftest.sh /opt/pi-harness/core 2>&1 | grep -E "passed, |^FAIL|^skip " ' </dev/null 2>/dev/null)
if printf '%s' "$OUT" | grep -q 'policy scripts: [0-9]* passed, 0 failed' && ! printf '%s' "$OUT" | grep -qE '[1-9][0-9]* failed|^FAIL'; then
  ok "harness selftest passes inside the image: $(printf '%s\n' "$OUT" | grep 'passed, ' | sed -E 's/ *([^:]+): ([0-9]+) passed.*/\1 \2/' | paste -sd, -)"
else bad "selftest inside the image" "$OUT"; fi
printf '%s\n' "$OUT" | grep '^skip ' | sed 's/^/      /'

echo; echo "container runtime: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

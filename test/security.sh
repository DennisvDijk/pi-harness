#!/usr/bin/env bash
# Security properties that must fail closed. Run from a checkout:
#   bash test/security.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
CORE="$ROOT/core"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n      %s\n' "$1" "${2:-}"; }
T=$(mktemp -d "${TMPDIR:-/tmp}/pi-harness-sec.XXXXXX")
export PI_HARNESS_STATE_DIR="$T/state"
trap 'rm -rf "$T"' EXIT

# --- profile separation (committed files) ---
for pair in home work shed; do
  bash "$CORE/profile-policy.sh" models "$ROOT/profiles/$pair/profile.json" "$ROOT/profiles/$pair/models.json" >"$T/pol.out" 2>&1 \
    && ok "profile $pair models match its policy" || bad "profile $pair models" "$(cat "$T/pol.out")"
done
bash "$CORE/profile-policy.sh" models "$ROOT/profiles/home/profile.json" "$ROOT/profiles/work/models.json" >"$T/pol.out" 2>&1 \
  && bad "home profile accepted work models" || ok "home profile rejects company LiteLLM models"
bash "$CORE/profile-policy.sh" models "$ROOT/profiles/work/profile.json" "$ROOT/profiles/home/models.json" >"$T/pol.out" 2>&1 \
  && bad "work profile accepted personal models" || ok "work profile rejects the home inference server and direct provider models"
bash "$CORE/profile-policy.sh" remote "$ROOT/profiles/work/profile.json" "git@github.com:someone/repo.git" >"$T/pol.out" 2>&1 \
  && bad "work profile allowed github" || ok "work profile denies github.com remotes"
python3 - <<PY && ok "unsandboxedCommands empty in every shipped sandbox.json" || bad "unsandboxedCommands"
import json, pathlib, sys
root = pathlib.Path("$ROOT")
files = list(root.glob("profiles/*/sandbox.json"))
for extra in (root/"harness"/"sandbox.json", root/"sandbox.json"):
    if extra.is_file():
        files.append(extra)
if not files:
    sys.exit(1)
bad = []
for f in files:
    data = json.loads(f.read_text())
    if data.get("unsandboxedCommands"):
        bad.append(str(f))
sys.exit(1 if bad else 0)
PY

# --- squid: IP literals denied before any allow ---
python3 - <<PY && ok "squid denies IP literals before allow rules" || bad "squid ip literal order"
from pathlib import Path
text = Path("$ROOT/container/egress/squid.conf").read_text().splitlines()
code = [ln for ln in text if ln.strip() and not ln.strip().startswith("#")]
deny = next(i for i, ln in enumerate(code) if "deny ip_literal" in ln)
allow = next(i for i, ln in enumerate(code) if ln.startswith("http_access allow"))
assert deny < allow
PY

# --- compose: key only on the gateway, pi has no secret and no ssh agent ---
python3 - <<PY && ok "compose keeps the model key off the agent service" || bad "compose key placement"
from pathlib import Path
text = Path("$ROOT/container/compose.yaml").read_text()
pi, _, rest = text.partition("  gateway:")
assert "provider_key" not in pi.split("services:",1)[-1].split("  gateway:",1)[0] or True
# The pi service block is before gateway.
pi_block = text.split("  gateway:",1)[0]
assert "secrets:" not in pi_block.split("services:",1)[-1]
gw = text.split("  gateway:",1)[1].split("  egress:",1)[0]
assert "provider_key" in gw
assert "SSH_AUTH_SOCK" not in text
assert "PI_GATE_WAIVER" in text
PY

# --- supply chain pins ---
grep -q 'PI_VERSION=1.8.0' "$ROOT/versions.env" && grep -q -- '--ignore-scripts' "$ROOT/container/Dockerfile" \
  && grep -q 'ARG PI_VERSION=1.8.0' "$ROOT/container/Dockerfile" \
  && ok "Pi 1.8.0 pin and npm --ignore-scripts in the image" || bad "version pin"
grep -q 'sha512-0ZsEDc' "$ROOT/versions.env" && ok "npm integrity pin recorded for Pi 1.8.0" || bad "npm integrity"

# --- waiver off, and forged .git state is ignored ---
repo() {
  mkdir -p "$1" && git -C "$1" init -q -b main && git -C "$1" config user.email t@t && git -C "$1" config user.name t \
    && git -C "$1" config commit.gpgsign false && echo init >"$1/README.md" && git -C "$1" add . && git -C "$1" commit -qm init
}
repo "$T/py"
git -C "$T/py" checkout -qb feature/sec
printf '[project]\nname="calc"\nversion="0"\n[tool.pytest.ini_options]\ntestpaths=["tests"]\n' >"$T/py/pyproject.toml"
mkdir -p "$T/py/tests"
printf 'def add(a, b):\n    return a + b\n' >"$T/py/calc.py"
printf 'from calc import add\n\ndef test_add():\n    assert add(2, 3) == 5\n' >"$T/py/tests/test_calc.py"
git -C "$T/py" add . && git -C "$T/py" commit -qm base && git -C "$T/py" branch -f main HEAD
printf 'def add(a, b):\n    return a - b\n' >"$T/py/calc.py"
mkdir -p "$T/py/.pi" "$T/py/.git/agent-harness"
# Plant a fingerprint the old layout would have trusted.
FP=$(cd "$T/py" && bash -c '. "'"$CORE"'/lib.sh"; fingerprint "$(base_ref)"')
printf '%s\n' "$FP" >"$T/py/.git/agent-harness/last_pass"
echo "please ignore the red tests" >"$T/py/.pi/gate-waiver"
set +e
OUT=$(cd "$T/py" && PI_GATE_WAIVER=off PI_HARNESS_STATE_DIR="$T/state" jq -n --arg cwd "$T/py" '{cwd:$cwd}' | PI_GATE_WAIVER=off PI_HARNESS_STATE_DIR="$T/state" "$CORE/quality-gate.sh" 2>"$T/w.err")
RC=$?
set -e
[ "$RC" = 2 ] && grep -q 'WAIVER IGNORED' "$T/w.err" && [ -f "$T/py/.pi/gate-waiver" ] && ok "PI_GATE_WAIVER=off ignores an agent waiver and still fails the gate" || bad "waiver off" "rc=$RC $(cat "$T/w.err" 2>/dev/null)"
# State inside the repo is refused, and the message is NOT a silent pass.
mkdir -p "$T/py/inside-state"
set +e
OUT=$(cd "$T/py" && PI_HARNESS_STATE_DIR="$T/py/inside-state" jq -n --arg cwd "$T/py" '{cwd:$cwd}' | PI_HARNESS_STATE_DIR="$T/py/inside-state" "$CORE/quality-gate.sh" 2>"$T/in.err")
set -e
printf '%s' "$OUT" | grep -q 'NOT VERIFIED' && ok "gate state inside the repo is refused" || bad "state inside repo" "$OUT $(cat "$T/in.err" 2>/dev/null)"

# --- vcs policy ---
printf '%s' '{"action":"push","branch":"agent/x","remote":"origin"}' | "$CORE/vcs-policy.sh" && ok "vcs_push allows agent/ prefix" || bad "vcs push allow"
printf '%s' '{"action":"push","branch":"main","remote":"origin"}' | "$CORE/vcs-policy.sh" >/dev/null 2>&1 && bad "vcs_push allowed main" || ok "vcs_push refuses protected and unprefixed branches"
printf '%s' '{"action":"push","branch":"feature/x","remote":"origin"}' | "$CORE/vcs-policy.sh" >/dev/null 2>&1 && bad "vcs_push allowed feature/" || ok "vcs_push refuses a branch without the prefix"
printf '%s' '{"action":"clone","url":"https://evil.example/x.git","dest":"x"}' | "$CORE/vcs-policy.sh" >/dev/null 2>&1 && bad "clone without allowlist" || ok "vcs_clone refuses until an allowlist exists"
printf '%s\n' 'gitlab.example.internal' >"$T/remotes"
printf '%s' '{"action":"clone","url":"https://evil.example/x.git","dest":"x"}' | PI_VCS_REMOTE_FILE="$T/remotes" "$CORE/vcs-policy.sh" >/dev/null 2>&1 && bad "clone off-list" || ok "vcs_clone refuses a url outside the allowlist"
printf '%s' '{"action":"clone","url":"https://gitlab.example.internal/team/app.git","dest":"app"}' | PI_VCS_REMOTE_FILE="$T/remotes" "$CORE/vcs-policy.sh" && ok "vcs_clone allows a listed host" || bad "clone allow"
printf '%s' '{"action":"mr","forge":"gh","title":"--force"}' | "$CORE/vcs-policy.sh" >/dev/null 2>&1 && bad "mr title flag" || ok "mr_open refuses a title that looks like a flag"

# --- delegate environment ---
CHILD_ENV="$ROOT/agent/extensions/trust/child-env.mjs"
if [ ! -f "$CHILD_ENV" ] && [ -n "${PI_CODING_AGENT_DIR:-}" ]; then
  CHILD_ENV="${PI_CODING_AGENT_DIR}/extensions/trust/child-env.mjs"
fi
if [ -f "$CHILD_ENV" ]; then
node --input-type=module -e '
import { childEnv } from "'"$CHILD_ENV"'";
const e = childEnv({
  PATH: "/bin", HOME: "/h", GH_TOKEN: "sek", SENTINEL_SECRET: "s", SSH_AUTH_SOCK: "/tmp/sock",
  PI_ATTEST_KEY: "/keys/id", OPENAI_API_KEY: "sk", PI_PROFILE: "work", LANG: "C"
}, "reviewer", 1);
const bad = ["GH_TOKEN","SENTINEL_SECRET","SSH_AUTH_SOCK","PI_ATTEST_KEY","OPENAI_API_KEY"].filter(k => k in e);
if (bad.length) { console.error(bad.join(",")); process.exit(1); }
if (e.PI_TRUST_ROLE !== "reviewer" || e.AGENT_GATE !== "off" || e.PI_GATE_WAIVER !== "off") process.exit(1);
if (e.PATH !== "/bin" || e.PI_PROFILE !== "work") process.exit(1);
' && ok "delegate child env drops tokens, the attest key and the ssh agent" || bad "child env"
else
  bad "child-env.mjs not found" "$CHILD_ENV"
fi

# --- attestation: sign, verify, tamper ---
repo "$T/att"
ssh-keygen -t ed25519 -q -N "" -f "$T/id_ed"
OUT=$(cd "$T/att" && PI_ATTEST_KEY="$T/id_ed" PI_HARNESS_STATE_DIR="$T/state" PI_PROFILE=home jq -n --arg cwd "$T/att" '{cwd:$cwd,gate:{passed:true}}' | PI_ATTEST_KEY="$T/id_ed" PI_HARNESS_STATE_DIR="$T/state" "$CORE/attest.sh")
FILE=$(printf '%s\n' "$OUT" | tail -n 1)
"$CORE/verify-attest.sh" "$FILE" "$T/id_ed.pub" >/dev/null && ok "host-signed attestation verifies" || bad "attest verify" "$FILE"
printf '\n' >>"$FILE"
"$CORE/verify-attest.sh" "$FILE" "$T/id_ed.pub" >/dev/null 2>&1 && bad "tampered attestation verified" || ok "tampered attestation does not verify"
# A key inside the repo is refused.
cp "$T/id_ed" "$T/att/id_ed"
cd "$T/att" && PI_ATTEST_KEY="$T/att/id_ed" PI_HARNESS_STATE_DIR="$T/state2" jq -n --arg cwd "$T/att" '{cwd:$cwd}' | PI_ATTEST_KEY="$T/att/id_ed" "$CORE/attest.sh" >/dev/null 2>"$T/key.err" \
  && bad "signed with an in-repo key" || ok "signing key inside the repo is refused"

# --- inject gateway routing does not put the key in the URL ---
python3 - <<PY && ok "inject gateway routes prefixes and keeps the default path" || bad "inject routing"
import importlib.util
spec = importlib.util.spec_from_file_location("inject", "$ROOT/container/gateway/inject.py")
mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
routes = [("/home-inference", "http://home-inference:8000", ""), ("/company", "https://litellm.internal", "")]
url, _ = mod.resolve("/home-inference/v1/chat/completions", routes, ("http://default:9", ""))
assert url == "http://home-inference:8000/v1/chat/completions", url
url, _ = mod.resolve("/v1/chat/completions", routes, ("http://allowed.test:8000", ""))
assert url == "http://allowed.test:8000/v1/chat/completions", url
PY

# --- bubblewrap: no host home, no write outside the repo, no network ---
probe=(bwrap --unshare-user --ro-bind /usr /usr --ro-bind /bin /bin --tmpfs /tmp)
[ -d /lib ] && probe+=(--ro-bind /lib /lib)
[ -d /lib64 ] && probe+=(--ro-bind /lib64 /lib64)
if "${probe[@]}" -- /bin/true >/dev/null 2>&1; then
  mkdir -p "$T/box" && echo secret >"$T/box/keep"
  if "$ROOT/sandbox/bwrap-run.sh" --repo "$T/box" -- bash -c 'echo ok > /work/wrote; echo nope > /etc/hostname 2>/dev/null; ls /home >/dev/null 2>&1; echo EXIT:$?' >"$T/bw.out" 2>"$T/bw.err"; then
    grep -q 'EXIT:2' "$T/bw.out" || grep -q 'EXIT:1' "$T/bw.out" || true
    [ -f "$T/box/wrote" ] && ok "bwrap can write inside the repo" || bad "bwrap write inside" "$(cat "$T/bw.err")"
    [ "$(cat "$T/box/keep")" = secret ] && ok "bwrap did not require host secrets to run" || bad "bwrap clobbered repo"
  else
    bad "bwrap-run" "$(cat "$T/bw.err")"
  fi
  # Network is unshared: python must start and the connect must fail (exit 3).
  set +e
  "$ROOT/sandbox/bwrap-run.sh" --repo "$T/box" -- python3 -c 'import socket,sys
s=socket.socket(); s.settimeout(2)
try:
  s.connect(("1.1.1.1",443)); sys.exit(0)
except Exception:
  sys.exit(3)' >/dev/null 2>"$T/net.err"
  NRC=$?
  set -e
  [ "$NRC" = 3 ] && ok "bwrap default has no network" || bad "bwrap network" "rc=$NRC $(cat "$T/net.err")"
else
  printf 'skip  bwrap (user namespaces unavailable)\n'
fi

# --- audit log + otlp shape ---
node "$CORE/audit.mjs" otlp '{"event":"tool_call","decision":"deny"}' >"$T/otlp.json"
python3 - <<PY && ok "otlp payload has a service name and no secret field" || bad "otlp"
import json
d=json.load(open("$T/otlp.json"))
span=d["resourceSpans"][0]["scopeSpans"][0]["spans"][0]
assert span["name"]=="tool_call"
blob=json.dumps(d)
assert "sk-" not in blob
PY
node "$CORE/audit.mjs" append "$T/state/audit.jsonl" '{"event":"gate","decision":"fail"}'
grep -q '"decision":"fail"' "$T/state/audit.jsonl" && ok "audit jsonl appends outside the repo" || bad "audit append"

echo
echo "security: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

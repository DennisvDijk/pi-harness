#!/usr/bin/env bash
# versions.env, mise.toml, and mise.lock stay in lockstep. Every pin is X.Y.Z.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$ROOT/versions.env" "$ROOT/mise.toml" "$ROOT/mise.lock" <<'PY'
import re, sys
env_path, toml_path, lock_path = sys.argv[1:]
env = {}
for line in open(env_path):
    line = line.split("#", 1)[0].strip()
    if not line or "=" not in line:
        continue
    k, v = line.split("=", 1)
    env[k.strip()] = v.strip().strip('"').strip("'")
text = open(toml_path).read()
lock = open(lock_path).read()
full = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")

def mise_version(name):
    quoted = re.escape(name)
    patterns = [
        rf'(?m)^[ \t]*"{quoted}"[ \t]*=[ \t]*"([^"]+)"',
        rf'(?m)^[ \t]*{quoted}[ \t]*=[ \t]*"([^"]+)"',
        rf'(?m)^[ \t]*"{quoted}"[ \t]*=[ \t]*\{{[^}}]*version[ \t]*=[ \t]*"([^"]+)"',
        rf'(?m)^[ \t]*{quoted}[ \t]*=[ \t]*\{{[^}}]*version[ \t]*=[ \t]*"([^"]+)"',
    ]
    for pattern in patterns:
        m = re.search(pattern, text)
        if m:
            return m.group(1)
    sys.exit(f"mise.toml has no version for {name}")

want = {
    "node": "NODE_VERSION",
    "python": "PYTHON_VERSION",
    "jq": "JQ_VERSION",
    "just": "JUST_VERSION",
    "ripgrep": "RG_VERSION",
    "shellcheck": "SHELLCHECK_VERSION",
    "gitleaks": "GITLEAKS_VERSION",
    "semgrep": "SEMGREP_VERSION",
    "herdr": "HERDR_VERSION",
    "npm:@anthropic-ai/sandbox-runtime": "SRT_VERSION",
    "gum": "GUM_VERSION",
    "delta": "DELTA_VERSION",
    "lefthook": "LEFTHOOK_VERSION",
    "shfmt": "SHFMT_VERSION",
    "osv-scanner": "OSV_SCANNER_VERSION",
    "glow": "GLOW_VERSION",
    "aqua:binwiederhier/ntfy": "NTFY_VERSION",
}
bad = 0
for tool, key in want.items():
    got = mise_version(tool)
    exp = env.get(key, "")
    if got != exp:
        print(f"{tool}: mise.toml {got} != versions.env {key}={exp}")
        bad = 1
    elif not full.match(got):
        print(f"{tool}: {got} is not an exact X.Y.Z pin")
        bad = 1
    elif f'version = "{got}"' not in lock and f"version = '{got}'" not in lock:
        print(f"mise.lock has no version = \"{got}\" for {tool}")
        bad = 1
if "lazy = true" not in text.split("herdr", 1)[1][:200]:
    print("herdr must stay lazy so mise install does not enable it")
    bad = 1
action_sha = env.get("RENOVATE_ACTION_SHA", "")
if not re.fullmatch(r"[0-9a-f]{40}", action_sha):
    print("RENOVATE_ACTION_SHA must be a 40-character commit")
    bad = 1
if "lockfile = true" not in text:
    print("mise.toml must set lockfile = true")
    bad = 1
if "checksum = \"sha256:" not in lock:
    print("mise.lock has no sha256 checksums")
    bad = 1
for m in re.finditer(r'(?m)version[ \t]*=[ \t]*"([^"]+)"', text):
    if not full.match(m.group(1)):
        print(f"unpinned mise.toml version: {m.group(1)}")
        bad = 1
for word in ("latest", "stable"):
    if re.search(rf'(?m)^[^#]*\b{word}\b', text):
        print(f"mise.toml contains {word}")
        bad = 1
sys.exit(bad)
PY
echo "versions.env, mise.toml, and mise.lock match"

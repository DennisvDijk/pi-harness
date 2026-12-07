#!/usr/bin/env bash
# versions.env and mise.toml are the same pins. Fail if they drift.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$ROOT/versions.env" "$ROOT/mise.toml" <<'PY'
import re, sys
env_path, toml_path = sys.argv[1:]
env = {}
for line in open(env_path):
    line = line.split("#", 1)[0].strip()
    if not line or "=" not in line:
        continue
    k, v = line.split("=", 1)
    env[k.strip()] = v.strip().strip('"').strip("'")
text = open(toml_path).read()

def mise_version(name):
    quoted = re.escape(name)
    m = re.search(rf'(?m)^[ \t]*"{quoted}"[ \t]*=[ \t]*"([^"]+)"', text)
    if not m:
        m = re.search(rf'(?m)^[ \t]*{quoted}[ \t]*=[ \t]*"([^"]+)"', text)
    if not m:
        m = re.search(rf'(?m)^[ \t]*{quoted}[ \t]*=[ \t]*\{{[^}}]*version[ \t]*=[ \t]*"([^"]+)"', text)
    if not m:
        sys.exit(f"mise.toml has no version for {name}")
    return m.group(1)

want = {
    "node": "NODE_VERSION",
    "python": "PYTHON_VERSION",
    "jq": "JQ_VERSION",
    "ripgrep": "RG_VERSION",
    "shellcheck": "SHELLCHECK_VERSION",
    "gitleaks": "GITLEAKS_VERSION",
    "semgrep": "SEMGREP_VERSION",
    "herdr": "HERDR_VERSION",
    "npm:@anthropic-ai/sandbox-runtime": "SRT_VERSION",
}
bad = 0
for tool, key in want.items():
    got = mise_version(tool)
    exp = env.get(key, "")
    if got != exp:
        print(f"{tool}: mise.toml {got} != versions.env {key}={exp}")
        bad = 1
if "lazy = true" not in text.split("herdr", 1)[1][:200]:
    print("herdr must stay lazy so mise install does not enable it")
    bad = 1
sys.exit(bad)
PY
echo "versions.env and mise.toml match"

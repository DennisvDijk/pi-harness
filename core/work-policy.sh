#!/usr/bin/env bash
# Static checks for the work-profile restrictions. No network.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
bad() { printf '%s\n' "$*" >&2; fail=1; }

ntfy="$ROOT/sandbox/ntfy/server.yml"
[ -f "$ntfy" ] || bad "missing $ntfy"
if [ -f "$ntfy" ]; then
  grep -q 'auth-default-access:.*deny-all' "$ntfy" || bad "ntfy server must deny access by default"
  grep -q '^listen-https:' "$ntfy" || bad "ntfy server must set listen-https"
  grep -q '^listen-http: ""' "$ntfy" || bad "ntfy listen-http must be empty"
  grep -q '0.0.0.0' "$ntfy" && bad "ntfy server must not bind 0.0.0.0"
  grep -q 'ntfy.sh' "$ntfy" && bad "ntfy server must not mention ntfy.sh"
  grep -q 'http://' "$ntfy" && bad "ntfy server config must not contain http://"
fi

if [ -f "$ROOT/lefthook.yml" ] || [ -d "$ROOT/.git" ]; then
  [ -f "$ROOT/lefthook.yml" ] || bad "missing lefthook.yml"
  if [ -f "$ROOT/lefthook.yml" ]; then
    if grep -n -E 'curl |https?://' "$ROOT/lefthook.yml" >/dev/null 2>&1; then
      bad "lefthook.yml must stay local (no curl and no URL)"
    fi
    grep -q 'gitleaks protect --staged' "$ROOT/lefthook.yml" || bad "lefthook must run gitleaks locally"
    grep -q 'shellcheck' "$ROOT/lefthook.yml" || bad "lefthook must run shellcheck"
    grep -q 'shfmt -d' "$ROOT/lefthook.yml" || bad "lefthook must run shfmt"
  fi
fi

if grep -R -n -E -- '--download-offline-databases|-k|--insecure|NODE_TLS_REJECT_UNAUTHORIZED=0' \
  "$ROOT/core/osv-scan.sh" "$ROOT/core/ntfy.sh" "$ROOT/core/renovate-relock.sh" >/dev/null 2>&1; then
  bad "a new tool script disables TLS, downloads the OSV database, or skips verification"
fi
grep -q -- '--offline --offline-vulnerabilities' "$ROOT/core/osv-scan.sh" || bad "work osv-scanner path must be offline"
grep -q 'disabled for the work profile' "$ROOT/core/ntfy.sh" || bad "ntfy must refuse the work profile"

wf="$ROOT/.github/workflows/renovate.yml"
if [ -f "$wf" ] || [ -f "$ROOT/renovate.json" ] || [ -d "$ROOT/.git" ]; then
  [ -f "$wf" ] || bad "missing renovate workflow"
  [ -f "$ROOT/renovate.json" ] || bad "missing renovate.json"
fi
if [ -f "$wf" ]; then
  grep -q 'secrets.GITHUB_TOKEN' "$wf" || bad "renovate must use GITHUB_TOKEN"
  grep -q 'RENOVATE_TOKEN' "$wf" && bad "renovate must not use a Mend or personal token"
  grep -q 'renovatebot/github-action@' "$wf" || bad "renovate must be the self-hosted action"
  # shellcheck disable=SC1091
  sha=$(. "$ROOT/versions.env"; printf '%s\n' "$RENOVATE_ACTION_SHA")
  grep -q "renovatebot/github-action@${sha}" "$wf" || bad "renovate action SHA does not match versions.env"
fi

if [ -f "$ROOT/renovate.json" ]; then
python3 - "$ROOT/renovate.json" <<'PY' || bad "renovate.json failed the policy check"
import json, sys
cfg = json.load(open(sys.argv[1]))
if cfg.get("automerge") not in (False, None):
    sys.exit("top-level automerge must be false")
managers = cfg.get("enabledManagers") or []
allowed = {"custom.regex", "github-actions"}
if set(managers) - allowed:
    sys.exit("renovate managers are not limited to regex and github-actions")
major_off = False
for rule in cfg.get("packageRules") or []:
    types = rule.get("matchUpdateTypes") or []
    if "major" in types and rule.get("automerge") is False:
        major_off = True
if not major_off:
    sys.exit("major updates must set automerge false")
paths = []
for mgr in cfg.get("customManagers") or []:
    paths.extend(mgr.get("fileMatch") or [])
joined = " ".join(paths)
for needle in ("versions.env", "mise.toml", "mise.lock"):
    if needle not in joined and needle.replace(".", "\\.") not in joined:
        sys.exit(f"renovate fileMatch does not include {needle}")
PY
fi

[ "$fail" = 0 ]

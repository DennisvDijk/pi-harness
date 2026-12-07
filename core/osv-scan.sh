#!/usr/bin/env bash
# osv-scanner wrapper.
# Work: local database only (--offline --offline-vulnerabilities). No API, no DB download.
# Any other profile may query the HTTPS API. High and critical findings fail the command.

osv_classify() {
  python3 - "$1" <<'PY'
import json, sys
path = sys.argv[1]
try:
    data = json.load(open(path))
except Exception as exc:
    print(f"osv-scanner output was not JSON ({exc})")
    sys.exit(2)
high = []
other = []
for result in data.get("results") or []:
    for pkg in result.get("packages") or []:
        for vuln in pkg.get("vulnerabilities") or []:
            sev = ((vuln.get("database_specific") or {}).get("severity") or "").upper()
            vid = vuln.get("id") or "unknown"
            if sev in ("HIGH", "CRITICAL"):
                high.append(f"{vid} {sev}")
            elif sev in ("LOW", "MEDIUM", "MODERATE"):
                other.append(f"{vid} {sev}")
            else:
                high.append(f"{vid} UNSCORED")
if high:
    print("high or critical: " + ", ".join(high))
    sys.exit(1)
if other:
    print("below high: " + ", ".join(other))
else:
    print("no known vulnerabilities")
sys.exit(0)
PY
}

osv_main() {
  local profile="${1:-}" root="${2:-.}" tmp rc=0
  if ! command -v osv-scanner >/dev/null 2>&1; then
    printf '%s\n' "osv-scanner is not installed"
    return 0
  fi
  tmp=$(mktemp)
  if [ "$profile" = work ]; then
    set +e
    osv-scanner scan source --offline --offline-vulnerabilities --allow-no-lockfiles --format json -r "$root" >"$tmp" 2>"$tmp.err"
    rc=$?
    set -e
    if ! python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$tmp" >/dev/null 2>&1; then
      printf '%s\n' "work profile: osv-scanner had no local result. Not contacting the API." >&2
      cat "$tmp.err" >&2 || true
      rm -f "$tmp" "$tmp.err"
      return 1
    fi
  else
    set +e
    osv-scanner scan source --allow-no-lockfiles --format json -r "$root" >"$tmp" 2>"$tmp.err"
    rc=$?
    set -e
    if ! python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$tmp" >/dev/null 2>&1; then
      cat "$tmp.err" >&2 || true
      rm -f "$tmp" "$tmp.err"
      return 1
    fi
  fi
  set +e
  osv_classify "$tmp"
  rc=$?
  set -e
  rm -f "$tmp" "$tmp.err"
  return "$rc"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  osv_main "$@"
fi

#!/usr/bin/env bash
# Work-profile restrictions for ntfy, osv-scanner, Renovate, and profile env files.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
bash "$ROOT/core/work-policy.sh"

# shellcheck disable=SC1091
. "$ROOT/core/ntfy.sh"
ntfy_url_ok "https://alerts.example.ts.net/pi"
ntfy_url_ok "https://100.70.1.2/pi"
if ntfy_url_ok "http://alerts.example.ts.net/pi"; then exit 1; fi
if ntfy_url_ok "https://ntfy.sh/topic"; then exit 1; fi
if ntfy_url_ok "https://x.ntfy.sh/topic"; then exit 1; fi
if ntfy_url_ok "https://user:pw@alerts.example.ts.net/pi"; then exit 1; fi
if ntfy_url_ok "https://alerts.example.ts.net/pi?x=1"; then exit 1; fi
if ntfy_url_ok "https://example.com/pi"; then exit 1; fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-policy.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME/.pi/profiles/work" "$HOME/.pi/profiles/home"
printf '%s\n' "https://alerts.example.ts.net/pi" >"$HOME/.pi/profiles/work/ntfy.url"
printf '%s\n' "https://alerts.example.ts.net/pi" >"$HOME/.pi/profiles/home/ntfy.url"
called="$TMP/called"
: >"$called"
ntfy_curl() { printf '%s\n' called >>"$called"; }
set +e
( ntfy_send work reviewer ) >"$TMP/work-send.out" 2>&1
rc=$?
set -e
[ "$rc" -ne 0 ]
grep -q 'disabled for the work profile' "$TMP/work-send.out"
[ ! -s "$called" ]

ntfy_token() { printf '%s\n' 'test-token'; }
ntfy_curl() {
  printf '%s\n' "$2" >"$TMP/body"
  printf '%s\n' "$3" >"$TMP/url"
}
( ntfy_send home reviewer ) >/dev/null
grep -q '^agent reviewer needs input id=' "$TMP/body"
grep -q 'https://alerts.example.ts.net/pi' "$TMP/url"
if grep -q 'test-token' "$TMP/body"; then exit 1; fi
printf '%s\n' 'http://alerts.example.ts.net/pi' >"$HOME/.pi/profiles/home/ntfy.url"
set +e
( ntfy_send home reviewer ) >"$TMP/http.out" 2>&1
rc=$?
set -e
[ "$rc" -ne 0 ]
grep -q 'https' "$TMP/http.out"

# shellcheck disable=SC1091
. "$ROOT/core/profile-env.sh"
profile_write_dotenv "$TMP/profile.env" work srt
profile_write_env_sh "$TMP/env.sh" work srt "$HOME/.local/bin"
profile_env_reject_secrets "$TMP/profile.env"
profile_env_reject_secrets "$TMP/env.sh"
if grep -q 'API_KEY=' "$TMP/profile.env"; then exit 1; fi
printf '%s\n' 'API_KEY=nope' >>"$TMP/profile.env"
if profile_env_reject_secrets "$TMP/profile.env"; then exit 1; fi

mkdir -p "$HOME/.pi/profiles/work"
cp "$TMP/profile.env" "$HOME/.pi/profiles/work/profile.env"
# The secret line was appended. Write a clean one for activate.
profile_write_dotenv "$HOME/.pi/profiles/work/profile.env" work srt
proj="$TMP/proj"
mkdir -p "$proj"
git -C "$proj" init -q
( cd "$proj" && bash "$ROOT/bin/pi-harness" activate work )
grep -q 'profile.env' "$proj/mise.local.toml"
profile_env_reject_secrets "$proj/mise.local.toml"
grep -q 'mise.local.toml' "$proj/.git/info/exclude"

mkdir -p "$TMP/bin"
cat >"$TMP/bin/osv-scanner" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "${OSV_ARGS_FILE:?}"
printf '%s\n' '{"results":[]}'
EOF
chmod +x "$TMP/bin/osv-scanner"
export OSV_ARGS_FILE="$TMP/osv-args"
: >"$OSV_ARGS_FILE"
if ! PATH="$TMP/bin:$PATH" bash "$ROOT/core/osv-scan.sh" work "$ROOT" >"$TMP/osv-work.out"; then
  echo "work osv-scan failed" >&2
  exit 1
fi
grep -q -- '--offline --offline-vulnerabilities' "$OSV_ARGS_FILE"
if grep -q 'download-offline-databases' "$OSV_ARGS_FILE"; then exit 1; fi
: >"$OSV_ARGS_FILE"
if ! PATH="$TMP/bin:$PATH" bash "$ROOT/core/osv-scan.sh" ci "$ROOT" >"$TMP/osv-ci.out"; then
  echo "non-work osv-scan failed" >&2
  exit 1
fi
if grep -q -- '--offline' "$OSV_ARGS_FILE"; then exit 1; fi
unset OSV_ARGS_FILE

# shellcheck disable=SC1091
. "$ROOT/core/setup.sh"
got=$(printf '%s\n' 'typed' | setup_prompt "Label" "fallback")
[ "$got" = "typed" ]
cat >"$TMP/bin/gum" <<'EOF'
#!/bin/sh
exit 9
EOF
chmod +x "$TMP/bin/gum"
got=$(printf '%s\n' 'typed' | PATH="$TMP/bin:$PATH" setup_prompt "Label" "fallback")
[ "$got" = "typed" ]

if command -v osv-scanner >/dev/null 2>&1 && osv-scanner --version 2>/dev/null | grep -q '2.7.1'; then
  bash "$ROOT/core/osv-scan.sh" ci "$ROOT" >"$TMP/live.out"
  grep -E -q 'no known vulnerabilities|below high' "$TMP/live.out"
fi

echo "work restrictions: ok"

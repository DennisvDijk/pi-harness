#!/usr/bin/env bash
# Broken prefix install: missing versions.env, an older pi in front of PATH,
# no shell rc. doctor --fix --yes repairs those and does not print or rewrite a secret.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-fix.XXXXXX")"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
PREFIX="$HOME/.local"
NODE_BIN="$(dirname "$(command -v node)")"
NPM_BIN="$(dirname "$(command -v npm)")"
STUB="$TMP/stub"
mkdir -p "$STUB"
stub() { # name body
  printf '%s\n' "$2" >"$STUB/$1"
  chmod +x "$STUB/$1"
}
stub pi '#!/bin/sh
echo "0.9.0"'
stub gitleaks '#!/bin/sh
echo "8.30.1"'
stub semgrep '#!/bin/sh
echo "1.188.0"'
stub srt '#!/bin/sh
echo "0.0.83"'
stub shellcheck '#!/bin/sh
echo "version: 0.11.0"'
stub rg '#!/bin/sh
echo "ripgrep 14.1.1"'
stub jq '#!/bin/sh
echo "jq-1.8.2"'
export PATH="$STUB:$NODE_BIN:$NPM_BIN:/usr/bin:/bin"
unset HARNESS_SHARE HARNESS_CORE_DIR PI_HARNESS_NIX PI_PROFILE || true

bash "$ROOT/install.sh" --profile work --sandbox srt --prefix "$PREFIX" --no-deps
rm -f "$HOME/.pi/harness/versions.env"
# A stand-in secret in models.json must survive the repair and must not be printed.
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["providers"]["company-litellm"]["apiKey"]="sk-test-secret-keep"; json.dump(d, open(p,"w"))' \
  "$HOME/.pi/profiles/work/agent/models.json"
before=$(sha256sum "$HOME/.pi/profiles/work/agent/models.json" | awk '{print $1}')
test ! -f "$HOME/.bashrc"

bash "$ROOT/bin/pi-harness" doctor --fix --yes >"$TMP/fix.out"
test -f "$HOME/.pi/harness/versions.env"
grep -q 'profiles/work/env.sh' "$HOME/.bashrc"
test "$("$PREFIX/bin/pi" --version | head -n 1)" = "1.8.0"
test "$(sha256sum "$HOME/.pi/profiles/work/agent/models.json" | awk '{print $1}')" = "$before"
if grep -F 'sk-test-secret-keep' "$TMP/fix.out" >/dev/null 2>&1; then
  echo "doctor --fix printed a secret"
  exit 1
fi
# The older pi is still on disk; the prefix one is the pin.
test -x "$STUB/pi"
echo "doctor --fix: ok"

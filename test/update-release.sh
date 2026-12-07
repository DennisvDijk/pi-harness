#!/usr/bin/env bash
# A release install updates by downloading a tarball and checking SHA256SUMS.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ver=$(tr -d '[:space:]' <"$ROOT/VERSION")
ver=${ver#v}
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-relup.XXXXXX")"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
PREFIX="$HOME/.local"
STUB="$TMP/stub"
mkdir -p "$STUB"
write_stub() {
  printf '%s\n' "$2" >"$STUB/$1"
  chmod +x "$STUB/$1"
}
write_stub gitleaks '#!/bin/sh
echo "8.30.1"'
write_stub semgrep '#!/bin/sh
echo "1.188.0"'
write_stub srt '#!/bin/sh
echo "0.0.83"'
write_stub shellcheck '#!/bin/sh
echo "version: 0.11.0"'
write_stub rg '#!/bin/sh
echo "ripgrep 14.1.1"'
PATH="$STUB:$(dirname "$(command -v node)"):$(dirname "$(command -v npm)"):$(dirname "$(command -v git)"):/usr/bin:/bin"
export PATH
bash "$ROOT/core/release-tarball.sh" "$TMP/dist" >/dev/null
mkdir -p "$HOME/.pi/harness"
cat >"$HOME/.pi/harness/installed-by-us.env" <<EOF
INSTALL_SOURCE=release
RELEASE_VERSION=0.0.0
INSTALL_PROFILE=work
INSTALL_SANDBOX=srt
INSTALL_PREFIX=$PREFIX
INSTALL_USE_MISE=0
EOF
PI_HARNESS_RELEASE_DIR="$TMP/dist" bash "$ROOT/bin/pi-harness" update --to "v${ver}" >"$TMP/out"
grep -q 'checksum ok' "$TMP/out"
grep -q 'update: done' "$TMP/out"
grep -q "^HARNESS_VERSION=${ver}$" "$HOME/.pi/harness/installed-by-us.env" || grep -q "^HARNESS_VERSION='${ver}'$" "$HOME/.pi/harness/installed-by-us.env"
grep -q '^INSTALL_SOURCE=release$' "$HOME/.pi/harness/installed-by-us.env" || grep -q "^INSTALL_SOURCE='release'$" "$HOME/.pi/harness/installed-by-us.env"
echo "update from release: ok"

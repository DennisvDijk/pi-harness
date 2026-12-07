#!/usr/bin/env bash
# update refuses a dirty tree and a non-fast-forward, then fast-forwards a clean clone.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-update.XXXXXX")"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export HOME="$TMP/home"
mkdir -p "$HOME"
PREFIX="$HOME/.local"
PATH="$(dirname "$(command -v node)"):$(dirname "$(command -v npm)"):$(dirname "$(command -v git)"):/usr/bin:/bin"
export PATH

# Divergence fixture: a tiny repo, not the shallow CI checkout.
bare="$TMP/bare.git"
git init -q -b main --bare "$bare"
git init -q -b main "$TMP/seed"
git -C "$TMP/seed" commit -q --allow-empty -m base
git -C "$TMP/seed" remote add origin "$bare"
git -C "$TMP/seed" push -q -u origin main
git clone -q "$bare" "$TMP/diverged"
git -C "$TMP/seed" commit -q --allow-empty -m "remote-only"
git -C "$TMP/seed" push -q origin main
git -C "$TMP/diverged" commit -q --allow-empty -m "local-only"
# Point the receipt at this clone without a full harness install.
mkdir -p "$HOME/.pi/harness"
cat >"$HOME/.pi/harness/installed-by-us.env" <<EOF
CLONE_PATH=$TMP/diverged
INSTALL_PROFILE=work
INSTALL_SANDBOX=srt
INSTALL_PREFIX=$PREFIX
INSTALL_USE_MISE=0
EOF
set +e
out=$(bash "$ROOT/bin/pi-harness" update 2>&1)
rc=$?
set -e
[ "$rc" -ne 0 ]
printf '%s\n' "$out" | grep -q 'not a fast-forward'
test ! -x "$PREFIX/bin/pi-harness"

# Clean clone of this tree, with its own remote so a shallow CI checkout is not the upstream.
work_bare="$TMP/work.git"
git init -q -b main --bare "$work_bare"
mkdir -p "$TMP/src"
tar --exclude .git -C "$ROOT" -cf - . | tar -C "$TMP/src" -xf -
git -C "$TMP/src" init -q -b main
git -C "$TMP/src" add -A
git -C "$TMP/src" commit -q -m "harness"
git -C "$TMP/src" remote add origin "$work_bare"
git -C "$TMP/src" push -q -u origin main
git clone -q "$work_bare" "$TMP/clone"
bash "$TMP/clone/install.sh" --profile work --sandbox srt --prefix "$PREFIX" --no-deps
printf '\n' >>"$TMP/clone/README.md"
set +e
out=$(bash "$ROOT/bin/pi-harness" update 2>&1)
rc=$?
set -e
[ "$rc" -ne 0 ]
printf '%s\n' "$out" | grep -q 'uncommitted'
git -C "$TMP/clone" checkout --quiet -- README.md

# Clean fast-forward (already up to date) re-runs install and doctor.
# Keep this from downloading scanners: the recorded install has no --no-deps,
# so stub the tools the fallback would otherwise fetch.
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
export PATH="$STUB:$PATH"
bash "$PREFIX/bin/pi-harness" update >"$TMP/update.out"
grep -q 'update: done' "$TMP/update.out"
grep -q 'doctor:' "$TMP/update.out"
echo "update: ok"

#!/usr/bin/env bash
# Install into a throwaway HOME and prefix, then run doctor from PATH.
# This is the work-Mac layout: ~/.local/bin/pi-harness must not look for
# versions.env in ~/.local, and a different pi already on PATH must not crash doctor.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-prefix.XXXXXX")"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

# Script with no harness files beside it must fail clearly, not with "unbound variable".
mkdir -p "$TMP/fakebin" "$TMP/emptyhome"
cp "$ROOT/bin/pi-harness" "$TMP/fakebin/pi-harness"
chmod +x "$TMP/fakebin/pi-harness"
set +e
miss=$(env -u HARNESS_SHARE -u HARNESS_CORE_DIR -u PI_VERSION HOME="$TMP/emptyhome" "$TMP/fakebin/pi-harness" doctor 2>&1)
rc=$?
set -e
printf '%s\n' "$miss" | grep -q 'unbound variable' && { echo "doctor crashed on an unset variable"; exit 1; }
printf '%s\n' "$miss" | grep -q 'cannot find versions.env' || { echo "missing versions.env was not explained"; printf '%s\n' "$miss"; exit 1; }
[ "$rc" -ne 0 ]

# A pi that is not the pin, ahead of PATH, as on a machine that already had pi.
mkdir -p "$TMP/old/bin"
cat >"$TMP/old/bin/pi" <<'EOF'
#!/bin/sh
echo "0.9.0"
EOF
chmod +x "$TMP/old/bin/pi"

export HOME="$TMP/home"
mkdir -p "$HOME"
# Same layout as a work Mac: prefix is ~/.local, so uninstall is allowed to delete it.
PREFIX="$HOME/.local"
NODE_BIN="$(dirname "$(command -v node)")"
NPM_BIN="$(dirname "$(command -v npm)")"
JUST_DIR="$(dirname "$(command -v just)")"
export PATH="$TMP/old/bin:$NODE_BIN:$NPM_BIN:$JUST_DIR:/usr/bin:/bin"
unset HARNESS_SHARE HARNESS_CORE_DIR PI_VERSION PI_PROFILE PI_CODING_AGENT_DIR PI_PROFILE_FILE || true
for tool in git jq python3; do
  command -v "$tool" >/dev/null
done

just --justfile "$ROOT/justfile" install work sandbox=srt prefix="$PREFIX"
# shellcheck disable=SC1091
source "$HOME/.pi/profiles/work/env.sh"
command -v pi-harness >/dev/null
# The pinned pi in the prefix must win over the 0.9.0 stub.
test "$(pi --version | head -n 1)" = "1.8.0"
test -f "$HOME/.pi/harness/versions.env"

set +e
out=$(pi-harness doctor --security 2>&1)
rc=$?
set -e
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -q 'unbound variable' && { echo "installed doctor crashed"; exit 1; }
[ "$rc" -eq 0 ]
printf '%s\n' "$out" | grep -q 'matches the pin'
printf '%s\n' "$out" | grep -q 'srt is on PATH'
printf '%s\n' "$out" | grep -q 'gitleaks is on PATH'
printf '%s\n' "$out" | grep -q 'semgrep is on PATH'
printf '%s\n' "$out" | grep -q 'shellcheck is on PATH'
printf '%s\n' "$out" | grep -q 'doctor: 0 failed'
# Tools this install added are recorded. A scanner that was already on PATH is not.
grep -q '^DEP_SRT=' "$HOME/.pi/harness/installed-by-us.env"
grep -q '^DEP_GITLEAKS=' "$HOME/.pi/harness/installed-by-us.env"
grep -q '^DEP_SEMGREP=' "$HOME/.pi/harness/installed-by-us.env"
# Node 22.23.5 is already new enough, so install.sh must not replace it.
if grep -q '^DEP_NODE=' "$HOME/.pi/harness/installed-by-us.env"; then
  echo "node was already new enough and should not be recorded"
  exit 1
fi
test -x "$PREFIX/bin/gitleaks"
test -x "$PREFIX/bin/srt"
test -x "$PREFIX/bin/semgrep"
# The binaries have to actually run, not only sit on PATH.
gitleaks version | grep -q '8.30.1'
semgrep --version | grep -q '1.188.0'
jq --version | grep -q '1.8.2'
shellcheck --version | grep -q '0.11.0'
test -x /usr/bin/jq
test -x /usr/bin/shellcheck
# A file the user dropped in the prefix must survive uninstall.
printf '%s\n' keep >"$PREFIX/bin/keep-user-tool"
chmod +x "$PREFIX/bin/keep-user-tool"
(
  cd /tmp
  env -u HARNESS_SHARE -u HARNESS_CORE_DIR -u PI_HARNESS_NIX -u PI_PROFILE \
    HOME="$HOME" PATH="$PATH" \
    "$PREFIX/bin/pi-harness" uninstall --profile work --prefix "$PREFIX" --yes --purge-sessions
)
test ! -e "$PREFIX/bin/gitleaks"
test ! -e "$PREFIX/bin/srt"
test ! -e "$PREFIX/bin/semgrep"
test ! -e "$PREFIX/bin/jq"
test ! -e "$PREFIX/bin/shellcheck"
test ! -e "$PREFIX/opt/semgrep"
test ! -e "$PREFIX/lib/node_modules/@anthropic-ai/sandbox-runtime"
test -x "$PREFIX/bin/keep-user-tool"
# System copies that were already there stay, even if install.sh also put a newer one in the prefix.
test -x /usr/bin/jq
test -x /usr/bin/shellcheck
command -v node >/dev/null
echo "prefix install doctor: ok"

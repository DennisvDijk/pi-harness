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
PREFIX="$TMP/prefix"
NODE_BIN="$(dirname "$(command -v node)")"
NPM_BIN="$(dirname "$(command -v npm)")"
export PATH="$TMP/old/bin:$NODE_BIN:$NPM_BIN:/usr/bin:/bin"
unset HARNESS_SHARE HARNESS_CORE_DIR PI_VERSION PI_PROFILE PI_CODING_AGENT_DIR PI_PROFILE_FILE || true
for tool in git jq python3; do
  command -v "$tool" >/dev/null
done

bash "$ROOT/install.sh" --profile work --sandbox srt --prefix "$PREFIX"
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
if ! command -v srt >/dev/null 2>&1; then
  printf '%s\n' "$out" | grep -q 'srt is not installed'
  printf '%s\n' "$out" | grep -q 'sandbox-runtime@'
fi
echo "prefix install doctor: ok"

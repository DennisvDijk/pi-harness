#!/usr/bin/env bash
# Non-interactive setup. The API key must not land on disk.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-setup.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
SECRET="TEST-KEY-NOT-ON-DISK-9f3a"
URL="https://litellm.example.test/v1"
HOST="gitlab.example.test"

# Without --yes, a non-interactive run must not write.
set +e
out=$(bash "$ROOT/bin/pi-harness" setup work --litellm-url "$URL" --models "company-model" --git-host "$HOST" 2>&1)
rc=$?
set -e
[ "$rc" -ne 0 ]
printf '%s\n' "$out" | grep -q 'terminal'
test ! -e "$HOME/.pi/profiles/work/agent/models.json"

printf '%s\n' "$SECRET" | bash "$ROOT/bin/pi-harness" setup work --yes --key-stdin \
  --litellm-url "$URL" --models "company-model,company-small" --git-host "$HOST" --ca system \
  >"$TMP/setup.out"
grep -q "$URL" "$HOME/.pi/profiles/work/agent/models.json"
grep -q 'company-small' "$HOME/.pi/profiles/work/agent/models.json"
grep -q 'pi-work-litellm' "$HOME/.pi/profiles/work/agent/models.json"
grep -q "$HOST" "$HOME/.pi/profiles/work/profile.json"
grep -q 'NODE_USE_SYSTEM_CA=1' "$HOME/.pi/profiles/work/env.sh"
if grep -R -F "$SECRET" "$HOME/.pi" >/dev/null 2>&1; then
  echo "API key was written under ~/.pi"
  exit 1
fi
if grep -F "$SECRET" "$TMP/setup.out" >/dev/null 2>&1; then
  echo "API key was printed"
  exit 1
fi
grep -q 'diff:' "$TMP/setup.out"
test -d "$HOME/.pi"/backup-setup-*

# Idempotent, and a TLS-disable line is removed.
printf '%s\n' 'export NODE_TLS_REJECT_UNAUTHORIZED=0' >>"$HOME/.pi/profiles/work/env.sh"
printf '%s\n' "$SECRET" | bash "$ROOT/bin/pi-harness" setup work --yes --key-stdin \
  --litellm-url "$URL" --models "company-model,company-small" --git-host "$HOST" --ca system \
  >"$TMP/setup2.out"
grep -q 'unchanged:' "$TMP/setup2.out"
if grep -q 'NODE_TLS_REJECT_UNAUTHORIZED' "$HOME/.pi/profiles/work/env.sh"; then
  echo "TLS verification was left disabled"
  exit 1
fi

# Home profile: inference server, no company key.
bash "$ROOT/bin/pi-harness" setup home --yes \
  --inference-url "http://home-inference:8000/v1" --models "home-model" --sandbox srt \
  >"$TMP/home.out"
grep -q 'http://home-inference:8000/v1' "$HOME/.pi/profiles/home/agent/models.json"
grep -q 'home-model' "$HOME/.pi/profiles/home/agent/models.json"
grep -q '"apiKey": "local"' "$HOME/.pi/profiles/home/agent/models.json"
python3 -c 'import json,sys; p=json.load(open(sys.argv[1])); assert p["sandbox"]=="srt"' \
  "$HOME/.pi/profiles/home/profile.json"
echo "setup: ok"

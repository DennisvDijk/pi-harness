#!/usr/bin/env bash
# Write a gate attestation outside the repo and, when PI_ATTEST_KEY points at an
# SSH private key that is not inside the repo, sign those exact bytes.
#   ssh-keygen -Y sign -f "$PI_ATTEST_KEY" -n pi-harness
# Verify with core/verify-attest.sh. The signed document is not modified after signing.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

INPUT=$(cat)
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
[ -n "$CWD" ] && cd "$CWD"
ROOT=$(repo_root) || { echo "attest: not a git repo" >&2; exit 1; }
cd "$ROOT"
STATE=$(state_dir) || { echo "attest: no state dir outside the repo" >&2; exit 1; }
SHA=$(git rev-parse HEAD)
TREE=$(git rev-parse 'HEAD^{tree}')
HARNESS_HASH=$({ cat "$HERE"/*.sh "$HERE"/*.mjs 2>/dev/null || true; } | git hash-object --stdin)
PI_VER=$(pi --version 2>/dev/null || echo unknown)
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
GATE=$(printf '%s' "$INPUT" | jq -c '.gate // {}')
MODEL=$(printf '%s' "$INPUT" | jq -r '.model // empty')
PROFILE=${PI_PROFILE:-}
BODY=$(jq -n \
  --arg schema "1" \
  --arg commit "$SHA" \
  --arg tree "$TREE" \
  --arg profile "$PROFILE" \
  --arg pi "$PI_VER" \
  --arg harness "$HARNESS_HASH" \
  --argjson gate "$GATE" \
  --arg model "$MODEL" \
  --arg time "$NOW" \
  '{schema:($schema|tonumber),commit:$commit,tree:$tree,profile:$profile,pi:$pi,harness:$harness,gate:$gate,model:$model,time:$time}')
mkdir -p "$STATE/attest"
FILE="$STATE/attest/${SHA}.json"
printf '%s\n' "$BODY" >"$FILE"
KEY=${PI_ATTEST_KEY:-}
SIGNED=0
if [ -n "$KEY" ] && [ -f "$KEY" ]; then
  realkey=$(cd "$(dirname "$KEY")" && pwd -P)/$(basename "$KEY")
  rootreal=$(cd "$ROOT" && pwd -P)
  case "$realkey/" in
    "$rootreal/"*) echo "attest: refusing a signing key inside the repository" >&2; exit 1 ;;
  esac
  ssh-keygen -Y sign -f "$KEY" -n pi-harness <"$FILE" >"$FILE.sig"
  SIGNED=1
fi
if [ "${PI_ATTEST_REQUIRED:-0}" = 1 ] && [ "$SIGNED" != 1 ]; then
  echo "attest: PI_ATTEST_REQUIRED=1 but the document is unsigned. Set PI_ATTEST_KEY to an SSH private key outside the repo." >&2
  exit 1
fi
printf '%s\n' "$FILE"

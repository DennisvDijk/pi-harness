#!/usr/bin/env bash
# Verify a host-signed attestation.
#   verify-attest.sh <attest.json> <ssh-public-key>
# Exit 0 when the signature matches the file bytes. Re-running the gates is the caller's job:
# a signature proves what the host recorded, not that the tree is still that tree.
set -eu
FILE=${1:?attest json}
PUB=${2:?ssh public key}
SIG="${FILE}.sig"
[ -f "$FILE" ] && [ -f "$SIG" ] && [ -f "$PUB" ] || { echo "missing attestation, signature or public key" >&2; exit 1; }
DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
{
  echo "pi-harness namespaces=\"pi-harness\" $(cat "$PUB")"
} >"$DIR/allowed"
ssh-keygen -Y verify -f "$DIR/allowed" -I pi-harness -n pi-harness -s "$SIG" <"$FILE"
echo "ok $(jq -r '.commit' "$FILE")"

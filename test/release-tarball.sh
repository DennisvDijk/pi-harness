#!/usr/bin/env bash
# The release tarball is reproducible and contains install.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ver=$(tr -d '[:space:]' <"$ROOT/VERSION")
ver=${ver#v}
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-tar.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
bash "$ROOT/core/release-tarball.sh" "$TMP/a" >/dev/null
bash "$ROOT/core/release-tarball.sh" "$TMP/b" >/dev/null
h1=$(sha256sum "$TMP/a"/pi-harness-*.tar.gz | awk '{print $1}')
h2=$(sha256sum "$TMP/b"/pi-harness-*.tar.gz | awk '{print $1}')
[ "$h1" = "$h2" ]
tar -tzf "$TMP/a"/pi-harness-*.tar.gz >"$TMP/list"
grep -q "pi-harness-${ver}/install.sh" "$TMP/list"
grep -q "pi-harness-${ver}/VERSION" "$TMP/list"
grep -q "pi-harness-${ver}/mise.lock" "$TMP/list"
grep -q "pi-harness-${ver}/.mise/locks/" "$TMP/list"
grep -q "pi-harness-${ver}/lefthook.yml" "$TMP/list"
grep -q "pi-harness-${ver}/renovate.json" "$TMP/list"
grep -q "pi-harness-${ver}/.github/workflows/renovate.yml" "$TMP/list"
grep -q "pi-harness-${ver}.tar.gz" "$TMP/a/SHA256SUMS"
out=$(bash "$ROOT/bin/pi-harness" --version)
printf '%s\n' "$out" | grep -qx "v${ver}"
echo "release tarball: ok"

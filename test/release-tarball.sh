#!/usr/bin/env bash
# The release tarball is reproducible and contains install.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-tar.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
bash "$ROOT/core/release-tarball.sh" "$TMP/a" >/dev/null
bash "$ROOT/core/release-tarball.sh" "$TMP/b" >/dev/null
h1=$(sha256sum "$TMP/a"/pi-harness-*.tar.gz | awk '{print $1}')
h2=$(sha256sum "$TMP/b"/pi-harness-*.tar.gz | awk '{print $1}')
[ "$h1" = "$h2" ]
tar -tzf "$TMP/a"/pi-harness-*.tar.gz >"$TMP/list"
grep -q 'pi-harness-0.1.0/install.sh' "$TMP/list"
grep -q 'pi-harness-0.1.0/VERSION' "$TMP/list"
grep -q 'pi-harness-0.1.0/mise.lock' "$TMP/list"
grep -q 'pi-harness-0.1.0/.mise/locks/' "$TMP/list"
grep -q 'pi-harness-0.1.0/lefthook.yml' "$TMP/list"
grep -q 'pi-harness-0.1.0/renovate.json' "$TMP/list"
grep -q 'pi-harness-0.1.0/.github/workflows/renovate.yml' "$TMP/list"
grep -q 'pi-harness-0.1.0.tar.gz' "$TMP/a/SHA256SUMS"
out=$(bash "$ROOT/bin/pi-harness" --version)
printf '%s\n' "$out" | grep -qx 'v0.1.0'
echo "release tarball: ok"

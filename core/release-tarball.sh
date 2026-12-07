#!/usr/bin/env bash
# Build a reproducible source tarball of the files install.sh needs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ver=$(tr -d '[:space:]' <"$ROOT/VERSION")
ver=${ver#v}
out="${1:-$ROOT/dist}"
mkdir -p "$out"
name="pi-harness-${ver}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/pi-tar.XXXXXX")
dest="$stage/$name"
mkdir -p "$dest"
paths="
install.sh
VERSION
versions.env
mise.toml
mise.lock
justfile
LICENSE
bin
core
agent
profiles
container
sandbox
harness
project-template
workspace-template
selftest.sh
test
.mise
lefthook.yml
renovate.json
.github/workflows/renovate.yml
"
for rel in $paths; do
  [ -e "$ROOT/$rel" ] || { echo "missing $rel" >&2; exit 1; }
  mkdir -p "$dest/$(dirname "$rel")"
  cp -a "$ROOT/$rel" "$dest/$rel"
done
find "$dest" -name .DS_Store -delete
tarball="$out/${name}.tar.gz"
tar --sort=name --mtime='UTC 2020-01-01' --owner=0 --group=0 --numeric-owner \
  -C "$stage" -czf "$tarball" "$name"
(
  cd "$out"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$(basename "$tarball")" >SHA256SUMS
  else
    shasum -a 256 "$(basename "$tarball")" >SHA256SUMS
  fi
)
rm -rf "$stage"
printf '%s\n' "$tarball"

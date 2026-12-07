#!/usr/bin/env bash
# Bump VERSION and CHANGELOG, commit, and push an annotated tag.
# The GitHub release is created by .github/workflows/release.yml.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ver="${1:-}"
case "$ver" in
  v*) ver=${ver#v} ;;
esac
case "$ver" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "usage: just release 0.1.1" >&2; exit 2 ;;
esac
cd "$ROOT"
if [ -n "$(git status --porcelain)" ]; then
  echo "refusing: working tree is dirty" >&2
  exit 1
fi
tag="v${ver}"
if git rev-parse -q --verify "refs/tags/${tag}" >/dev/null; then
  echo "refusing: $tag already exists" >&2
  exit 1
fi
current=$(tr -d '[:space:]' <VERSION)
current=${current#v}
printf '%s\n' "$ver" >VERSION
if ! grep -q "^## ${ver} " CHANGELOG.md && ! grep -q "^## v${ver} " CHANGELOG.md; then
  today=$(date -u +%Y-%m-%d)
  tmp=$(mktemp)
  {
    printf '%s\n\n' "# Changelog"
    printf '## %s - %s\n\n' "$ver" "$today"
    printf '%s\n\n' "Release ${tag}."
    tail -n +2 CHANGELOG.md
  } >"$tmp"
  mv "$tmp" CHANGELOG.md
fi
if [ "$current" != "$ver" ] || ! git diff --quiet -- VERSION CHANGELOG.md; then
  git add VERSION CHANGELOG.md
  git commit -m "Release ${tag}."
fi
git tag -a "$tag" -m "pi-harness ${tag}"
git push origin HEAD
git push origin "$tag"
echo "tagged ${tag}; the release workflow publishes the tarball"

#!/usr/bin/env bash
# shellcheck disable=SC2034  # variables are used by the scripts that source this file
# Shared helpers for the workspace tools. Sourced, never executed.
# Portable to macOS bash 3.2 and BSD userland.

WS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TODAY="$(date +%Y-%m-%d)"
NOW="$(date '+%Y-%m-%d %H:%M')"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# fm_get <file> <key>: value of a frontmatter key ("" if absent). Frontmatter = first --- block.
fm_get() {
  awk -v k="$2" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    NR > 1 {
      i = index($0, ":"); if (i == 0) next
      key = substr($0, 1, i - 1); val = substr($0, i + 1)
      if (key == k) { sub(/^[ \t]+/, "", val); sub(/[ \t]+$/, "", val); print val; exit }
    }' "$1" 2>/dev/null
}

has_frontmatter() { [ "$(head -n 1 "$1" 2>/dev/null)" = "---" ]; }

# fm_set <file> <key> <value>: replace or add a frontmatter key, in place.
fm_set() {
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/fm.XXXXXX")" || return 1
  awk -v k="$2" -v v="$3" '
    NR == 1 { print; next }
    !done && $0 == "---" { if (!found) print k ": " v; done = 1; print; next }
    !done && index($0, k ":") == 1 { print k ": " v; found = 1; next }
    { print }' "$1" >"$tmp" && mv "$tmp" "$1"
}

slugify() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-60
}

# Secret check on stdin. Returns 0 (true) when the input looks like it contains a secret.
looks_secret() {
  # Both: the prefix regex always (key-shaped strings that gitleaks skips for low entropy) and
  # gitleaks when installed (generic and provider rules). Reads stdin once.
  local input; input="$(cat)"
  printf '%s' "$input" | grep -Eq 'AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|sk-ant-[A-Za-z0-9_-]{20,}|sk-(proj-)?[A-Za-z0-9]{32,}|ghp_[A-Za-z0-9]{36}|glpat-[A-Za-z0-9_-]{20,}|xox[abpr]-[A-Za-z0-9-]{10,}|(password|passwd|secret|token|api[_-]?key)[ "]*[:=][ "]*[^ "$<{][^ "]{11,}' && return 0
  if command -v gitleaks >/dev/null 2>&1; then
    ! printf '%s' "$input" | gitleaks stdin --no-banner --redact --exit-code 1 >/dev/null 2>&1
    return $?
  fi
  return 1
}

# All markdown files in a tree, sorted, excluding INDEX.md and README.md.
md_files() {
  [ -d "$1" ] || return 0
  find "$1" -type f -name '*.md' ! -name INDEX.md ! -name README.md | LC_ALL=C sort
}

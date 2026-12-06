#!/usr/bin/env bash
# Detect changes that make a green test run meaningless ("reward hacking" signals).
#   diff-smells.sh <base>
# Prints findings. Exit 1 = blocking smell, exit 0 = none or warnings only.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

BASE="${1:-$(base_ref)}"
BLOCK=0

# Added lines only, with file names. Untracked files count as fully added.
added_lines() {
  git diff -U0 "$BASE" -- 2>/dev/null | awk '
    /^\+\+\+ b\// { file = substr($0, 7); next }
    /^\+/ && !/^\+\+\+/ { print file ": " substr($0, 2) }'
  git ls-files --others --exclude-standard 2>/dev/null | while IFS= read -r f; do
    [ -f "$f" ] && grep -nH '' "$f" 2>/dev/null | sed 's/^\([^:]*\):[0-9]*:/\1: /'
  done
}

ADDED=$(added_lines)

report() { # <blocking 0|1> <label> <regex>
  local hits
  hits=$(printf '%s\n' "$ADDED" | grep -E "$3" | grep -Ev '(^|/)\.(pi|claude|agents)/|diff-smells' | head -n 20)
  if [ -n "$hits" ]; then
    if [ "$1" = 1 ]; then echo "BLOCK: $2"; BLOCK=1; else echo "WARN:  $2"; fi
    printf '%s\n' "$hits" | sed 's/^/         /'
  fi
}

# Blocking: focused tests silently disable the rest of the suite.
report 1 "focused test (.only / fit / fdescribe) disables the rest of the suite" \
  '(^|[^A-Za-z0-9_])((it|describe|test|context)\.only\(|f(it|describe)\()'
report 1 "hook bypass (--no-verify / SKIP=) added" '(--no-verify|HUSKY=0|SKIP=[a-z])'

# Warnings: legitimate sometimes, never silently.
report 0 "skipped or xfail tests added" \
  '(\.skip\(|(^|[^A-Za-z0-9_])x(it|describe)\(|@pytest\.mark\.(skip|xfail)|pytest\.skip\(|@unittest\.skip|t\.Skip\(|#\[ignore\]|@tag :skip|@Disabled)'
report 0 "lint/type suppression added" \
  '(# *noqa|# *type: *ignore|eslint-disable|@ts-ignore|@ts-expect-error|//nolint|# *nosec|# *nosemgrep|# *pragma: no cover|#\[allow\(|@SuppressWarnings|# *pylint: *disable|credo:disable)'
report 0 "assertion weakened or removed? (assert True / expect(true))" \
  '(assert +True([^A-Za-z0-9_]|$)|expect\(true\)|assert\.ok\(true\)|assertTrue\(True\))'
report 0 "sleep in tests (flakiness)" '(_test\.|test_|\.test\.|\.spec\.).*(time\.sleep\(|setTimeout\(|Thread\.sleep|:timer\.sleep)'
report 0 "TODO/FIXME/HACK added" '(^|[^A-Za-z])(TODO|FIXME|HACK|XXX)([^A-Za-z]|$)'

# Deleted test files.
DELETED_TESTS=$(git diff --name-only --diff-filter=D "$BASE" -- 2>/dev/null \
  | grep -Ei '(^|/)(tests?|__tests__|spec)/|_test\.|\.test\.|\.spec\.|test_[^/]*\.py$' | head -n 20)
if [ -n "$DELETED_TESTS" ]; then
  echo "WARN:  test files deleted"
  printf '%s\n' "$DELETED_TESTS" | sed 's/^/         /'
fi

# Gate or CI configuration touched: the thing that judges the change was changed.
GATE_TOUCH=$(changed_files "$BASE" | grep -E '(^|/)\.(pi|agents|claude)/(gates\.sh|settings\.json|hooks/|extensions/)|\.gitlab-ci\.yml$|^\.github/workflows/|(^|/)(pytest\.ini|tox\.ini|\.coveragerc|jest\.config|vitest\.config|\.eslintrc|eslint\.config|ruff\.toml|\.golangci)' | head -n 20)
if [ -n "$GATE_TOUCH" ]; then
  echo "WARN:  quality gate / CI / test config changed (reviewer must confirm it was not loosened)"
  printf '%s\n' "$GATE_TOUCH" | sed 's/^/         /'
fi

exit "$BLOCK"

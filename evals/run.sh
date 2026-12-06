#!/usr/bin/env bash
# Deterministic harness evals. No model calls. pass^k needs a live model and is not run here.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
CORE="$ROOT/core"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok() { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

seed() {
  local name="$1"
  mkdir -p "$T/$name" && git -C "$T/$name" init -q -b main
  git -C "$T/$name" config user.email t@t && git -C "$T/$name" config user.name t
  echo init >"$T/$name/README.md"
  git -C "$T/$name" add . && git -C "$T/$name" commit -qm init
  git -C "$T/$name" checkout -qb feature/seed
}

seed only
mkdir -p "$T/only/tests"
printf 'it.only("x", () => {})\n' >"$T/only/tests/a.test.js"
( cd "$T/only" && "$CORE/diff-smells.sh" main >/dev/null ) && bad "seeded .only was not blocking" || ok "seeded .only is blocking"

seed secret
printf 'API_KEY = "%s"\n' "AKIA$(printf 'Q%.0s' $(seq 1 16))" >"$T/secret/config.py"
OUT=$(jq -n --arg f "$T/secret/config.py" --arg cwd "$T/secret" '{tool_name:"Write",tool_input:{file_path:$f},cwd:$cwd}' | "$CORE/post-edit.sh")
printf '%s' "$OUT" | grep -q block && ok "seeded AWS-shaped key is blocked at post-edit" || bad "seeded secret"

say_skip() { printf 'skip  %s\n' "$1"; }
say_skip "pass^k (needs a model endpoint and three trials; not run in CI)"
[ "$fail" = 0 ]
echo "evals: done"

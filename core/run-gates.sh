#!/usr/bin/env bash
# Deterministic quality gates for the current repository.
#
#   run-gates.sh fast    # Stop hook: format/lint/typecheck/tests for what changed
#   run-gates.sh full    # /merge-ready: fast + secrets + SAST + diff smells, missing scanners fail
#   run-gates.sh --defaults <mode>   # skip the project override (used by .pi/gates.sh)
#
# Principle: only run tools the project itself declares (config files, scripts),
# so the gate never invents style rules the repo doesn't follow.
# A repo takes control with an executable .pi/gates.sh (or .agents/ / .claude/gates.sh).
#
# Exit 0 = all gates passed (or nothing to gate). Exit 1 = at least one FAIL.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

USE_PROJECT=1
if [ "${1:-}" = "--defaults" ]; then USE_PROJECT=0; shift; fi
MODE="${1:-fast}"
case "$MODE" in fast|full) ;; *) echo "usage: run-gates.sh [--defaults] fast|full" >&2; exit 2 ;; esac

ROOT=$(repo_root) || { echo "Not a git repository: no gates to run."; exit 0; }
cd "$ROOT" || exit 1

if [ "$USE_PROJECT" = 1 ] && G=$(project_gates); then
  exec "$G" "$MODE"
fi

BASE=$(base_ref)
CHANGED=$(changed_files "$BASE")
if [ -z "$CHANGED" ]; then
  echo "No changes vs base ${BASE:0:12}: nothing to gate."
  exit 0
fi

# Sandboxes may point TMPDIR at a directory that does not exist yet.
[ -n "${TMPDIR:-}" ] && mkdir -p "$TMPDIR" 2>/dev/null
LOG_DIR=$(mktemp -d "${TMPDIR:-/tmp}/gates.XXXXXX" 2>/dev/null || mktemp -d /tmp/gates.XXXXXX 2>/dev/null) \
  || { echo "RESULT: FAIL (cannot create a temp directory for gate logs)"; exit 1; }
trap 'rm -rf "$LOG_DIR"' EXIT
SUMMARY=""
FAILS=0
WARNS=0
FAILED_LOGS=""

has_changed() { printf '%s\n' "$CHANGED" | grep -Eq "$1"; }
changed_matching() { changed_existing_files "$BASE" | grep -E "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

# check <name> <shell command>
check() {
  local name="$1" cmd="$2" log rc
  log="$LOG_DIR/$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '_').log"
  if bash -c "$cmd" >"$log" 2>&1; then
    SUMMARY="${SUMMARY}PASS  ${name}"$'\n'
  else
    rc=$?
    FAILS=$((FAILS + 1))
    SUMMARY="${SUMMARY}FAIL  ${name}  (exit ${rc})  \$ ${cmd}"$'\n'
    FAILED_LOGS="${FAILED_LOGS}${log}|${name}"$'\n'
  fi
}
skip() { SUMMARY="${SUMMARY}SKIP  $1  ($2)"$'\n'; }
warn() { WARNS=$((WARNS + 1)); SUMMARY="${SUMMARY}WARN  $1"$'\n'; }
# In full mode a gate we cannot run means we cannot vouch for the change.
missing() {
  if [ "$MODE" = full ] && [ "${GATES_ALLOW_MISSING_TOOLS:-0}" != 1 ]; then
    FAILS=$((FAILS + 1)); SUMMARY="${SUMMARY}FAIL  $1  (cannot verify: $2)"$'\n'
  else
    skip "$1" "$2"
  fi
}

ONLY_DOCS=1
if printf '%s\n' "$CHANGED" | grep -Evq '\.(md|mdx|txt|rst|adoc)$|^docs/|(^|/)LICENSE|(^|/)CHANGELOG'; then ONLY_DOCS=0; fi

# ---------------------------------------------------------------- Python
if [ "$ONLY_DOCS" = 0 ] && { [ -f pyproject.toml ] || [ -f setup.py ] || [ -f setup.cfg ] || ls requirements*.txt >/dev/null 2>&1; } \
   && has_changed '\.py$|pyproject\.toml$|requirements.*\.txt$|uv\.lock$|setup\.(py|cfg)$'; then
  PY=""
  if [ -f uv.lock ] && have uv; then PY="uv run --frozen"; fi
  pyproj() { [ -f pyproject.toml ] && grep -Eq "$1" pyproject.toml; }
  # Resolve a tool: through uv when the project is uv-managed, else from PATH.
  pytool() {
    if [ -n "$PY" ]; then printf '%s %s' "$PY" "$1"
    elif have "$1"; then printf '%s' "$1"
    elif [ -x ".venv/bin/$1" ]; then printf '%s' ".venv/bin/$1"
    fi
  }
  PYTHON=python3
  [ -x .venv/bin/python ] && PYTHON=.venv/bin/python
  [ -n "$PY" ] && PYTHON="$PY python"
  PYFILES=$(changed_matching '\.py$' | tr '\n' ' ')
  if [ -n "$PYFILES" ]; then
    check "python: syntax" "python3 -m py_compile $PYFILES"
  fi
  if [ -f ruff.toml ] || [ -f .ruff.toml ] || pyproj '^\[tool\.ruff'; then
    RUFF=$(pytool ruff)
    if [ -n "$RUFF" ]; then
      check "python: ruff lint" "$RUFF check ."
      check "python: ruff format" "$RUFF format --check ."
    else missing "python: ruff" "ruff configured but not installed"; fi
  fi
  if [ -n "$PYFILES" ] && { [ -f mypy.ini ] || [ -f .mypy.ini ] || pyproj '^\[tool\.mypy' || { [ -f setup.cfg ] && grep -q '^\[mypy' setup.cfg; }; }; then
    MYPY=$(pytool mypy)
    if [ -n "$MYPY" ]; then check "python: mypy (changed files)" "$MYPY $PYFILES"
    else missing "python: mypy" "mypy configured but not installed"; fi
  fi
  if [ -f pyrightconfig.json ] || pyproj '^\[tool\.pyright'; then
    PYRIGHT=$(pytool pyright)
    if [ -n "$PYRIGHT" ]; then check "python: pyright" "$PYRIGHT"
    else missing "python: pyright" "pyright configured but not installed"; fi
  fi
  if [ -f pytest.ini ] || [ -f conftest.py ] || [ -d tests ] || pyproj '^\[tool\.pytest'; then
    if [ "$MODE" = fast ] && [ "${GATES_SKIP_TESTS_FAST:-0}" = 1 ]; then skip "python: pytest" "GATES_SKIP_TESTS_FAST=1"
    elif [ "$MODE" = fast ]; then check "python: pytest" "$PYTHON -m pytest -q -x --no-header -p no:cacheprovider"
    else check "python: pytest" "$PYTHON -m pytest -q --no-header -p no:cacheprovider"; fi
  fi
fi

# ---------------------------------------------------------------- Node / TypeScript
if [ "$ONLY_DOCS" = 0 ] && [ -f package.json ] && has_changed '\.(js|jsx|ts|tsx|mjs|cjs|mts|cts|vue|svelte|astro)$|package\.json$|(pnpm-lock\.yaml|package-lock\.json|yarn\.lock|bun\.lockb?)$|tsconfig.*\.json$'; then
  PM=npm
  [ -f pnpm-lock.yaml ] && PM=pnpm
  [ -f yarn.lock ] && PM=yarn
  { [ -f bun.lockb ] || [ -f bun.lock ]; } && PM=bun
  script_exists() { jq -e --arg s "$1" '.scripts[$s] // empty' package.json >/dev/null 2>&1; }
  if [ ! -d node_modules ]; then
    missing "node: lint/typecheck/test" "node_modules missing, run '$PM install' first"
  else
    for s in lint typecheck type-check check-types; do
      script_exists "$s" && check "node: $PM run $s" "$PM run --silent $s"
    done
    if ! script_exists typecheck && ! script_exists type-check && ! script_exists check-types \
       && [ -f tsconfig.json ] && [ -x node_modules/.bin/tsc ]; then
      check "node: tsc --noEmit" "node_modules/.bin/tsc --noEmit -p ."
    fi
    if script_exists test && ! jq -r '.scripts.test' package.json | grep -q 'no test specified'; then
      if [ "$MODE" = fast ] && [ "${GATES_SKIP_TESTS_FAST:-0}" = 1 ]; then skip "node: test" "GATES_SKIP_TESTS_FAST=1"
      else check "node: $PM test" "CI=1 $PM test"; fi
    fi
  fi
fi

# ---------------------------------------------------------------- Go
if [ "$ONLY_DOCS" = 0 ] && [ -f go.mod ] && has_changed '\.go$|go\.(mod|sum)$'; then
  if have go; then
    GOFILES=$(changed_matching '\.go$' | tr '\n' ' ')
    [ -n "$GOFILES" ] && check "go: gofmt" "test -z \"\$(gofmt -l $GOFILES)\" || { gofmt -l $GOFILES; exit 1; }"
    check "go: vet" "go vet ./..."
    if [ "$MODE" = fast ]; then check "go: test -short" "go test -short ./..."
    else check "go: test -race" "go test -race ./... || go test ./..."; fi
  else missing "go: vet/test" "go not installed"; fi
fi

# ---------------------------------------------------------------- Rust
if [ "$ONLY_DOCS" = 0 ] && [ -f Cargo.toml ] && has_changed '\.rs$|Cargo\.(toml|lock)$'; then
  if have cargo; then
    check "rust: fmt" "cargo fmt --all -- --check"
    [ "$MODE" = full ] && check "rust: clippy" "cargo clippy --all-targets -- -D warnings"
    check "rust: test" "cargo test --quiet"
  else missing "rust: fmt/test" "cargo not installed"; fi
fi

# ---------------------------------------------------------------- Elixir
if [ "$ONLY_DOCS" = 0 ] && [ -f mix.exs ] && has_changed '\.(ex|exs|heex)$|mix\.(exs|lock)$'; then
  if have mix; then
    check "elixir: format" "mix format --check-formatted"
    check "elixir: compile (warnings as errors)" "mix compile --warnings-as-errors"
    [ "$MODE" = full ] && grep -q ':credo' mix.exs && check "elixir: credo" "mix credo --strict"
    check "elixir: test" "mix test"
  else missing "elixir: format/compile/test" "mix not installed"; fi
fi

# ---------------------------------------------------------------- Terraform / OpenTofu
if [ "$ONLY_DOCS" = 0 ] && has_changed '\.tf$|\.tfvars$'; then
  TF=""
  have terraform && TF=terraform
  [ -z "$TF" ] && have tofu && TF=tofu
  if [ -n "$TF" ]; then
    TFDIRS=$(changed_matching '\.tf$' | xargs -n1 dirname 2>/dev/null | sort -u | tr '\n' ' ')
    [ -n "$TFDIRS" ] && check "terraform: fmt" "for d in $TFDIRS; do $TF fmt -check -diff \"\$d\" || exit 1; done"
    if [ "$MODE" = full ] && [ -n "$TFDIRS" ]; then
      if have tflint; then check "terraform: tflint" "for d in $TFDIRS; do tflint --chdir=\"\$d\" || exit 1; done"
      else skip "terraform: tflint" "tflint not installed"; fi
    fi
  else missing "terraform: fmt" "terraform/tofu not installed"; fi
fi

# ---------------------------------------------------------------- Helm
if [ "$ONLY_DOCS" = 0 ]; then
  CHARTS=""
  for f in $(changed_existing_files "$BASE"); do
    d=$(dirname "$f")
    while [ "$d" != "." ] && [ "$d" != "/" ]; do
      if [ -f "$d/Chart.yaml" ]; then CHARTS="$CHARTS $d"; break; fi
      d=$(dirname "$d")
    done
  done
  CHARTS=$(printf '%s\n' $CHARTS | sort -u | tr '\n' ' ')
  if [ -n "${CHARTS// /}" ]; then
    if have helm; then check "helm: lint" "for c in $CHARTS; do helm lint \"\$c\" || exit 1; done"
    else missing "helm: lint" "helm not installed"; fi
  fi
fi

# ---------------------------------------------------------------- Shell
SHFILES=$(changed_matching '\.(sh|bash)$' | tr '\n' ' ')
if [ -n "$SHFILES" ]; then
  if have shellcheck; then check "shell: shellcheck" "shellcheck -S warning $SHFILES"
  else missing "shell: shellcheck" "shellcheck not installed"; fi
fi

# ---------------------------------------------------------------- Full mode: security + smells
if [ "$MODE" = full ]; then
  # Secrets in the change set (committed diff + uncommitted + untracked files).
  if have gitleaks; then
    check "secrets: gitleaks (diff + untracked)" \
      "{ git diff '$BASE' --; git ls-files --others --exclude-standard -z | xargs -0 cat 2>/dev/null; } | gitleaks stdin --no-banner --redact --exit-code 1"
  else
    missing "secrets: gitleaks" "gitleaks not installed (brew install gitleaks)"
  fi

  # SAST on changed source files only. Override rules with SEMGREP_CONFIG (e.g. your org ruleset).
  SASTFILES=$(changed_matching '\.(py|js|jsx|ts|tsx|go|rb|java|kt|ex|exs|rs|php|cs|tf|yaml|yml|sh)$|Dockerfile' | tr '\n' ' ')
  if [ -n "$SASTFILES" ]; then
    if have semgrep; then
      check "sast: semgrep (${SEMGREP_CONFIG:-p/default})" \
        "semgrep scan --config '${SEMGREP_CONFIG:-p/default}' --error --metrics=off --quiet --disable-version-check $SASTFILES"
    else
      missing "sast: semgrep" "semgrep not installed (brew install semgrep)"
    fi
  fi

  if [ -n "$(changed_matching '(^|/)Dockerfile[^/]*$')" ]; then
    if have hadolint; then check "docker: hadolint" "hadolint $(changed_matching '(^|/)Dockerfile[^/]*$' | tr '\n' ' ')"
    else skip "docker: hadolint" "hadolint not installed"; fi
  fi

  # Diff smells: things that make a green gate meaningless.
  SMELLS=$("$HERE/diff-smells.sh" "$BASE")
  SMELL_RC=$?
  if [ "$SMELL_RC" = 1 ]; then
    FAILS=$((FAILS + 1))
    SUMMARY="${SUMMARY}FAIL  diff smells (blocking)"$'\n'
    printf '%s\n' "$SMELLS" >"$LOG_DIR/smells.log"
    FAILED_LOGS="${FAILED_LOGS}$LOG_DIR/smells.log|diff smells"$'\n'
  elif [ -n "$SMELLS" ]; then
    warn "diff smells need a justification in the evidence report:"
    SUMMARY="${SUMMARY}$(printf '%s\n' "$SMELLS" | sed 's/^/        /')"$'\n'
  fi

  # Code changed but no test changed: not a failure, but the reviewer must account for it.
  if printf '%s\n' "$CHANGED" | grep -Eq '\.(py|js|jsx|ts|tsx|go|rs|ex|exs|java|kt|rb)$' \
     && ! printf '%s\n' "$CHANGED" | grep -Eiq '(^|/)(tests?|__tests__|spec)/|_test\.|\.test\.|\.spec\.|test_[^/]*\.py$|_spec\.'; then
    warn "source changed but no test file changed: explain why existing tests cover it"
  fi

  # Diff-scoped mutation testing. Opt-in per repo via an executable .pi/mutation.sh
  # (see core/mutation.example.sh). PI_MUTATION=required makes a missing hook a failure.
  if [ -x .pi/mutation.sh ]; then
    check "mutation" "./.pi/mutation.sh"
  elif [ "${PI_MUTATION:-}" = required ]; then
    missing "mutation" "PI_MUTATION=required but .pi/mutation.sh is not executable"
  else
    skip "mutation" "no .pi/mutation.sh (set PI_MUTATION=required to enforce)"
  fi
fi

if [ "$ONLY_DOCS" = 1 ]; then
  skip "code checks" "only docs changed"
fi

# ---------------------------------------------------------------- Report
CHECKS_RUN=$(printf '%s' "$SUMMARY" | grep -c '^\(PASS\|FAIL\)')
echo "Quality gates ($MODE) vs base ${BASE:0:12}: $(printf '%s\n' "$CHANGED" | grep -c .) changed file(s)"
printf '%s' "$SUMMARY"

if [ "$FAILS" -gt 0 ]; then
  printf '%s' "$FAILED_LOGS" | while IFS='|' read -r log name; do
    [ -n "$log" ] || continue
    echo
    echo "----- $name (last 60 lines) -----"
    tail -n 60 "$log"
  done
  echo
  echo "RESULT: FAIL ($FAILS failing, $WARNS warning)"
  exit 1
fi

if [ "$CHECKS_RUN" = 0 ] && [ "$ONLY_DOCS" = 0 ]; then
  echo
  echo "NOTE: no checks were detected for this repo. Add an executable .pi/gates.sh"
  echo "      (template: ~/.pi/harness/project-template/.pi/gates.sh) so 'done' means something."
fi
echo "RESULT: PASS ($WARNS warning)"
exit 0

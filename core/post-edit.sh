#!/usr/bin/env bash
# PostToolUse(Edit|Write|NotebookEdit): format with the project's own formatter, then scan
# the written file for secrets. A secret finding is sent back to Claude as a block so it
# removes the value immediately (before it can reach a commit).
#
# Formatting rule: only formatters the project declares (config file or devDependency),
# plus the language-standard ones (gofmt, terraform fmt, mix format, rustfmt via cargo).

set -u
INPUT=$(cat)
FILE=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')
[ -z "$FILE" ] || [ ! -f "$FILE" ] && exit 0

CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
if [ -n "$CWD" ]; then cd "$CWD" 2>/dev/null || true; fi
ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
have() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------- format (best effort, silent)
# POST_EDIT_FORMAT=0 skips formatters (they can execute project code/plugins).
[ "${POST_EDIT_FORMAT:-1}" = 1 ] && case "$FILE" in
  *.py)
    if [ -f "$ROOT/ruff.toml" ] || [ -f "$ROOT/.ruff.toml" ] || grep -qs '^\[tool\.ruff' "$ROOT/pyproject.toml"; then
      if [ -f "$ROOT/uv.lock" ] && have uv; then (cd "$ROOT" && uv run --frozen ruff format -q "$FILE") >/dev/null 2>&1
      elif have ruff; then ruff format -q "$FILE" >/dev/null 2>&1; fi
    elif grep -qs '^\[tool\.black' "$ROOT/pyproject.toml" && have black; then black -q "$FILE" >/dev/null 2>&1
    fi ;;
  *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.json|*.css|*.scss|*.md|*.yaml|*.yml|*.vue|*.svelte|*.html)
    if [ -x "$ROOT/node_modules/.bin/prettier" ] && ls "$ROOT"/.prettierrc* "$ROOT"/prettier.config.* >/dev/null 2>&1; then
      "$ROOT/node_modules/.bin/prettier" --write --log-level silent "$FILE" >/dev/null 2>&1
    elif [ -x "$ROOT/node_modules/.bin/biome" ] && [ -f "$ROOT/biome.json" ]; then
      "$ROOT/node_modules/.bin/biome" format --write "$FILE" >/dev/null 2>&1
    fi ;;
  *.go)   have gofmt && gofmt -w "$FILE" >/dev/null 2>&1 ;;
  *.rs)   have rustfmt && rustfmt --edition 2021 "$FILE" >/dev/null 2>&1 ;;
  *.tf|*.tfvars)
    if have terraform; then terraform fmt "$FILE" >/dev/null 2>&1; elif have tofu; then tofu fmt "$FILE" >/dev/null 2>&1; fi ;;
  *.ex|*.exs|*.heex)
    [ -f "$ROOT/mix.exs" ] && have mix && (cd "$ROOT" && mix format "$FILE") >/dev/null 2>&1 ;;
esac

# ---------------------------------------------------------------- secret scan
case "$FILE" in
  *.env.example|*.env.sample|*.env.template|*/testdata/*|*/fixtures/*) exit 0 ;;
esac

# Both scanners: the prefix regex always (cheap, catches key-shaped strings gitleaks skips for low
# entropy), gitleaks when installed (generic and provider-specific rules).
FINDING=$(grep -nE 'AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|sk-ant-[A-Za-z0-9_-]{20,}|sk-(proj-)?[A-Za-z0-9]{32,}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|glpat-[A-Za-z0-9_-]{20,}|xox[abpr]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}' "$FILE" \
  | sed -E 's/(.{0,40}).*/\1…(redacted)/' | head -n 5)
if have gitleaks; then
  if ! OUT=$(gitleaks stdin --no-banner --redact --exit-code 1 <"$FILE" 2>&1); then
    GL=$(printf '%s\n' "$OUT" | grep -E 'RuleID|Secret|Line' | head -n 12)
    FINDING="${FINDING:+$FINDING
}${GL:-gitleaks reported a secret}"
  fi
fi

if [ -n "$FINDING" ]; then
  jq -n --arg f "$FILE" --arg d "$FINDING" '{
    decision: "block",
    reason: ("Possible secret written to " + $f + ". Remove it now: read it from an environment variable or secret manager instead (and never commit it). If this is a deliberate fake test value, move it under testdata/ or fixtures/.\n" + $d)
  }'
fi
exit 0

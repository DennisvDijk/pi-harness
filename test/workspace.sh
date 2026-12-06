#!/usr/bin/env bash
# Tests for the workspace tools (memory, tasks, index, lint, search, skill promotion).
#   bash test/workspace.sh [workspace-template dir]
set -u
TPL="$(cd "${1:-$(dirname "$0")/../workspace-template}" && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/ws-test.XXXXXX")
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2" | head -n 6; }
expect() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3" "expected $1, got $2 ${4:-}"; fi; }

cp -R "$TPL" "$T/ws"
cd "$T/ws" || exit 1
git init -q -b main && git config user.email t@t && git config user.name t && git add -A && git commit -qm template

# ---- memory
OUT=$(echo "Pi is the execution harness; Claude Code is out (not open source)." | tools/memory/remember decision "Use Pi as execution harness" --source "conversation 2026-12-02" --tags harness,pi 2>&1); RC=$?
expect 0 "$RC" "remember: records a decision" "$OUT"
F="$OUT"
expect verified "$(. tools/lib.sh; fm_get "$F" status)" "remember: status defaults to verified"
grep -q "Use Pi as execution harness" memory/INDEX.md && ok "remember: index regenerated" || bad "remember: index not regenerated"
OUT=$(echo "dup" | tools/memory/remember decision "Pi execution harness choice" --source x 2>&1); RC=$?
expect 1 "$RC" "remember: likely duplicate refused" "$OUT"
OUT=$(echo "x" | tools/memory/remember lesson "No source given" 2>&1); RC=$?
expect 1 "$RC" "remember: missing source refused" "$OUT"
OUT=$(echo "key AKIA$(printf 'Q%.0s' $(seq 1 16))" | tools/memory/remember lesson "AWS access" --source x 2>&1); RC=$?
expect 1 "$RC" "remember: secret refused" "$OUT"
NEW=$(echo "Pi stays, pinned to N-1." | tools/memory/remember decision "Pin Pi to N-1" --source "conversation 2026-12-06" --supersedes "$F" 2>&1); RC=$?
expect 0 "$RC" "remember: supersede creates the new entry" "$NEW"
expect superseded "$(. tools/lib.sh; fm_get "$F" status)" "remember: old entry marked superseded"

# ---- search
tools/search/kb "execution harness" | grep -q "$(basename "$F")" && bad "kb: superseded entry should be hidden" || ok "kb: superseded entries skipped"
tools/search/kb --all-status "execution harness" | grep -q "$(basename "$F")" && ok "kb: --all-status shows history" || bad "kb: --all-status"
tools/search/kb --type decision --files "N-1" | grep -q "pin-pi-to-n-1" && ok "kb: type filter + file names" || bad "kb: type filter"

# ---- ranked search (phase 2: FTS5) and hybrid (phase 3: embeddings)
if command -v python3 >/dev/null && python3 -c 'import sqlite3; sqlite3.connect(":memory:").execute("create virtual table t using fts5(x)")' 2>/dev/null; then
  echo "LiteLLM prompt caching needs stable system prompt prefixes." | tools/memory/remember lesson "Prompt cache needs stable prefixes" --source "conversation 2026-12-06" --tags litellm >/dev/null
  echo "The gateway logs prompt cache statistics per model." | tools/memory/remember lesson "Gateway exposes model statistics" --source "conversation 2026-12-06" >/dev/null
  OUT=$(tools/search/fts caching prefixes 2>&1)
  printf '%s' "$OUT" | sed -n 2p | grep -q "prompt-cache-needs-stable-prefixes" && ok "fts: best match ranked first (stemming: caching → cache)" || bad "fts: ranking" "$OUT"
  tools/search/fts "execution harness" | grep -q "$(basename "$F")" && bad "fts: superseded entry should be hidden" || ok "fts: superseded entries skipped"
  tools/search/fts --all-status "execution harness" | grep -q "$(basename "$F")" && ok "fts: --all-status shows history" || bad "fts: --all-status"
  OUT=$(tools/search/fts --type decision pinned); printf '%s' "$OUT" | grep -q "pin-pi-to-n-1" && ! printf '%s' "$OUT" | grep -q "lessons/" && ok "fts: type filter" || bad "fts: type filter" "$OUT"
  L=$(ls memory/lessons/*gateway-exposes*.md); printf '\nAlso tracks quokka throughput.\n' >>"$L"
  tools/search/fts quokka | grep -q "gateway-exposes" && ok "fts: edits are indexed before the next query" || bad "fts: incremental update"
  rm "$L"; tools/search/fts quokka >/dev/null 2>&1; RC=$?
  expect 1 "$RC" "fts: deleted files drop out of the index"
  OUT=$(tools/search/fts --raw 'cache AND (' 2>&1); RC=$?
  [ "$RC" != 0 ] && printf '%s' "$OUT" | grep -q "invalid query" && ok "fts: invalid FTS5 syntax gives a clear error" || bad "fts: invalid query" "$OUT"
  OUT=$(env -u SEARCH_EMBED_URL tools/search/fts --hybrid caching 2>&1); RC=$?
  expect 0 "$RC" "fts: --hybrid without embeddings falls back to full-text" "$OUT"
  printf '%s' "$OUT" | grep -q "hybrid unavailable" && ok "fts: fallback is announced" || bad "fts: fallback note" "$OUT"
  OUT=$(SEARCH_EMBED_URL=hash:// tools/search/fts embed 2>&1)
  printf '%s' "$OUT" | grep -qE "embedded [1-9][0-9]* chunk" && ok "fts embed: chunks embedded" || bad "fts embed" "$OUT"
  OUT=$(SEARCH_EMBED_URL=hash:// tools/search/fts embed 2>&1)
  printf '%s' "$OUT" | grep -q "embedded 0 chunk" && ok "fts embed: unchanged chunks are not re-embedded" || bad "fts embed incremental" "$OUT"
  OUT=$(SEARCH_EMBED_URL=hash:// tools/search/fts --hybrid stable system prompt prefixes 2>&1)
  printf '%s' "$OUT" | grep -q "hybrid" && printf '%s' "$OUT" | grep -q "fts+vec" && ok "fts --hybrid: full-text and vector hits fused" || bad "fts hybrid" "$OUT"
  OUT=$(SEARCH_EMBED_URL=hash:// tools/search/fts status 2>&1)
  printf '%s' "$OUT" | grep -qE "embeddings \(hash-256\): ([0-9]+)/\1 chunks" && ok "fts status: full embedding coverage reported" || bad "fts status" "$OUT"
  [ -z "$(git status --porcelain .pi/index)" ] && ok "fts: index is never committed (.gitignore)" || bad "fts: index shows up in git" "$(git status --porcelain .pi/index)"
  tools/lint >/dev/null 2>&1 || tools/index >/dev/null
else
  printf 'skip  fts tests (python3 with SQLite FTS5 not available)\n'
fi

# ---- tasks
TF=$(tools/task new "Write the migration report")
expect "tasks/backlog" "$(dirname "$TF")" "task new: lands in backlog"
ID=$(. tools/lib.sh; fm_get "$TF" id)
AF=$(tools/task start "$ID"); expect "tasks/active" "$(dirname "$AF")" "task start: moves to active"
tools/task checkpoint "$ID" "outline written" >/dev/null && grep -q "outline written" "$AF" && ok "task checkpoint: appended" || bad "task checkpoint"
OUT=$(tools/task "done" "$ID" --verification "report reviewed" 2>&1); RC=$?
expect 1 "$RC" "task done: refused with open acceptance boxes" "$OUT"
sed -i.bak 's/^- \[ \] <observable criterion, with how it is checked>/- [x] report exists in artifacts\/reports/' "$AF" && rm -f "$AF.bak"
OUT=$(tools/task "done" "$ID" 2>&1); RC=$?
expect 1 "$RC" "task done: refused without evidence" "$OUT"
CF=$(tools/task "done" "$ID" --verification "ls artifacts/reports → report.md"); RC=$?
expect 0 "$RC" "task done: completes with evidence"
expect "tasks/completed" "$(dirname "$CF")" "task done: moved to completed"
tools/task list | grep -q "completed  $ID" && ok "task list" || bad "task list" "$(tools/task list)"

# ---- lint
OUT=$(tools/lint 2>&1); RC=$?
expect 0 "$RC" "lint: clean workspace passes" "$OUT"
printf -- '---\ntype: system\ntitle: LiteLLM\n---\nfacts\n' >knowledge/systems/litellm.md
OUT=$(tools/lint 2>&1); RC=$?
expect 1 "$RC" "lint: knowledge without provenance fails"
printf '%s' "$OUT" | grep -q "missing 'source'" && ok "lint: names the missing field" || bad "lint: message" "$OUT"
printf -- '---\ntype: system\ntitle: LiteLLM\nupdated: 2026-12-06\nsource: https://docs.litellm.ai\nstatus: verified\n---\nfacts\n' >knowledge/systems/litellm.md
OUT=$(tools/lint 2>&1); RC=$?
printf '%s' "$OUT" | grep -q "INDEX.md is stale" && ok "lint: stale index detected" || bad "lint: stale index" "$OUT"
tools/index; OUT=$(tools/lint 2>&1); RC=$?
expect 0 "$RC" "lint: passes after tools/index" "$OUT"
mv "$CF" tasks/active/ && OUT=$(tools/lint 2>&1); RC=$?
expect 1 "$RC" "lint: task status/folder mismatch fails"; mv "tasks/active/$(basename "$CF")" tasks/completed/
printf -- '---\ntitle: R\ndate: 2026-12-06\n---\nclaims\n' >artifacts/research/r.md
OUT=$(tools/lint 2>&1); RC=$?
expect 1 "$RC" "lint: research without sources fails"; rm artifacts/research/r.md
printf 'token: %s\n' "glpat-$(printf 'x%.0s' $(seq 1 24))" >>"$CF"
OUT=$(tools/lint 2>&1); RC=$?
printf '%s' "$OUT" | grep -q "possible secrets" && ok "lint: secret in a task file detected" || bad "lint: secret" "$OUT"
git checkout -q -- . 2>/dev/null; sed -i.bak '/^token: glpat/d' "$CF" && rm -f "$CF.bak"

# ---- gate integration (project gates.sh runs lint)
if [ -n "${HARNESS_CORE_DIR:-}" ]; then
  git add -A && git commit -qm work && git checkout -qb feature/x
  printf -- '---\ntype: lesson\ntitle: bad\n---\nx\n' >memory/lessons/bad.md
  OUT=$(.pi/gates.sh fast 2>&1); RC=$?
  expect 1 "$RC" "gates.sh: broken memory entry blocks the run" "$OUT"
  rm memory/lessons/bad.md
fi

# ---- skill promotion
mkdir -p skills-proposed/runbook-writing
printf -- '---\nname: runbook-writing\ndescription: Write operational runbooks.\n---\nSteps.\n' >skills-proposed/runbook-writing/SKILL.md
OUT=$(tools/skill-promote runbook-writing --yes 2>&1); RC=$?
expect 0 "$RC" "skill-promote: valid draft promoted" "$OUT"
[ -f .pi/skills/runbook-writing/SKILL.md ] && [ ! -d skills-proposed/runbook-writing ] && ok "skill-promote: moved into .pi/skills" || bad "skill-promote: files"
mkdir -p skills-proposed/bad && printf -- '---\nname: other\ndescription: x\n---\n' >skills-proposed/bad/SKILL.md
OUT=$(tools/skill-promote bad --yes 2>&1); RC=$?
expect 1 "$RC" "skill-promote: name mismatch refused" "$OUT"

echo
echo "workspace: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

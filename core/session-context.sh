#!/usr/bin/env bash
# SessionStart: give Claude pointers (not contents) to the state that lives on disk,
# and record the baseline so the Stop gate only judges changes made in this session.
# Just-in-time context: Claude reads the spec/progress files itself when it needs them.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

INPUT=$(cat)
SOURCE=$(printf '%s' "$INPUT" | jq -r '.source // "startup"')
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
if [ -n "$CWD" ]; then cd "$CWD" 2>/dev/null || true; fi
ROOT=$(repo_root) || exit 0
cd "$ROOT" || exit 0

BASE=$(base_ref)
STATE=$(state_dir) || STATE=""
if [ -n "$STATE" ] && { [ "$SOURCE" = startup ] || [ "$SOURCE" = clear ]; }; then
  fingerprint "$BASE" >"$STATE/session_baseline"
  rm -f "$STATE/fail_count"
fi

BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
NCHANGED=$(changed_files "$BASE" | grep -c .)
SLUG=$(printf '%s' "$BRANCH" | tr '/' '-')

CTX="Repo $(basename "$ROOT"), branch ${BRANCH}, ${NCHANGED} file(s) changed vs base ${BASE:0:10}."
case "$BRANCH" in main|master|develop|production|prod|release/*)
  CTX="$CTX You are on a protected branch: create a feature branch or worktree before changing code." ;;
esac
for f in SPEC.md docs/SPEC.md .pi/specs/"$SLUG".md; do
  [ -f "$f" ] && CTX="$CTX Spec: $f (read it before implementing; it defines done)."
done
[ -f ".pi/progress/$SLUG.md" ] && CTX="$CTX Handoff notes from an earlier session: .pi/progress/$SLUG.md (read first)."
# Filesystem-first workspace: pointers to memory and open tasks, never their contents.
if [ -f memory/INDEX.md ] || [ -f knowledge/INDEX.md ]; then
  CTX="$CTX Workspace memory: knowledge/INDEX.md and memory/INDEX.md (read on demand; search with tools/search/kb)."
fi
if [ -d tasks/active ]; then
  ACTIVE=$(find tasks/active -name '*.md' ! -name README.md 2>/dev/null | LC_ALL=C sort | head -n 5 | while IFS= read -r f; do
    printf '%s ("%s"); ' "$f" "$(awk 'NR>1 && /^---$/{exit} /^title:/{sub(/^title: */,""); print; exit}' "$f")"
  done)
  [ -n "$ACTIVE" ] && CTX="$CTX Active tasks, resume before starting new work: ${ACTIVE%; }"
fi
if G=$(project_gates); then CTX="$CTX Quality gates: $G (enforced before you may finish)."
else CTX="$CTX Quality gates: auto-detected from project config (enforced before you may finish)."; fi

jq -n --arg c "$CTX" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$c}}'

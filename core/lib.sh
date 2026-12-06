#!/usr/bin/env bash
# Shared helpers for the harness hooks. Sourced, never executed.
# Portable to macOS bash 3.2: no associative arrays, no ${x,,}, no mapfile.

HARNESS_CORE_DIR="${HARNESS_CORE_DIR:-$HOME/.pi/harness/core}"

# Project-owned definition of "done": the first executable one wins.
# .pi/ is Pi's project dir; .agents/ and .claude/ keep the gates portable across harnesses.
project_gates() {
  local f
  for f in .pi/gates.sh .agents/gates.sh .claude/gates.sh; do
    [ -x "$f" ] && { printf '%s\n' "$f"; return 0; }
  done
  return 1
}

# Print the git toplevel for the current directory, or fail.
repo_root() {
  git rev-parse --show-toplevel 2>/dev/null
}

# Gate state lives outside the repository, keyed by the repo's real path and the
# active profile. The agent can write inside the repo (and, on the host sandbox,
# inside .git); it must not be able to plant a passing fingerprint.
# PI_HARNESS_STATE_DIR overrides the base. A path inside the repo or .git is refused.
state_dir() {
  local root base id d parent real gitdir
  root=$(repo_root) || return 1
  root=$(cd "$root" && pwd -P) || return 1
  base="${PI_HARNESS_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/pi-harness}"
  base="${base%/}/${PI_PROFILE:-default}"
  id=$(printf '%s' "$root" | git hash-object --stdin) || return 1
  d="$base/$id"
  parent=$(dirname "$d")
  mkdir -p "$parent" 2>/dev/null || return 1
  parent=$(cd "$parent" && pwd -P) || return 1
  real="$parent/$(basename "$d")"
  case "$real/" in
    "$root/"*) echo "refusing gate state inside the repository ($real)" >&2; return 1 ;;
  esac
  gitdir=$(git -C "$root" rev-parse --absolute-git-dir 2>/dev/null || true)
  if [ -n "$gitdir" ] && [ -d "$gitdir" ]; then
    gitdir=$(cd "$gitdir" && pwd -P) || true
    case "$real/" in
      "$gitdir/"*) echo "refusing gate state inside .git ($real)" >&2; return 1 ;;
    esac
  fi
  mkdir -p "$real" 2>/dev/null || return 1
  printf '%s\n' "$real"
}

# Commit the current branch forked from: merge-base with the default branch.
# Falls back to HEAD~1, then to the empty tree for a fresh repo.
base_ref() {
  local remote_head cand mb
  if [ -n "${GATES_BASE:-}" ]; then
    git merge-base HEAD "$GATES_BASE" 2>/dev/null && return 0
  fi
  remote_head=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
  for cand in $remote_head origin/main origin/master main master; do
    if git rev-parse -q --verify "$cand^{commit}" >/dev/null 2>&1; then
      mb=$(git merge-base HEAD "$cand" 2>/dev/null) && { printf '%s\n' "$mb"; return 0; }
    fi
  done
  git rev-parse -q --verify 'HEAD~1^{commit}' 2>/dev/null && return 0
  # Empty tree object: makes "everything" the change in a brand-new repo.
  git hash-object -t tree /dev/null
}

# Files changed vs base: committed on this branch, staged, unstaged and untracked.
changed_files() {
  local base="$1"
  {
    git diff --name-only "$base" -- 2>/dev/null
    git ls-files --others --exclude-standard 2>/dev/null
  } | sort -u
}

# Changed files that still exist on disk (deleted files are not lintable).
changed_existing_files() {
  local f
  changed_files "$1" | while IFS= read -r f; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
}

# Content fingerprint of the change set. Same content -> same fingerprint,
# so the Stop gate does not re-run checks for a turn that changed nothing.
fingerprint() {
  local base="$1"
  {
    printf 'base:%s\n' "$base"
    git diff --binary "$base" -- 2>/dev/null
    git ls-files --others --exclude-standard 2>/dev/null
    git ls-files --others --exclude-standard 2>/dev/null | git hash-object --stdin-paths 2>/dev/null
  } | git hash-object --stdin
}

# Emit a PreToolUse deny decision and exit.
deny_tool() {
  jq -n --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

# Truncate text to the last N bytes (hook output is capped at 10k chars).
tail_bytes() {
  local n="$1"
  tail -c "$n"
}

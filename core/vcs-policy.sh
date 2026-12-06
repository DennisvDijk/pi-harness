#!/usr/bin/env bash
# Decide whether a typed vcs_* call is allowed. JSON on stdin, exit 0 allow, exit 1 deny
# (reason on stderr). The extension builds argv itself; this script never runs git.
set -eu
INPUT=$(cat)
ACTION=$(printf '%s' "$INPUT" | jq -r '.action // empty')
PREFIX="${PI_VCS_PUSH_PREFIX:-agent/}"

case "$ACTION" in
  push)
    BRANCH=$(printf '%s' "$INPUT" | jq -r '.branch // empty')
    REMOTE=$(printf '%s' "$INPUT" | jq -r '.remote // "origin"')
    [ -n "$BRANCH" ] || { echo "branch is required" >&2; exit 1; }
    case "$BRANCH" in
      "$PREFIX"*) ;;
      *) echo "vcs_push only allows branches with prefix ${PREFIX}" >&2; exit 1 ;;
    esac
    case "$BRANCH" in
      *[!A-Za-z0-9._/-]*|-*|*/-*|*..*|*/) echo "unsafe branch name" >&2; exit 1 ;;
    esac
    case "$BRANCH" in
      main|master|develop|production|prod|release/*) echo "protected branch" >&2; exit 1 ;;
    esac
    case "$REMOTE" in
      [A-Za-z0-9]*) ;;
      *) echo "unsafe remote name" >&2; exit 1 ;;
    esac
    case "$REMOTE" in
      *[!A-Za-z0-9._-]*) echo "unsafe remote name" >&2; exit 1 ;;
    esac
    ;;
  fetch)
    REMOTE=$(printf '%s' "$INPUT" | jq -r '.remote // "origin"')
    case "$REMOTE" in
      [A-Za-z0-9]*[!A-Za-z0-9._-]*) echo "unsafe remote name" >&2; exit 1 ;;
      [A-Za-z0-9]*) ;;
      *) echo "unsafe remote name" >&2; exit 1 ;;
    esac
    ;;
  clone)
    URL=$(printf '%s' "$INPUT" | jq -r '.url // empty')
    DEST=$(printf '%s' "$INPUT" | jq -r '.dest // empty')
    case "$URL" in
      https://*|ssh://*|git@*) ;;
      *) echo "clone url must be https://, ssh:// or git@" >&2; exit 1 ;;
    esac
    case "$URL" in
      *[!A-Za-z0-9@:/._~%+-]*) echo "unsafe clone url" >&2; exit 1 ;;
    esac
    case "$DEST" in
      [A-Za-z0-9._-]*) ;;
      *) echo "dest must be a single path segment" >&2; exit 1 ;;
    esac
    ALLOW=${PI_VCS_REMOTE_FILE:-}
    if [ -z "$ALLOW" ] || [ ! -f "$ALLOW" ]; then
      echo "clone refused until PI_VCS_REMOTE_FILE lists allowed url substrings" >&2
      exit 1
    fi
    ok=0
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in \#*|"") continue ;; esac
      case "$URL" in *"$line"*) ok=1 ;; esac
    done <"$ALLOW"
    [ "$ok" = 1 ] || { echo "clone url is not in the profile allowlist" >&2; exit 1; }
    ;;
  mr)
    FORGE=$(printf '%s' "$INPUT" | jq -r '.forge // "gh"')
    TITLE=$(printf '%s' "$INPUT" | jq -r '.title // empty')
    case "$FORGE" in gh|glab) ;; *) echo "forge must be gh or glab" >&2; exit 1 ;; esac
    [ -n "$TITLE" ] || { echo "title is required" >&2; exit 1; }
    case "$TITLE" in
      -*) echo "title must not look like a flag" >&2; exit 1 ;;
    esac
    ;;
  *)
    echo "unknown vcs action" >&2
    exit 1
    ;;
esac
exit 0

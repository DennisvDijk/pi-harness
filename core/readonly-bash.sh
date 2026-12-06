#!/usr/bin/env bash
# PreToolUse(Bash) for reviewer subagents: they may run tests, linters, scanners and git
# read commands, but may not change the repository. This keeps a reviewer from "fixing"
# what it was asked to judge. Writes to /tmp (test caches, reports) remain allowed.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

CMD=$(jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
C=$(printf '%s' "$CMD" | tr '\n\t' '  ' | tr -s ' ')
m() { printf '%s' "$C" | grep -Eq -- "$1"; }
SEP='(^|[;&|(]|&&|\|\||\$\(|`) *'
WHY="Reviewer agents are read-only: report the problem with evidence instead of changing files."

m "${SEP}(rm|mv|cp|mkdir|rmdir|touch|chmod|chown|ln|truncate|dd|install|patch|unzip|tar +-?x)( |$)" && deny_tool "$WHY"
m "(sed|perl|ruby) +(-[a-zA-Z]+ +)*-i" && deny_tool "$WHY"
m "${SEP}git( +-C +[^ ]+)? +(add|commit|push|pull|fetch|reset|checkout|switch|restore|stash|rebase|merge|cherry-pick|revert|clean|rm|mv|tag|apply|am|worktree|submodule|config|init|branch +-[dDmMcC])( |$)" && deny_tool "$WHY"
m "${SEP}(npm|pnpm|yarn|bun) +(install|i|add|remove|rm|uninstall|update|upgrade|link|ci)( |$)" && deny_tool "$WHY (dependency changes)"
m "${SEP}(pip|pip3) +(install|uninstall)|${SEP}uv +(add|remove|lock|pip +install|sync)( |$)|${SEP}poetry +(add|remove|lock|update)|${SEP}go +(get|mod +tidy)|${SEP}cargo +(add|remove|update)|${SEP}mix +deps\.(get|update)" && deny_tool "$WHY (dependency changes)"
m "(ruff|black|prettier|eslint|biome|gofmt|rustfmt|terraform +fmt|mix +format)( +[^ |;&]+)* +(--fix|--write|-w|format( |$))" && ! m "--check" && deny_tool "$WHY (auto-fixers)"

# Output redirection to anything but /dev/null or a temp dir.
REDIR=$(printf '%s' "$C" | grep -Eo '(^|[^0-9&<>])>>? *[^ ;&|]+' | sed -E 's/^[^>]*>>? *//')
for target in $REDIR; do
  case "$target" in
    /dev/null|/dev/stderr|/dev/stdout|/tmp/*|/private/tmp/*|\$TMPDIR*|"\${TMPDIR"*|/var/folders/*) ;;
    *) deny_tool "$WHY (redirect to $target)" ;;
  esac
done
m "${SEP}tee( +-a)? +[^/ ]" && ! m "tee( +-a)? +/(tmp|dev)/" && deny_tool "$WHY (tee)"
exit 0

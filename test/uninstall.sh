#!/usr/bin/env bash
# install.sh into a throwaway HOME, then uninstall.
# One profile goes away; the other stays. A second uninstall of the last profile
# removes the shared harness, the prefix wrapper, and a pi this install recorded.
# Also checks a legacy backup (no manifest) and that a plan without --yes deletes nothing.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pi-uninstall.XXXXXX")"
trap 'chmod -R u+w "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT

for tool in git jq node npm python3; do
  command -v "$tool" >/dev/null
done
PATH="$(dirname "$(command -v git)"):$(dirname "$(command -v jq)"):$(dirname "$(command -v node)"):$(dirname "$(command -v npm)"):$(dirname "$(command -v python3)"):/usr/bin:/bin"
export PATH

# --- legacy backup, no npm, no receipt ---------------------------------------
(
  export HOME="$TMP/home-legacy"
  prefix="$HOME/.local"
  mkdir -p "$HOME/.pi/backup-harness-19990101-000000/root" \
    "$HOME/.pi/profiles/work/agent" "$HOME/.pi/agent" \
    "$HOME/src/demo/.pi" "$prefix/bin" \
    "$prefix/lib/node_modules/@earendil-works/pi-coding-agent" \
    "$HOME/.local/state/pi-harness/work"
  printf '%s\n' 'LEGACY-AGENTS' >"$HOME/.pi/backup-harness-19990101-000000/root/AGENTS.md"
  printf '%s\n' '{"userMarker":"LEGACY-SETTINGS"}' >"$HOME/.pi/backup-harness-19990101-000000/root/settings.json"
  printf '%s\n' 'HARNESS' >"$HOME/.pi/profiles/work/agent/AGENTS.md"
  printf '%s\n' '{}' >"$HOME/.pi/profiles/work/profile.json"
  printf '%s\n' 'KEEP-NOTES' >"$HOME/.pi/profiles/work/notes.txt"
  printf '%s\n' 'KEEP-DOT-PI' >"$HOME/.pi/agent/AGENTS.md"
  printf '%s\n' 'KEEP-REPO' >"$HOME/src/demo/.pi/trust.json"
  printf '%s\n' 'keep-package' >"$prefix/lib/node_modules/@earendil-works/pi-coding-agent/package.json"
  printf '%s\n' 'keep-pi' >"$prefix/bin/pi"
  chmod +x "$prefix/bin/pi"
  cp "$ROOT/bin/pi-harness" "$prefix/bin/pi-harness"
  chmod +x "$prefix/bin/pi-harness"
  printf '%s\n' state >"$HOME/.local/state/pi-harness/work/x"

  bash "$ROOT/install.sh" --uninstall --profile work --prefix "$prefix" >"$TMP/legacy-plan.out"
  grep -q 'nothing removed' "$TMP/legacy-plan.out"
  test -f "$HOME/.pi/profiles/work/profile.json"
  test -f "$prefix/bin/pi-harness"

  nix_out=$(PI_HARNESS_NIX=1 "$prefix/bin/pi-harness" uninstall --profile work --prefix "$prefix" --yes 2>&1)
  printf '%s\n' "$nix_out" | grep -q 'home-manager'
  test -f "$HOME/.pi/profiles/work/profile.json"
  test -f "$prefix/bin/pi-harness"

  bash "$ROOT/install.sh" --uninstall --profile work --prefix "$prefix" --yes --restore --purge-sessions >"$TMP/legacy-run.out"
  grep -q 'LEGACY-AGENTS' "$HOME/.pi/profiles/work/agent/AGENTS.md"
  grep -q 'LEGACY-SETTINGS' "$HOME/.pi/profiles/work/agent/settings.json"
  grep -q 'KEEP-NOTES' "$HOME/.pi/profiles/work/notes.txt"
  grep -q 'KEEP-DOT-PI' "$HOME/.pi/agent/AGENTS.md"
  grep -q 'KEEP-REPO' "$HOME/src/demo/.pi/trust.json"
  test ! -e "$HOME/.pi/profiles/work/profile.json"
  test ! -e "$prefix/bin/pi-harness"
  test -f "$prefix/bin/pi"
  test -f "$prefix/lib/node_modules/@earendil-works/pi-coding-agent/package.json"
  test ! -e "$HOME/.local/state/pi-harness"
  test -d "$HOME/.pi/backup-harness-19990101-000000"
  grep -q 'backup kept' "$TMP/legacy-run.out"
)
echo "legacy uninstall: ok"

# --- real install of two profiles, then uninstall one and then the other ------
export HOME="$TMP/home"
prefix="$HOME/.local"
mkdir -p "$HOME/.pi/profiles/work/agent" "$HOME/src/demo/.pi" "$HOME/Documents"
printf '%s\n' 'USER-AGENTS' >"$HOME/.pi/profiles/work/agent/AGENTS.md"
printf '%s\n' '{"userMarker":"USER-SETTINGS"}' >"$HOME/.pi/profiles/work/agent/settings.json"
printf '%s\n' 'KEEP-NOTES' >"$HOME/.pi/profiles/work/notes.txt"
printf '%s\n' 'KEEP-REPO' >"$HOME/src/demo/.pi/trust.json"
printf '%s\n' 'KEEP-DOC' >"$HOME/Documents/note"

bash "$ROOT/install.sh" --profile work --sandbox srt --prefix "$prefix" --no-deps
test ! -e "$prefix/bin/gitleaks"
test ! -e "$prefix/bin/semgrep"
export PATH="$prefix/bin:$PATH"
bash "$ROOT/install.sh" --profile home --sandbox srt --prefix "$prefix" --no-deps
grep -q '^PI_INSTALLED_BY_US=1$' "$HOME/.pi/harness/installed-by-us.env"
mkdir -p "$HOME/.pi/profiles/work/sessions" "$HOME/.pi/profiles/home/sessions" \
  "$HOME/.local/state/pi-harness/work" "$HOME/.local/state/pi-harness/home"
printf '%s\n' 'work-session' >"$HOME/.pi/profiles/work/sessions/one.json"
printf '%s\n' 'home-session' >"$HOME/.pi/profiles/home/sessions/one.json"
printf '%s\n' work-state >"$HOME/.local/state/pi-harness/work/marker"
printf '%s\n' home-state >"$HOME/.local/state/pi-harness/home/marker"
printf '%s\n' keep-home >"$HOME/.pi/profiles/home/agent/keep-home.txt"

# Plan and dry-run delete nothing. Run from /tmp so the checkout is not cwd.
(
  cd /tmp
  env -u HARNESS_SHARE -u HARNESS_CORE_DIR -u PI_HARNESS_NIX \
    HOME="$HOME" PATH="$PATH" \
    bash "$ROOT/install.sh" --uninstall --profile work --prefix "$prefix"
) >"$TMP/plan.out"
grep -q 'nothing removed' "$TMP/plan.out"
grep -q 'profiles/work/agent' "$TMP/plan.out"
test -f "$HOME/.pi/profiles/work/env.sh"
(
  cd /tmp
  env -u HARNESS_SHARE -u HARNESS_CORE_DIR -u PI_HARNESS_NIX \
    HOME="$HOME" PATH="$PATH" \
    bash "$ROOT/install.sh" --uninstall --profile work --prefix "$prefix" --dry-run
) >"$TMP/dry.out"
grep -q 'dry-run' "$TMP/dry.out"
test -f "$HOME/.pi/profiles/work/env.sh"

# Nix wrapper must not delete an install.sh tree.
nix_out=$(PI_HARNESS_NIX=1 "$prefix/bin/pi-harness" uninstall --profile work --prefix "$prefix" --yes 2>&1)
printf '%s\n' "$nix_out" | grep -q 'home-manager'
test -f "$HOME/.pi/profiles/work/env.sh"

# Installed wrapper, checkout not on cwd, work goes, home stays.
(
  cd /tmp
  env -u HARNESS_SHARE -u HARNESS_CORE_DIR -u PI_HARNESS_NIX -u PI_PROFILE \
    HOME="$HOME" PATH="$PATH" \
    "$prefix/bin/pi-harness" uninstall --profile work --prefix "$prefix" --yes --restore
) >"$TMP/work.out"
grep -q 'USER-AGENTS' "$HOME/.pi/profiles/work/agent/AGENTS.md"
grep -q 'USER-SETTINGS' "$HOME/.pi/profiles/work/agent/settings.json"
test -f "$HOME/.pi/profiles/work/sessions/one.json"
test ! -e "$HOME/.pi/profiles/work/env.sh"
test ! -e "$HOME/.local/state/pi-harness/work"
grep -q 'KEEP-NOTES' "$HOME/.pi/profiles/work/notes.txt"
grep -q 'export PI_PROFILE=home' "$HOME/.pi/profiles/home/env.sh"
test -f "$HOME/.pi/profiles/home/profile.json"
test -f "$HOME/.pi/profiles/home/sandbox.json"
grep -q 'keep-home' "$HOME/.pi/profiles/home/agent/keep-home.txt"
test -f "$HOME/.pi/profiles/home/sessions/one.json"
test -f "$HOME/.local/state/pi-harness/home/marker"
test -f "$HOME/.pi/harness/versions.env"
test -f "$prefix/bin/pi-harness"
test -d "$prefix/lib/node_modules/@earendil-works/pi-coding-agent"
grep -q 'KEEP-REPO' "$HOME/src/demo/.pi/trust.json"
grep -q 'KEEP-DOC' "$HOME/Documents/note"
ls -d "$HOME/.pi"/backup-harness-* >/dev/null

# Sessions and the restored agent dir are install paths; purge them. Home stays.
(
  cd /tmp
  env -u HARNESS_SHARE -u HARNESS_CORE_DIR -u PI_HARNESS_NIX \
    HOME="$HOME" PATH="$PATH" \
    "$prefix/bin/pi-harness" uninstall --profile work --prefix "$prefix" --yes --purge-sessions
) >"$TMP/purge.out"
test ! -e "$HOME/.pi/profiles/work/sessions"
test ! -e "$HOME/.pi/profiles/work/agent"
grep -q 'KEEP-NOTES' "$HOME/.pi/profiles/work/notes.txt"
grep -q 'export PI_PROFILE=home' "$HOME/.pi/profiles/home/env.sh"
test -f "$HOME/.pi/harness/versions.env"
test -x "$prefix/bin/pi"

# Last profile: shared files and the pi this install recorded go too.
(
  cd /tmp
  env -u HARNESS_SHARE -u HARNESS_CORE_DIR -u PI_HARNESS_NIX \
    HOME="$HOME" PATH="$PATH" \
    "$prefix/bin/pi-harness" uninstall --profile home --prefix "$prefix" --yes --purge-sessions
) >"$TMP/home.out"
test ! -e "$HOME/.pi/profiles/home"
test ! -e "$HOME/.pi/harness"
test ! -e "$prefix/bin/pi-harness"
test ! -e "$prefix/bin/pi"
test ! -e "$prefix/lib/node_modules/@earendil-works/pi-coding-agent"
test ! -e "$HOME/.local/state/pi-harness"
grep -q 'KEEP-NOTES' "$HOME/.pi/profiles/work/notes.txt"
grep -q 'KEEP-REPO' "$HOME/src/demo/.pi/trust.json"
grep -q 'KEEP-DOC' "$HOME/Documents/note"
ls -d "$HOME/.pi"/backup-harness-* >/dev/null
find "$HOME/.pi"/backup-harness-* -type f >"$TMP/backup-files"
test -s "$TMP/backup-files"

echo "prefix uninstall: ok"

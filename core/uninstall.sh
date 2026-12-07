#!/usr/bin/env bash
# Sourced by bin/pi-harness. Removes files install.sh wrote for one profile.
# macOS bash 3.2: no associative arrays, no mapfile, no ${var,,}.

uninstall_usage() {
  cat <<'EOF'
usage: pi-harness uninstall --profile home|work|shed [--prefix DIR] [--yes] [--dry-run]
       pi-harness uninstall --all [--prefix DIR] [--yes] [--dry-run]
       --purge-sessions   also remove ~/.pi/profiles/<profile>/sessions
       --purge-secrets    also delete the macOS keychain item pi-work-litellm
       --restore          copy back files the install replaced (backups are never deleted)

Nothing is deleted until --yes. Without a terminal, sessions are kept unless
--purge-sessions is set. Nix/home-manager installs are not removed by this command.
EOF
}

uninstall_die() {
  printf '%s\n' "$*" >&2
  exit 1
}

uninstall_say() {
  printf '%s\n' "$*"
}

# $1 = receipt file, $2 = key. Prints the value. Receipts are written with printf %q.
uninstall_meta() {
  local file="$1" key="$2" line val
  [ -f "$file" ] || return 1
  line=$(grep "^${key}=" "$file" 2>/dev/null | head -n 1 || true)
  [ -n "$line" ] || return 1
  val=${line#*=}
  case "$val" in
    [A-Za-z0-9./_~:+@-]*) ;;
    \'*) ;;
    \$\'*) ;;
    *) uninstall_die "refusing to read $key from $file" ;;
  esac
  eval "printf '%s\n' $val"
}

uninstall_prefix_ok() {
  local p="$1"
  [ -n "$p" ] || return 1
  case "$p" in
    "$HOME"|"$HOME/"|"$HOME/.pi"|"$HOME/.pi"/*) return 1 ;;
    "$HOME"/*) ;;
    *) return 1 ;;
  esac
  if [ -f "$p/versions.env" ] && [ -f "$p/install.sh" ]; then
    return 1
  fi
  return 0
}

uninstall_canon_prefix() {
  local p="$1"
  if [ -d "$p" ]; then
    (cd "$p" && pwd)
  else
    case "$p" in
      /*) printf '%s\n' "${p%/}" ;;
      *) printf '%s\n' "$HOME/${p#./}" ;;
    esac
  fi
}

# Newline-separated list in PREFIXES (dynamic scope from uninstall_main).
uninstall_add_prefix() {
  local p="$1"
  [ -n "$p" ] || return 0
  p=$(uninstall_canon_prefix "$p")
  if ! uninstall_prefix_ok "$p"; then
    uninstall_say "skip prefix $p (not a directory install.sh is allowed to change)"
    return 0
  fi
  if [ -d "$p" ]; then
    p=$(cd "$p" && pwd -P)
  fi
  case "
$PREFIXES
" in
    *"
$p
"*) return 0 ;;
  esac
  PREFIXES="${PREFIXES}
$p"
}

uninstall_profile_installed() {
  local d="$HOME/.pi/profiles/$1"
  [ -f "$d/env.sh" ] || [ -f "$d/profile.json" ] || [ -d "$d/agent" ]
}

# $1 path. Deletes only install.sh paths under $HOME. Refuses symlinks.
uninstall_rm() {
  local target="$1" real parent
  [ -n "${target:-}" ] || uninstall_die "empty path"
  case "$target" in
    ..|../*|*/..|*/../*) uninstall_die "refusing $target" ;;
  esac
  if [ -L "$target" ]; then
    uninstall_die "refusing to remove symlink $target"
  fi
  if [ ! -e "$target" ]; then
    return 0
  fi
  if [ -d "$target" ]; then
    real=$(cd "$target" && pwd -P)
  else
    parent=$(cd "$(dirname "$target")" && pwd -P) || uninstall_die "refusing $target"
    real="$parent/$(basename "$target")"
  fi
  case "$real" in
    "$HOME_PHYS/.pi/profiles/home"|"$HOME_PHYS/.pi/profiles/home/"*|\
    "$HOME_PHYS/.pi/profiles/work"|"$HOME_PHYS/.pi/profiles/work/"*|\
    "$HOME_PHYS/.pi/profiles/shed"|"$HOME_PHYS/.pi/profiles/shed/"*|\
    "$HOME_PHYS/.pi/harness"|"$HOME_PHYS/.pi/harness/"*|\
    "$HOME_PHYS/.local/state/pi-harness"|"$HOME_PHYS/.local/state/pi-harness/"*)
      ;;
    *)
      uninstall_die "refusing resolved path $real"
      ;;
  esac
  chmod -R u+w "$target" 2>/dev/null || true
  rm -rf "$target"
}

uninstall_prefix_target_ok() {
  local t="$1" p preal treal parent oldifs
  if [ -d "$t" ] && [ ! -L "$t" ]; then
    treal=$(cd "$t" && pwd -P)
  elif [ -e "$t" ] || [ -L "$t" ]; then
    parent=$(cd "$(dirname "$t")" && pwd -P) || return 1
    treal="$parent/$(basename "$t")"
  else
    treal=$t
  fi
  oldifs=$IFS
  IFS='
'
  for p in $PREFIXES; do
    [ -n "$p" ] || continue
    if [ -d "$p" ]; then
      preal=$(cd "$p" && pwd -P)
    else
      preal=$p
    fi
    case "$treal" in
      "$preal/bin/pi-harness"|"$preal/bin/pi"|"$preal/bin/srt"|"$preal/bin/gitleaks"|"$preal/bin/semgrep"|"$preal/bin/shellcheck"|"$preal/bin/jq"|"$preal/bin/rg"|"$preal/bin/node"|"$preal/bin/npm"|"$preal/bin/npx"|"$preal/bin/python3"|"$preal/bin/python"|"$preal/lib/node_modules/@earendil-works/pi-coding-agent"|"$preal/lib/node_modules/@earendil-works/pi-coding-agent/"*|"$preal/lib/node_modules/.bin/pi"|"$preal/lib/node_modules/@anthropic-ai/sandbox-runtime"|"$preal/lib/node_modules/@anthropic-ai/sandbox-runtime/"*|"$preal/lib/node_modules/.bin/srt"|"$preal/opt/"*)
        IFS=$oldifs
        return 0
        ;;
    esac
  done
  IFS=$oldifs
  return 1
}

# Prefix files are not under ~/.pi, so they have their own check.
uninstall_rm_prefix() {
  local target="$1" real parent
  [ -n "${target:-}" ] || uninstall_die "empty path"
  case "$target" in
    ..|../*|*/..|*/../*) uninstall_die "refusing $target" ;;
  esac
  uninstall_prefix_target_ok "$target" || uninstall_die "refusing $target"
  if [ ! -e "$target" ] && [ ! -L "$target" ]; then
    return 0
  fi
  if [ -d "$target" ] && [ ! -L "$target" ]; then
    real=$(cd "$target" && pwd -P)
  else
    parent=$(cd "$(dirname "$target")" && pwd -P) || uninstall_die "refusing $target"
    real="$parent/$(basename "$target")"
  fi
  uninstall_prefix_target_ok "$real" || uninstall_die "refusing resolved path $real"
  case "$real" in
    "$HOME"/*|"$HOME_PHYS"/*) ;;
    *) uninstall_die "refusing resolved path $real" ;;
  esac
  if [ -L "$target" ]; then
    rm -f "$target"
    return 0
  fi
  chmod -R u+w "$target" 2>/dev/null || true
  rm -rf "$target"
}

uninstall_sessions_nonempty() {
  local d="$1" hit
  [ -d "$d" ] || return 1
  hit=$(find "$d" -mindepth 1 -print 2>/dev/null | head -n 1 || true)
  [ -n "$hit" ]
}

uninstall_choose_backup() {
  local profile="$1" rec newest d line
  CHOSEN_BACKUP=""
  rec="$HOME/.pi/profiles/$profile/installed.env"
  if [ -f "$rec" ]; then
    CHOSEN_BACKUP=$(uninstall_meta "$rec" BACKUP || true)
    if [ -n "$CHOSEN_BACKUP" ] && [ -d "$CHOSEN_BACKUP" ]; then
      return 0
    fi
    CHOSEN_BACKUP=""
  fi
  newest=""
  for d in "$HOME/.pi"/backup-harness-*; do
    [ -d "$d" ] || continue
    if [ -f "$d/manifest.tsv" ] && grep -F "$HOME/.pi/profiles/$profile/" "$d/manifest.tsv" >/dev/null 2>&1; then
      newest=$d
    fi
  done
  if [ -z "$newest" ]; then
    for d in "$HOME/.pi"/backup-harness-*; do
      [ -d "$d" ] || continue
      if [ -f "$d/root/AGENTS.md" ] || [ -f "$d/root/settings.json" ]; then
        newest=$d
      fi
    done
  fi
  CHOSEN_BACKUP=$newest
}

uninstall_plan_restore_line() {
  local orig="$1"
  if [ "$DOIT" = 1 ]; then
    uninstall_say "  restore $orig"
  else
    uninstall_say "  would restore $orig"
  fi
}

# Copy manifest entries (or legacy root/AGENTS.md and settings.json) back.
# Call after the profile files have been removed.
uninstall_restore_profile() {
  local profile="$1" backup="$2" manifest orig rel src dest
  [ "$RESTORE" = 1 ] || return 0
  [ -n "$backup" ] && [ -d "$backup" ] || return 0
  manifest="$backup/manifest.tsv"
  if [ -f "$manifest" ]; then
    while IFS=$(printf '\t') read -r orig rel || [ -n "${orig:-}" ]; do
      [ -n "${orig:-}" ] || continue
      [ -n "${rel:-}" ] || continue
      case "$orig" in
        "$HOME/.pi/profiles/$profile/"*) ;;
        *) continue ;;
      esac
      case "$orig" in
        *"/sessions"|"*/sessions/"*) continue ;;
      esac
      src="$backup/$rel"
      [ -e "$src" ] || continue
      uninstall_plan_restore_line "$orig"
      if [ "$DOIT" = 1 ]; then
        if [ -L "$orig" ]; then
          uninstall_die "refusing to restore over symlink $orig"
        fi
        mkdir -p "$(dirname "$orig")"
        chmod -R u+w "$orig" 2>/dev/null || true
        rm -rf "$orig"
        cp -R "$src" "$orig"
      fi
    done <"$manifest"
    return 0
  fi
  # install.sh before receipts stored agent files under root/<basename>.
  for rel in AGENTS.md settings.json; do
    src="$backup/root/$rel"
    [ -e "$src" ] || continue
    dest="$HOME/.pi/profiles/$profile/agent/$rel"
    uninstall_plan_restore_line "$dest"
    uninstall_say "    (legacy backup has no path list; $rel came from the agent dir)"
    if [ "$DOIT" = 1 ]; then
      mkdir -p "$(dirname "$dest")"
      if [ -L "$dest" ]; then
        uninstall_die "refusing to restore over symlink $dest"
      fi
      rm -rf "$dest"
      cp -R "$src" "$dest"
    fi
  done
}

uninstall_remove_profile() {
  local profile="$1" dir item sessions backup ans
  # Shadow the globals so a prompt for this profile does not change the others.
  local RESTORE="$RESTORE"
  local PURGE_SESSIONS="$PURGE_SESSIONS"
  case "$profile" in
    home|work|shed) ;;
    *) uninstall_die "unknown profile: $profile" ;;
  esac
  dir="$HOME/.pi/profiles/$profile"
  if ! uninstall_profile_installed "$profile" && [ ! -d "$dir/sessions" ]; then
    uninstall_say "profile $profile is not installed"
    return 0
  fi
  uninstall_choose_backup "$profile"
  backup=$CHOSEN_BACKUP
  sessions="$dir/sessions"
  if [ "$PURGE_SESSIONS" = 0 ] && [ "$DOIT" = 1 ] && [ -t 0 ] && uninstall_sessions_nonempty "$sessions"; then
    printf 'Delete sessions in %s? [y/N] ' "$sessions"
    read -r ans || ans=""
    case "$ans" in
      y|Y|yes|YES) PURGE_SESSIONS=1 ;;
    esac
  fi
  if [ "$RESTORE" = 0 ] && [ "$DOIT" = 1 ] && [ -t 0 ] && [ -n "$backup" ]; then
    printf 'Restore files replaced by %s? [y/N] ' "$backup"
    read -r ans || ans=""
    case "$ans" in
      y|Y|yes|YES) RESTORE=1; RESTORE_ANY=1 ;;
    esac
  fi
  uninstall_say "profile $profile:"
  for item in agent profile.json sandbox.json env.sh profile.env ntfy.url installed.env; do
    if [ -e "$dir/$item" ] || [ -L "$dir/$item" ]; then
      uninstall_say "  remove $dir/$item"
      if [ "$DOIT" = 1 ]; then
        uninstall_rm "$dir/$item"
      fi
    fi
  done
  if [ -d "$sessions" ] || [ -L "$sessions" ]; then
    if [ "$PURGE_SESSIONS" = 1 ]; then
      uninstall_say "  remove $sessions"
      if [ "$DOIT" = 1 ]; then
        uninstall_rm "$sessions"
      fi
    else
      uninstall_say "  keep $sessions (pass --purge-sessions to remove)"
    fi
  fi
  if [ -d "$HOME/.local/state/pi-harness/$profile" ]; then
    uninstall_say "  remove $HOME/.local/state/pi-harness/$profile"
    if [ "$DOIT" = 1 ]; then
      uninstall_rm "$HOME/.local/state/pi-harness/$profile"
    fi
  fi
  if [ -n "$backup" ]; then
    uninstall_say "  backup $backup (kept)"
    if [ "$RESTORE" = 0 ]; then
      uninstall_say "  pass --restore to copy replaced files from that backup"
    else
      RESTORE_ANY=1
    fi
    uninstall_restore_profile "$profile" "$backup"
  else
    uninstall_say "  no backup recorded for $profile"
  fi
  if [ "$DOIT" = 1 ] && [ -d "$dir" ]; then
    if [ -z "$(find "$dir" -mindepth 1 -maxdepth 1 -print 2>/dev/null | head -n 1 || true)" ]; then
      rmdir "$dir" 2>/dev/null || true
    else
      uninstall_say "  keep $dir (files install.sh did not write are still there)"
    fi
  fi
}

uninstall_remove_wrappers() {
  local p wrapper oldifs
  oldifs=$IFS
  IFS='
'
  for p in $PREFIXES; do
    [ -n "$p" ] || continue
    wrapper="$p/bin/pi-harness"
    if [ -L "$wrapper" ]; then
      uninstall_say "  skip symlink $wrapper"
      continue
    fi
    if [ -f "$wrapper" ] && grep -q 'resolve_root' "$wrapper" 2>/dev/null; then
      uninstall_say "  remove $wrapper"
      if [ "$DOIT" = 1 ]; then
        uninstall_rm_prefix "$wrapper"
      fi
    fi
  done
  IFS=$oldifs
}

uninstall_remove_pi() {
  local p pkg bin link dest
  if [ "$PI_BY_US" != 1 ]; then
    uninstall_say "pinned pi: not removed (install.sh did not record installing it)"
    uninstall_say "  installs from before receipts left pi in the prefix; remove it with:"
    uninstall_say "  npm uninstall -g --prefix <prefix> @earendil-works/pi-coding-agent"
    return 0
  fi
  p=$PI_PREFIX
  if ! uninstall_prefix_ok "$p"; then
    uninstall_say "pinned pi: receipt prefix $p is not a prefix this command will change"
    return 0
  fi
  uninstall_add_prefix "$p"
  uninstall_say "  remove pinned pi $p (@earendil-works/pi-coding-agent)"
  [ "$DOIT" = 1 ] || return 0
  if command -v npm >/dev/null 2>&1; then
    npm uninstall -g --prefix "$p" --ignore-scripts @earendil-works/pi-coding-agent >/dev/null 2>&1 \
      || uninstall_say "    note: npm uninstall did not succeed; removing leftover package files"
  fi
  pkg="$p/lib/node_modules/@earendil-works/pi-coding-agent"
  if [ -e "$pkg" ]; then
    uninstall_rm_prefix "$pkg"
  fi
  rmdir "$p/lib/node_modules/@earendil-works" 2>/dev/null || true
  bin="$p/bin/pi"
  if [ -L "$bin" ]; then
    dest=$(readlink "$bin" || true)
    case "$dest" in
      *pi-coding-agent*) rm -f "$bin" ;;
    esac
  elif [ -f "$bin" ] && grep -q 'pi-coding-agent' "$bin" 2>/dev/null; then
    uninstall_rm_prefix "$bin"
  fi
  link="$p/lib/node_modules/.bin/pi"
  if [ -L "$link" ]; then
    dest=$(readlink "$link" || true)
    case "$dest" in
      *pi-coding-agent*) rm -f "$link" ;;
    esac
  fi
}

# Harness files are removed with the shared tree, so put them back afterwards.
uninstall_restore_harness() {
  local d manifest orig rel src newest=""
  [ "$RESTORE_ANY" = 1 ] || return 0
  [ "$REMOVE_SHARED" = 1 ] || return 0
  for d in "$HOME/.pi"/backup-harness-*; do
    [ -f "$d/manifest.tsv" ] || continue
    if grep -F "$HOME/.pi/harness/" "$d/manifest.tsv" >/dev/null 2>&1; then
      newest=$d
    fi
  done
  [ -n "$newest" ] || return 0
  manifest="$newest/manifest.tsv"
  while IFS=$(printf '\t') read -r orig rel || [ -n "${orig:-}" ]; do
    [ -n "${orig:-}" ] || continue
    [ -n "${rel:-}" ] || continue
    case "$orig" in
      "$HOME/.pi/harness/"*) ;;
      *) continue ;;
    esac
    src="$newest/$rel"
    [ -e "$src" ] || continue
    uninstall_plan_restore_line "$orig"
    if [ "$DOIT" = 1 ]; then
      if [ -L "$orig" ]; then
        uninstall_die "refusing to restore over symlink $orig"
      fi
      mkdir -p "$(dirname "$orig")"
      chmod -R u+w "$orig" 2>/dev/null || true
      rm -rf "$orig"
      cp -R "$src" "$orig"
    fi
  done <"$manifest"
}

uninstall_remove_tree_links() {
  local tree="$1" p link dest oldifs
  oldifs=$IFS
  IFS='
'
  for p in $PREFIXES; do
    [ -n "$p" ] || continue
    [ -d "$p/bin" ] || continue
    for link in "$p/bin"/*; do
      [ -L "$link" ] || continue
      dest=$(readlink "$link" || true)
      case "$dest" in
        "$tree"|"$tree"/*)
          uninstall_say "  remove $link"
          if [ "$DOIT" = 1 ]; then rm -f "$link"; fi
          ;;
      esac
    done
  done
  IFS=$oldifs
}

uninstall_remove_one_dep() {
  local val="$1" kind path formula p
  [ -n "$val" ] || return 0
  kind=${val%%:*}
  path=${val#*:}
  case "$kind" in
    npm)
      p=$PI_PREFIX
      [ -n "$p" ] || return 0
      uninstall_add_prefix "$p"
      uninstall_say "  remove srt ($path) from $p"
      [ "$DOIT" = 1 ] || return 0
      if command -v npm >/dev/null 2>&1; then
        npm uninstall -g --prefix "$p" --ignore-scripts "$path" >/dev/null 2>&1 \
          || uninstall_say "    note: npm uninstall of $path did not succeed; removing leftover files"
      fi
      if [ -e "$p/lib/node_modules/@anthropic-ai/sandbox-runtime" ]; then
        uninstall_rm_prefix "$p/lib/node_modules/@anthropic-ai/sandbox-runtime"
      fi
      rmdir "$p/lib/node_modules/@anthropic-ai" 2>/dev/null || true
      if [ -L "$p/bin/srt" ] || { [ -f "$p/bin/srt" ] && grep -q 'sandbox-runtime' "$p/bin/srt" 2>/dev/null; }; then
        uninstall_rm_prefix "$p/bin/srt"
      fi
      if [ -L "$p/lib/node_modules/.bin/srt" ]; then
        rm -f "$p/lib/node_modules/.bin/srt"
      fi
      ;;
    brew)
      formula=$path
      uninstall_say "  remove Homebrew formula $formula"
      [ "$DOIT" = 1 ] || return 0
      if command -v brew >/dev/null 2>&1; then
        brew uninstall --ignore-dependencies "$formula" >/dev/null 2>&1 \
          || uninstall_say "    note: brew uninstall $formula did not succeed"
      fi
      ;;
    bin)
      uninstall_say "  remove $path"
      [ "$DOIT" = 1 ] || return 0
      uninstall_rm_prefix "$path"
      ;;
    tree)
      uninstall_say "  remove $path"
      uninstall_remove_tree_links "$path"
      [ "$DOIT" = 1 ] || return 0
      uninstall_rm_prefix "$path"
      ;;
    mise)
      uninstall_say "  mise uninstall $path"
      [ "$DOIT" = 1 ] || return 0
      if ! command -v mise >/dev/null 2>&1; then
        uninstall_say "    mise is not on PATH; left those versions installed"
        return 0
      fi
      local spec oldifs
      oldifs=$IFS
      IFS=,
      for spec in $path; do
        [ -n "$spec" ] || continue
        mise uninstall "$spec" >/dev/null 2>&1 || uninstall_say "    note: mise uninstall $spec did not succeed"
      done
      IFS=$oldifs
      ;;
    *)
      uninstall_say "  skip unknown install record: $val"
      ;;
  esac
}

uninstall_remove_deps() {
  local val
  [ "$REMOVE_SHARED" = 1 ] || return 0
  uninstall_say "tools install.sh recorded:"
  for val in "$DEP_SRT" "$DEP_GITLEAKS" "$DEP_SEMGREP" "$DEP_SHELLCHECK" "$DEP_JQ" "$DEP_RG" "$DEP_NODE" "$DEP_PYTHON" "$DEP_GIT" "$DEP_BWRAP" "$DEP_SOCAT" "$DEP_DOCKER" "$DEP_COLIMA" "$DEP_SBX" "$DEP_SSH" "$DEP_MISE"; do
    [ -n "$val" ] || continue
    uninstall_remove_one_dep "$val"
  done
}

uninstall_keychain() {
  local want=0
  if [ "$ALL" = 1 ]; then
    want=1
  fi
  case "${PROFILE_ARG:-}" in
    work) want=1 ;;
  esac
  [ "$want" = 1 ] || return 0
  if [ "$PURGE_SECRETS" = 1 ]; then
    if [ "$(uname)" = Darwin ]; then
      uninstall_say "  remove keychain item pi-work-litellm"
      if [ "$DOIT" = 1 ]; then
        security delete-generic-password -s pi-work-litellm >/dev/null 2>&1 \
          || uninstall_say "    keychain item pi-work-litellm was not present"
      fi
    else
      uninstall_say "  --purge-secrets: no macOS keychain on $(uname); pi-work-litellm was not touched"
    fi
  else
    uninstall_say "  keep keychain item pi-work-litellm (pass --purge-secrets to delete it)"
  fi
}

uninstall_list_backups() {
  local d any=0
  [ -d "$HOME/.pi" ] || return 0
  for d in "$HOME/.pi"/backup-harness-*; do
    [ -d "$d" ] || continue
    any=1
    uninstall_say "backup kept: $d"
  done
  if [ "$any" = 0 ]; then
    uninstall_say "no ~/.pi/backup-harness-* directories"
  fi
}

uninstall_main() {
  local profile="" prefix_arg="" yes=0 dry=0
  local p rec got others=0
  PROFILE_ARG=""
  ALL=0
  PURGE_SESSIONS=0
  PURGE_SECRETS=0
  RESTORE=0
  RESTORE_ANY=0
  DOIT=0
  REMOVE_SHARED=0
  KEEP_REASON="not-installed"
  PI_BY_US=0
  PI_PREFIX=""
  DEP_SRT=""
  DEP_GITLEAKS=""
  DEP_SEMGREP=""
  DEP_SHELLCHECK=""
  DEP_JQ=""
  DEP_RG=""
  DEP_NODE=""
  DEP_PYTHON=""
  DEP_GIT=""
  DEP_BWRAP=""
  DEP_SOCAT=""
  DEP_DOCKER=""
  DEP_COLIMA=""
  DEP_SBX=""
  DEP_SSH=""
  DEP_MISE=""
  PREFIXES=""
  CHOSEN_BACKUP=""
  HOME_PHYS=""

  while [ $# -gt 0 ]; do
    case "$1" in
      --profile)
        profile="${2:?--profile needs home|work|shed}"
        shift
        ;;
      --prefix)
        prefix_arg="${2:?--prefix needs a directory}"
        shift
        ;;
      --yes) yes=1 ;;
      --dry-run) dry=1 ;;
      --all) ALL=1 ;;
      --purge-sessions) PURGE_SESSIONS=1 ;;
      --purge-secrets) PURGE_SECRETS=1 ;;
      --restore) RESTORE=1 ;;
      -h|--help)
        uninstall_usage
        return 0
        ;;
      *)
        printf '%s\n' "unknown argument: $1" >&2
        uninstall_usage >&2
        return 2
        ;;
    esac
    shift
  done

  [ -n "${HOME:-}" ] && [ "$HOME" != / ] || uninstall_die "HOME is not set"
  case "$HOME" in
    /*) ;;
    *) uninstall_die "HOME must be absolute" ;;
  esac
  HOME_PHYS=$(cd "$HOME" && pwd -P) || uninstall_die "HOME is not a directory"
  RESTORE_ANY=$RESTORE
  if [ -L "$HOME/.pi" ] || [ -L "$HOME/.pi/profiles" ]; then
    uninstall_die "refusing: $HOME/.pi or $HOME/.pi/profiles is a symlink"
  fi

  if [ "$ALL" = 1 ] && [ -n "$profile" ]; then
    uninstall_say "--all ignores --profile $profile"
    profile=""
  fi
  if [ "$ALL" != 1 ]; then
    case "$profile" in
      home|work|shed) ;;
      "")
        printf '%s\n' "uninstall needs --profile home|work|shed or --all" >&2
        uninstall_usage >&2
        return 2
        ;;
      *) uninstall_die "unknown profile: $profile" ;;
    esac
  fi
  PROFILE_ARG=$profile

  if [ "$dry" = 1 ]; then
    uninstall_say "dry-run: nothing will be deleted"
    DOIT=0
  elif [ "$yes" = 1 ]; then
    DOIT=1
  else
    uninstall_say "plan only: nothing will be deleted (pass --yes)"
    DOIT=0
  fi

  if [ -f "$HOME/.pi/harness/installed-by-us.env" ]; then
    PI_PREFIX=$(uninstall_meta "$HOME/.pi/harness/installed-by-us.env" PI_PREFIX || true)
    if grep -q '^PI_INSTALLED_BY_US=1$' "$HOME/.pi/harness/installed-by-us.env" 2>/dev/null; then
      PI_BY_US=1
    fi
    for p in DEP_SRT DEP_GITLEAKS DEP_SEMGREP DEP_SHELLCHECK DEP_JQ DEP_RG DEP_NODE DEP_PYTHON DEP_GIT DEP_BWRAP DEP_SOCAT DEP_DOCKER DEP_COLIMA DEP_SBX DEP_SSH DEP_MISE; do
      got=$(uninstall_meta "$HOME/.pi/harness/installed-by-us.env" "$p" || true)
      [ -n "$got" ] && eval "$p=\$got"
    done
  fi

  for p in home work shed; do
    rec="$HOME/.pi/profiles/$p/installed.env"
    if [ -f "$rec" ]; then
      got=$(uninstall_meta "$rec" PI_PREFIX || true)
      [ -n "$got" ] && uninstall_add_prefix "$got"
    fi
  done
  [ -n "$PI_PREFIX" ] && uninstall_add_prefix "$PI_PREFIX"
  [ -n "$prefix_arg" ] && uninstall_add_prefix "$prefix_arg"

  if [ "$ALL" = 1 ]; then
    REMOVE_SHARED=1
  elif uninstall_profile_installed "$profile"; then
    for p in home work shed; do
      [ "$p" = "$profile" ] && continue
      if uninstall_profile_installed "$p"; then
        others=1
      fi
    done
    if [ "$others" = 0 ]; then
      REMOVE_SHARED=1
    else
      KEEP_REASON="other-profile"
    fi
  fi
  if [ "$ALL" = 1 ]; then
    for p in home work shed; do
      uninstall_remove_profile "$p"
    done
  else
    uninstall_remove_profile "$profile"
  fi

  if [ "$REMOVE_SHARED" = 1 ]; then
    uninstall_say "shared files (no other profile is installed):"
    if [ -z "$PREFIXES" ] && [ -f "$HOME/.local/bin/pi-harness" ]; then
      uninstall_add_prefix "$HOME/.local"
    fi
    if [ -e "$HOME/.pi/harness" ]; then
      uninstall_say "  remove $HOME/.pi/harness"
      if [ "$DOIT" = 1 ]; then
        uninstall_rm "$HOME/.pi/harness"
      fi
    fi
    if [ -e "$HOME/.local/state/pi-harness" ]; then
      uninstall_say "  remove $HOME/.local/state/pi-harness"
      if [ "$DOIT" = 1 ]; then
        uninstall_rm "$HOME/.local/state/pi-harness"
      fi
    fi
    uninstall_remove_wrappers
    uninstall_remove_pi
    uninstall_remove_deps
    uninstall_restore_harness
  else
    if [ "$KEEP_REASON" = other-profile ]; then
      uninstall_say "shared files kept (another profile is still installed):"
    else
      uninstall_say "shared files kept (this profile is not installed):"
    fi
    uninstall_say "  $HOME/.pi/harness"
    uninstall_say "  $HOME/.local/state/pi-harness"
    uninstall_say "  prefix bin/pi-harness and the pinned pi, if install.sh wrote them"
    uninstall_say "  pass --all to remove every profile and these shared files"
  fi

  uninstall_keychain
  uninstall_list_backups

  if [ "$DOIT" = 1 ]; then
    uninstall_say "uninstall: done"
  else
    uninstall_say "uninstall: nothing removed (pass --yes to delete)"
  fi
  return 0
}

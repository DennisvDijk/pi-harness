#!/usr/bin/env bash
# Sourced by bin/pi-harness. Fast-forward the recorded clone and reinstall.

update_say() { printf '%s\n' "$*"; }
update_die() { printf '%s\n' "$*" >&2; exit 1; }

update_receipt() {
  local file="$1" key="$2" line val
  [ -f "$file" ] || return 1
  line=$(grep "^${key}=" "$file" 2>/dev/null | head -n 1 || true)
  [ -n "$line" ] || return 1
  val=${line#*=}
  case "$val" in
    \'*\') val=${val#\'}; val=${val%\'} ;;
    \$\'*\') eval "val=$val" ;;
    [A-Za-z0-9./_~:+@-]*) ;;
    *) return 1 ;;
  esac
  printf '%s\n' "$val"
}

update_main() {
  local receipt="$HOME/.pi/harness/installed-by-us.env"
  [ -f "$receipt" ] || update_die "pi-harness update: no install receipt at $receipt. Run ./install.sh from a clone first."
  local clone profile prefix sandbox use_mise
  clone=$(update_receipt "$receipt" CLONE_PATH || true)
  profile=$(update_receipt "$receipt" INSTALL_PROFILE || true)
  prefix=$(update_receipt "$receipt" INSTALL_PREFIX || true)
  sandbox=$(update_receipt "$receipt" INSTALL_SANDBOX || true)
  use_mise=$(update_receipt "$receipt" INSTALL_USE_MISE || true)
  [ -n "$clone" ] || update_die "pi-harness update: the receipt has no CLONE_PATH."
  [ -d "$clone/.git" ] || update_die "pi-harness update: $clone is not a git clone."
  if [ -n "$(git -C "$clone" status --porcelain)" ]; then
    update_die "pi-harness update: refusing, $clone has uncommitted changes."
  fi
  update_say "git pull --ff-only in $clone"
  if ! git -C "$clone" pull --ff-only; then
    update_die "pi-harness update: refusing, not a fast-forward."
  fi
  profile=${profile:-home}
  prefix=${prefix:-$HOME/.local}
  sandbox=${sandbox:-srt}
  local args=(--profile "$profile" --sandbox "$sandbox" --prefix "$prefix")
  [ "$use_mise" = 1 ] && args+=(--use-mise)
  bash "$clone/install.sh" "${args[@]}"
  bash "$clone/bin/pi-harness" doctor --security
  update_say "update: done"
}

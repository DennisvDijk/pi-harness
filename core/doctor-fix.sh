#!/usr/bin/env bash
# Sourced by bin/pi-harness. Repairs an install. Does not read or rewrite secrets.

fix_say() { printf '%s\n' "$*"; }
fix_die() { printf '%s\n' "$*" >&2; exit 1; }

fix_confirm() {
  if [ "${FIX_YES:-0}" = 1 ]; then
    fix_say "fix: $1"
    return 0
  fi
  if [ ! -t 0 ]; then
    fix_say "skip (pass --yes): $1"
    return 1
  fi
  printf '%s [y/N] ' "$1"
  local ans
  read -r ans || ans=""
  case "$ans" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

fix_receipt() { # file key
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

fix_reinstall() {
  local receipt="$1" clone profile prefix sandbox use_mise
  clone=$(fix_receipt "$receipt" CLONE_PATH || true)
  profile=$(fix_receipt "$receipt" INSTALL_PROFILE || true)
  prefix=$(fix_receipt "$receipt" INSTALL_PREFIX || true)
  sandbox=$(fix_receipt "$receipt" INSTALL_SANDBOX || true)
  use_mise=$(fix_receipt "$receipt" INSTALL_USE_MISE || true)
  [ -n "$clone" ] && [ -f "$clone/install.sh" ] || return 1
  profile=${profile:-home}
  prefix=${prefix:-$HOME/.local}
  sandbox=${sandbox:-srt}
  local args=(--profile "$profile" --sandbox "$sandbox" --prefix "$prefix" --no-deps)
  [ "$use_mise" = 1 ] && args+=(--use-mise)
  bash "$clone/install.sh" "${args[@]}"
}

# Used when versions.env is missing and the normal startup cannot continue.
doctor_fix_bootstrap() {
  local receipt="$HOME/.pi/harness/installed-by-us.env"
  [ -f "$receipt" ] || return 1
  FIX_YES=0
  local a
  for a in "$@"; do
    [ "$a" = --yes ] && FIX_YES=1
  done
  if [ ! -f "$HOME/.pi/harness/versions.env" ]; then
    if fix_confirm "versions.env is missing. Re-run the recorded install to restore harness files"; then
      fix_reinstall "$receipt" || return 1
    fi
  fi
  [ -f "$HOME/.pi/harness/versions.env" ]
}

doctor_fix() {
  local receipt="$HOME/.pi/harness/installed-by-us.env"
  FIX_YES=0
  local a
  for a in "$@"; do
    [ "$a" = --yes ] && FIX_YES=1
  done
  local clone="" profile="${PI_PROFILE:-home}" prefix="${HOME}/.local" sandbox="${PI_SANDBOX:-srt}" use_mise=0
  if [ -f "$receipt" ]; then
    clone=$(fix_receipt "$receipt" CLONE_PATH || true)
    profile=$(fix_receipt "$receipt" INSTALL_PROFILE || echo "$profile")
    prefix=$(fix_receipt "$receipt" INSTALL_PREFIX || echo "$prefix")
    sandbox=$(fix_receipt "$receipt" INSTALL_SANDBOX || echo "$sandbox")
    use_mise=$(fix_receipt "$receipt" INSTALL_USE_MISE || echo 0)
  fi
  [ -n "$clone" ] || clone="${ROOT:-}"

  if [ ! -f "$HOME/.pi/harness/versions.env" ] && [ -n "$clone" ] && [ -f "$clone/install.sh" ]; then
    if fix_confirm "versions.env is missing under ~/.pi/harness. Restore harness files from $clone"; then
      [ -f "$receipt" ] && fix_reinstall "$receipt" || bash "$clone/install.sh" --profile "$profile" --sandbox "$sandbox" --prefix "$prefix" --no-deps
    fi
  fi

  if [ "${PI_HARNESS_NIX:-}" != 1 ] && [ -f "$clone/core/install-deps.sh" ]; then
    if fix_confirm "Install or upgrade tools that are missing or older than the pin (mise if present, otherwise the checksummed downloads)"; then
      SRC="$clone"
      PREFIX="$prefix"
      DRY=0
      SANDBOX="$sandbox"
      PROFILE="$profile"
      USE_MISE="$use_mise"
      say() { fix_say "$*"; }
      # shellcheck disable=SC1090
      . "$clone/core/install-deps.sh"
      ensure_deps || true
      export PATH="${prefix}/bin:${PATH}"
    fi
  fi

  local got=""
  if command -v pi >/dev/null 2>&1; then
    got=$(pi --version 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)
  fi
  if [ -z "$got" ] || [ "$got" != "${PI_VERSION:-}" ]; then
    if fix_confirm "pi on PATH is ${got:-missing}; install pin ${PI_VERSION} into $prefix (this does not remove another pi elsewhere)"; then
      if command -v npm >/dev/null 2>&1; then
        npm install -g --prefix "$prefix" --ignore-scripts "@earendil-works/pi-coding-agent@${PI_VERSION}"
        export PATH="$prefix/bin:$PATH"
      else
        fix_say "npm is not on PATH. pi was not installed."
      fi
    fi
  fi

  local envf="$HOME/.pi/profiles/$profile/env.sh"
  if [ "$profile" = work ] && [ -f "$envf" ]; then
    if grep -q 'NODE_TLS_REJECT_UNAUTHORIZED=' "$envf"; then
      if fix_confirm "Remove NODE_TLS_REJECT_UNAUTHORIZED from $envf (TLS stays verified)"; then
        grep -v 'NODE_TLS_REJECT_UNAUTHORIZED=' "$envf" >"$envf.fix" || true
        mv "$envf.fix" "$envf"
      fi
    fi
    dotenv="$HOME/.pi/profiles/$profile/profile.env"
    if [ -f "$dotenv" ] && grep -q 'NODE_TLS_REJECT_UNAUTHORIZED=' "$dotenv"; then
      if fix_confirm "Remove NODE_TLS_REJECT_UNAUTHORIZED from $dotenv (TLS stays verified)"; then
        grep -v 'NODE_TLS_REJECT_UNAUTHORIZED=' "$dotenv" >"$dotenv.fix" || true
        mv "$dotenv.fix" "$dotenv"
      fi
    fi
    if ! grep -q 'NODE_USE_SYSTEM_CA=1' "$envf"; then
      if fix_confirm "Add NODE_USE_SYSTEM_CA=1 to $envf"; then
        printf '\nexport NODE_USE_SYSTEM_CA=1\n' >>"$envf"
      fi
    fi
  fi

  local rc line sourced=0
  line="[ -f \"\$HOME/.pi/profiles/${profile}/env.sh\" ] && . \"\$HOME/.pi/profiles/${profile}/env.sh\""
  for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
    if [ -f "$rc" ] && grep -q "profiles/${profile}/env.sh" "$rc"; then
      sourced=1
    fi
  done
  if [ "$sourced" = 0 ]; then
    rc="$HOME/.bashrc"
    if fix_confirm "Append a source of ~/.pi/profiles/${profile}/env.sh to $rc"; then
      touch "$rc"
      printf '\n# pi-harness\n%s\n' "$line" >>"$rc"
    fi
  fi
  fix_say "doctor --fix: done"
}

#!/usr/bin/env bash
# Sourced by bin/pi-harness. Fast-forward a git install, or fetch a release tarball.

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

update_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

update_verify_sums() {
  local tarball="$1" sums="$2" base want got
  base=$(basename "$tarball")
  want=$(grep -F "$base" "$sums" | awk '{print $1}' | head -n 1 || true)
  [ -n "$want" ] || update_die "pi-harness update: SHA256SUMS has no entry for $base"
  got=$(update_sha256 "$tarball")
  [ "$got" = "$want" ] || update_die "pi-harness update: checksum mismatch for $base"
  update_say "checksum ok $base"
}

update_reinstall() {
  local src="$1" profile="$2" prefix="$3" sandbox="$4" use_mise="$5" release_ver="$6"
  local args=(--profile "$profile" --sandbox "$sandbox" --prefix "$prefix")
  [ "$use_mise" = 1 ] && args+=(--use-mise)
  [ -n "$release_ver" ] && args+=(--from-release "$release_ver")
  bash "$src/install.sh" "${args[@]}"
  bash "$src/bin/pi-harness" doctor --security
}

update_from_git() {
  local clone="$1" target="$2" profile="$3" prefix="$4" sandbox="$5" use_mise="$6"
  [ -d "$clone/.git" ] || update_die "pi-harness update: $clone is not a git clone."
  if [ -n "$(git -C "$clone" status --porcelain)" ]; then
    update_die "pi-harness update: refusing, $clone has uncommitted changes."
  fi
  if [ "$target" = main ]; then
    update_say "git fetch origin main && git merge --ff-only origin/main in $clone"
    git -C "$clone" fetch origin main
    if ! git -C "$clone" merge --ff-only origin/main; then
      update_die "pi-harness update: refusing, not a fast-forward."
    fi
  else
    update_say "git checkout $target in $clone"
    git -C "$clone" fetch origin "tag ${target}" || git -C "$clone" fetch origin "$target"
    if ! git -C "$clone" checkout --detach "$target"; then
      update_die "pi-harness update: refusing, cannot check out $target."
    fi
  fi
  update_reinstall "$clone" "$profile" "$prefix" "$sandbox" "$use_mise" ""
}

update_curl() {
  local args=(-fsSL --retry 3 --proto '=https' --tlsv1.2)
  if [ -n "${NODE_EXTRA_CA_CERTS:-}" ] && [ -f "$NODE_EXTRA_CA_CERTS" ]; then
    args+=(--cacert "$NODE_EXTRA_CA_CERTS")
  elif [ -n "${CURL_CA_BUNDLE:-}" ] && [ -f "$CURL_CA_BUNDLE" ]; then
    args+=(--cacert "$CURL_CA_BUNDLE")
  fi
  curl "${args[@]}" "$@"
}

update_from_release() {
  local target="$1" profile="$2" prefix="$3" sandbox="$4" use_mise="$5"
  local ver tmp tarball sums repo
  repo="${PI_HARNESS_REPO:-DennisvDijk/pi-harness}"
  if [ "$target" = main ]; then
    if [ -n "${PI_HARNESS_RELEASE_DIR:-}" ]; then
      update_die "pi-harness update: set --to when PI_HARNESS_RELEASE_DIR is used."
    fi
    ver=$(update_curl "https://api.github.com/repos/${repo}/releases/latest" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')
    ver=${ver#v}
  else
    ver=${target#v}
  fi
  case "$ver" in
    [0-9]*.[0-9]*.[0-9]*) ;;
    *) update_die "pi-harness update: $target is not a version." ;;
  esac
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-update.XXXXXX")
  tarball="$tmp/pi-harness-${ver}.tar.gz"
  sums="$tmp/SHA256SUMS"
  if [ -n "${PI_HARNESS_RELEASE_DIR:-}" ]; then
    cp "${PI_HARNESS_RELEASE_DIR}/pi-harness-${ver}.tar.gz" "$tarball"
    cp "${PI_HARNESS_RELEASE_DIR}/SHA256SUMS" "$sums"
  else
    update_curl -o "$tarball" "https://github.com/${repo}/releases/download/v${ver}/pi-harness-${ver}.tar.gz"
    update_curl -o "$sums" "https://github.com/${repo}/releases/download/v${ver}/SHA256SUMS"
  fi
  update_verify_sums "$tarball" "$sums"
  tar -xzf "$tarball" -C "$tmp"
  update_reinstall "$tmp/pi-harness-${ver}" "$profile" "$prefix" "$sandbox" "$use_mise" "$ver"
  rm -rf "$tmp"
}

update_main() {
  local to="main"
  while [ $# -gt 0 ]; do
    case "$1" in
      --to) to="${2:?--to needs main or vX.Y.Z}"; shift ;;
      -h|--help)
        update_say "usage: pi-harness update [--to main|vX.Y.Z]"
        return 0
        ;;
      *) update_die "unknown argument: $1" ;;
    esac
    shift
  done
  local receipt="$HOME/.pi/harness/installed-by-us.env"
  [ -f "$receipt" ] || update_die "pi-harness update: no install receipt at $receipt. Run ./install.sh first."
  local source profile prefix sandbox use_mise clone
  source=$(update_receipt "$receipt" INSTALL_SOURCE || true)
  profile=$(update_receipt "$receipt" INSTALL_PROFILE || true)
  prefix=$(update_receipt "$receipt" INSTALL_PREFIX || true)
  sandbox=$(update_receipt "$receipt" INSTALL_SANDBOX || true)
  use_mise=$(update_receipt "$receipt" INSTALL_USE_MISE || true)
  clone=$(update_receipt "$receipt" CLONE_PATH || true)
  profile=${profile:-home}
  prefix=${prefix:-$HOME/.local}
  sandbox=${sandbox:-srt}
  if [ "$source" = release ] || { [ -z "$clone" ] && [ "$source" = release ]; }; then
    update_from_release "$to" "$profile" "$prefix" "$sandbox" "$use_mise"
  else
    [ -n "$clone" ] || update_die "pi-harness update: the receipt has no CLONE_PATH."
    update_from_git "$clone" "$to" "$profile" "$prefix" "$sandbox" "$use_mise"
  fi
  update_say "update: done"
}

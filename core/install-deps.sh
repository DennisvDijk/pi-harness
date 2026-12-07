#!/usr/bin/env bash
# Sourced by install.sh. Installs missing tools into $PREFIX (no sudo).
# macOS bash 3.2: no associative arrays, no mapfile.
# A tool already on PATH at an acceptable version is left alone and is not recorded.
# What this run installs is stored in DEP_* for uninstall.

have() { command -v "$1" >/dev/null 2>&1; }

dep_note_installed() {
  if [ -z "${INSTALLED_LIST:-}" ]; then INSTALLED_LIST=$1
  else INSTALLED_LIST="$INSTALLED_LIST, $1"; fi
}
dep_note_skip() {
  if [ -z "${SKIPPED_LIST:-}" ]; then SKIPPED_LIST=$1
  else SKIPPED_LIST="$SKIPPED_LIST, $1"; fi
}
dep_note_missing() {
  say "missing: $1"
}

# $1 >= $2, both dotted versions. Non-numeric suffixes are ignored.
semver_ge() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    n = split(a, A, /[^0-9]+/); m = split(b, B, /[^0-9]+/);
    for (i = 1; i <= 3; i++) {
      av = A[i] + 0; bv = B[i] + 0;
      if (av > bv) exit 0;
      if (av < bv) exit 1;
    }
    exit 0;
  }'
}

dep_semver() {
  printf '%s\n' "$1" | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true
}

dep_sha256() {
  if have sha256sum; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'
  fi
}

dep_apply_ca() {
  dep_ca=""
  if [ -n "${CURL_CA_BUNDLE:-}" ] && [ -f "$CURL_CA_BUNDLE" ]; then dep_ca=$CURL_CA_BUNDLE
  elif [ -n "${NODE_EXTRA_CA_CERTS:-}" ] && [ -f "$NODE_EXTRA_CA_CERTS" ]; then dep_ca=$NODE_EXTRA_CA_CERTS
  elif [ -n "${SSL_CERT_FILE:-}" ] && [ -f "$SSL_CERT_FILE" ]; then dep_ca=$SSL_CERT_FILE
  fi
  if [ -n "${NODE_EXTRA_CA_CERTS:-}" ] && [ -f "$NODE_EXTRA_CA_CERTS" ]; then
    [ -n "${SSL_CERT_FILE:-}" ] || export SSL_CERT_FILE="$NODE_EXTRA_CA_CERTS"
    [ -n "${REQUESTS_CA_BUNDLE:-}" ] || export REQUESTS_CA_BUNDLE="$NODE_EXTRA_CA_CERTS"
    [ -n "${PIP_CERT:-}" ] || export PIP_CERT="$NODE_EXTRA_CA_CERTS"
    [ -n "${CURL_CA_BUNDLE:-}" ] || export CURL_CA_BUNDLE="$NODE_EXTRA_CA_CERTS"
    [ -n "${GIT_SSL_CAINFO:-}" ] || export GIT_SSL_CAINFO="$NODE_EXTRA_CA_CERTS"
    [ -n "${NPM_CONFIG_CAFILE:-}" ] || export NPM_CONFIG_CAFILE="$NODE_EXTRA_CA_CERTS"
  fi
  export PIP_DISABLE_PIP_VERSION_CHECK=1
}

dep_curl() {
  if [ -n "${dep_ca:-}" ]; then
    curl -fsSL --retry 3 --retry-delay 2 --proto '=https' --tlsv1.2 --cacert "$dep_ca" "$@"
  else
    curl -fsSL --retry 3 --retry-delay 2 --proto '=https' --tlsv1.2 "$@"
  fi
}

dep_platform() {
  case "$(uname -s)" in
    Darwin) DEP_OS=darwin ;;
    Linux) DEP_OS=linux ;;
    *) DEP_OS=unknown ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64) DEP_ARCH=x64 ;;
    aarch64|arm64) DEP_ARCH=arm64 ;;
    *) DEP_ARCH=unknown ;;
  esac
}

# True when $1's version is present and >= $2.
dep_ok() {
  local cmd="$1" pin="$2" raw got
  have "$cmd" || return 1
  case "$cmd" in
    node) raw=$(node -p 'process.versions.node' 2>/dev/null || true) ;;
    jq) raw=$(jq --version 2>/dev/null || true) ;;
    shellcheck) raw=$(shellcheck --version 2>/dev/null || true) ;;
    semgrep) raw=$(semgrep --version 2>/dev/null || true) ;;
    gitleaks) raw=$(gitleaks version 2>/dev/null || true) ;;
    rg) raw=$(rg --version 2>/dev/null || true) ;;
    python3) raw=$(python3 -c 'import sys; print("%d.%d.%d"%sys.version_info[:3])' 2>/dev/null || true) ;;
    git) git --version >/dev/null 2>&1 && return 0; return 1 ;;
    ssh-keygen) ssh-keygen -h >/dev/null 2>&1 || command -v ssh-keygen >/dev/null 2>&1; return $? ;;
    *) raw=$($cmd --version 2>/dev/null || true) ;;
  esac
  [ -n "$pin" ] || return 0
  got=$(dep_semver "$raw")
  [ -n "$got" ] || return 1
  semver_ge "$got" "$pin"
}

dep_load_previous() {
  local file="$HOME/.pi/harness/installed-by-us.env" key line val
  [ -f "$file" ] || return 0
  for key in DEP_SRT DEP_GITLEAKS DEP_SEMGREP DEP_SHELLCHECK DEP_JQ DEP_RG DEP_NODE DEP_PYTHON DEP_GIT DEP_BWRAP DEP_SOCAT DEP_DOCKER DEP_COLIMA DEP_SBX DEP_SSH DEP_MISE; do
    line=$(grep "^${key}=" "$file" 2>/dev/null | head -n 1 || true)
    [ -n "$line" ] || continue
    val=${line#*=}
    case "$val" in
      \'*\') val=${val#\'}; val=${val%\'} ;;
      \$\'*\') eval "val=$val" ;;
      [A-Za-z0-9./_~:+@-]*) ;;
      *) continue ;;
    esac
    eval "$key=\$val"
  done
}

dep_prefix_ready() {
  if [ "$DRY" = 1 ]; then
    say "  would: mkdir -p $PREFIX/bin"
    return 0
  fi
  mkdir -p "$PREFIX/bin"
  PREFIX=$(cd "$PREFIX" && pwd)
  export PATH="$PREFIX/bin:$PATH"
}

# Download url, require sha256, leave the file at $3.
dep_fetch() {
  local url="$1" want="$2" dest="$3" got
  [ -n "$want" ] || return 1
  dep_curl "$url" -o "$dest" || return 1
  got=$(dep_sha256 "$dest") || return 1
  if [ "$got" != "$want" ]; then
    say "refusing $(basename "$dest"): sha256 $got does not match versions.env"
    return 1
  fi
}

dep_place_bin() {
  local src="$1" name="$2"
  if [ "$DRY" = 1 ]; then
    say "  would: install $name into $PREFIX/bin"
    return 0
  fi
  mkdir -p "$PREFIX/bin"
  cp "$src" "$PREFIX/bin/$name"
  chmod 755 "$PREFIX/bin/$name"
}

# Homebrew on macOS only, and only when the formula's stable version is >= pin (or pin is empty).
dep_brew() {
  local formula="$1" pin="$2" stable
  [ "$(uname -s)" = Darwin ] || return 1
  have brew || return 1
  if [ -n "$pin" ]; then
    stable=$(brew info "$formula" 2>/dev/null | grep -Eo 'stable [0-9]+\.[0-9]+\.[0-9]+' | awk '{print $2}' | head -n 1 || true)
    stable=$(dep_semver "$stable")
    if [ -z "$stable" ] || ! semver_ge "$stable" "$pin"; then
      return 1
    fi
  fi
  if [ "$DRY" = 1 ]; then
    say "  would: brew install $formula"
    return 0
  fi
  brew install "$formula"
}

dep_link_tree() {
  local name="$1" target="$2"
  if [ "$DRY" = 1 ]; then return 0; fi
  mkdir -p "$PREFIX/bin"
  ln -sfn "$target" "$PREFIX/bin/$name"
}

# --- individual tools -------------------------------------------------------

dep_install_jq() {
  local url sum name tmp
  dep_ok jq "${JQ_VERSION:-1.8.2}" && { dep_note_skip "jq"; return 0; }
  if ! have jq && dep_brew jq "${JQ_VERSION:-1.8.2}"; then
    [ "$DRY" = 1 ] || DEP_JQ="brew:jq"
    dep_note_installed "jq (Homebrew)"
    return 0
  fi
  case "${DEP_OS}_${DEP_ARCH}" in
    linux_x64) name=jq-linux-amd64; sum=${JQ_SHA256_LINUX_AMD64:-} ;;
    linux_arm64) name=jq-linux-arm64; sum=${JQ_SHA256_LINUX_ARM64:-} ;;
    darwin_x64) name=jq-macos-amd64; sum=${JQ_SHA256_DARWIN_AMD64:-} ;;
    darwin_arm64) name=jq-macos-arm64; sum=${JQ_SHA256_DARWIN_ARM64:-} ;;
    *) dep_note_missing "jq ${JQ_VERSION}. Unsupported CPU. Install it yourself: brew install jq"; return 0 ;;
  esac
  if [ "$DRY" = 1 ]; then dep_note_installed "jq ${JQ_VERSION}"; return 0; fi
  url="https://github.com/jqlang/jq/releases/download/jq-${JQ_VERSION}/${name}"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-jq.XXXXXX")
  if dep_fetch "$url" "$sum" "$tmp/jq" && dep_place_bin "$tmp/jq" jq; then
    DEP_JQ="bin:$PREFIX/bin/jq"
    dep_note_installed "jq ${JQ_VERSION}"
    rm -rf "$tmp"
    return 0
  fi
  rm -rf "$tmp"
  dep_note_missing "jq ${JQ_VERSION}. Install it yourself: brew install jq"
}

dep_install_git() {
  dep_ok git "" && { dep_note_skip "git"; return 0; }
  if dep_brew git ""; then
    [ "$DRY" = 1 ] || DEP_GIT="brew:git"
    dep_note_installed "git (Homebrew)"
    return 0
  fi
  if [ "$(uname -s)" = Darwin ]; then
    dep_note_missing "git. Install it yourself: xcode-select --install    or    brew install git"
  else
    dep_note_missing "git. Install it yourself: sudo apt-get install git"
  fi
}

dep_install_node() {
  local url sum osarch tmp dir
  dep_ok node "${NODE_MIN:-22.19.0}" && { dep_note_skip "node $(dep_semver "$(node -p 'process.versions.node' 2>/dev/null || true)")"; return 0; }
  case "${DEP_OS}_${DEP_ARCH}" in
    linux_x64) osarch=linux-x64; sum=${NODE_SHA256_LINUX_X64:-} ;;
    linux_arm64) osarch=linux-arm64; sum=${NODE_SHA256_LINUX_ARM64:-} ;;
    darwin_x64) osarch=darwin-x64; sum=${NODE_SHA256_DARWIN_X64:-} ;;
    darwin_arm64) osarch=darwin-arm64; sum=${NODE_SHA256_DARWIN_ARM64:-} ;;
    *) dep_note_missing "node ${NODE_VERSION}. Unsupported CPU. Install Node ${NODE_MIN} or newer from https://nodejs.org/"; return 0 ;;
  esac
  if [ "$DRY" = 1 ]; then dep_note_installed "node ${NODE_VERSION}"; return 0; fi
  url="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-${osarch}.tar.gz"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-node.XXXXXX")
  if ! dep_fetch "$url" "$sum" "$tmp/node.tgz"; then
    rm -rf "$tmp"
    dep_note_missing "node ${NODE_VERSION}. Install it yourself: https://nodejs.org/dist/v${NODE_VERSION}/"
    return 0
  fi
  mkdir -p "$PREFIX/opt"
  tar -xzf "$tmp/node.tgz" -C "$PREFIX/opt"
  dir="$PREFIX/opt/node-v${NODE_VERSION}-${osarch}"
  dep_link_tree node "$dir/bin/node"
  dep_link_tree npm "$dir/bin/npm"
  dep_link_tree npx "$dir/bin/npx"
  DEP_NODE="tree:$dir"
  dep_note_installed "node ${NODE_VERSION}"
  rm -rf "$tmp"
  export PATH="$PREFIX/bin:$PATH"
}

dep_install_python() {
  local url sum triple tmp
  # 3.10+ so the semgrep wheel and doctor's one-liner both run.
  dep_ok python3 "3.10.0" && { dep_note_skip "python3"; return 0; }
  if ! have python3 && dep_brew python@3.12 ""; then
    [ "$DRY" = 1 ] || DEP_PYTHON="brew:python@3.12"
    dep_note_installed "python3 (Homebrew)"
    hash -r 2>/dev/null || true
    return 0
  fi
  case "${DEP_OS}_${DEP_ARCH}" in
    linux_x64) triple=x86_64-unknown-linux-gnu; sum=${PYTHON_SHA256_LINUX_X64:-} ;;
    linux_arm64) triple=aarch64-unknown-linux-gnu; sum=${PYTHON_SHA256_LINUX_ARM64:-} ;;
    darwin_x64) triple=x86_64-apple-darwin; sum=${PYTHON_SHA256_DARWIN_X64:-} ;;
    darwin_arm64) triple=aarch64-apple-darwin; sum=${PYTHON_SHA256_DARWIN_ARM64:-} ;;
    *) dep_note_missing "python3. Install it yourself: brew install python@3.12"; return 0 ;;
  esac
  if [ "$DRY" = 1 ]; then dep_note_installed "python3 ${PYTHON_VERSION}"; return 0; fi
  url="https://github.com/astral-sh/python-build-standalone/releases/download/${PYTHON_RELEASE}/cpython-${PYTHON_VERSION}+${PYTHON_RELEASE}-${triple}-install_only_stripped.tar.gz"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-py.XXXXXX")
  if ! dep_fetch "$url" "$sum" "$tmp/py.tgz"; then
    rm -rf "$tmp"
    dep_note_missing "python3 ${PYTHON_VERSION}. Install it yourself: brew install python@3.12"
    return 0
  fi
  mkdir -p "$PREFIX/opt/python"
  tar -xzf "$tmp/py.tgz" -C "$PREFIX/opt/python"
  dep_link_tree python3 "$PREFIX/opt/python/python/bin/python3"
  DEP_PYTHON="tree:$PREFIX/opt/python"
  dep_note_installed "python3 ${PYTHON_VERSION}"
  rm -rf "$tmp"
  export PATH="$PREFIX/bin:$PATH"
}

dep_install_srt() {
  local got
  if [ "${SANDBOX:-srt}" != srt ]; then return 0; fi
  if have srt; then
    got=$(dep_semver "$(srt --version 2>/dev/null || true)")
    if [ -z "$got" ] || semver_ge "$got" "${SRT_VERSION:-0.0.83}"; then
      dep_note_skip "srt"
      return 0
    fi
  fi
  if ! have npm; then
    dep_note_missing "srt (sandbox-runtime). Install it yourself: npm i -g --prefix $PREFIX --ignore-scripts @anthropic-ai/sandbox-runtime@${SRT_VERSION}"
    return 0
  fi
  if [ "$DRY" = 1 ]; then dep_note_installed "srt ${SRT_VERSION}"; return 0; fi
  if [ -n "${SRT_INTEGRITY:-}" ]; then
    got=$(npm view "@anthropic-ai/sandbox-runtime@${SRT_VERSION}" dist.integrity 2>/dev/null || true)
    if [ -z "$got" ] || [ "$got" != "$SRT_INTEGRITY" ]; then
      dep_note_missing "srt ${SRT_VERSION}. npm integrity did not match versions.env. Install it yourself only after checking the pin."
      return 0
    fi
  fi
  if npm install -g --prefix "$PREFIX" --ignore-scripts "@anthropic-ai/sandbox-runtime@${SRT_VERSION}"; then
    DEP_SRT="npm:@anthropic-ai/sandbox-runtime"
    dep_note_installed "srt ${SRT_VERSION}"
    export PATH="$PREFIX/bin:$PATH"
  else
    dep_note_missing "srt ${SRT_VERSION}. Install it yourself: npm i -g --prefix $PREFIX --ignore-scripts @anthropic-ai/sandbox-runtime@${SRT_VERSION}"
  fi
}

dep_install_gitleaks() {
  local url sum asset tmp
  dep_ok gitleaks "${GITLEAKS_VERSION:-8.30.1}" && { dep_note_skip "gitleaks"; return 0; }
  if ! have gitleaks && dep_brew gitleaks "${GITLEAKS_VERSION:-8.30.1}"; then
    [ "$DRY" = 1 ] || DEP_GITLEAKS="brew:gitleaks"
    dep_note_installed "gitleaks (Homebrew)"
    return 0
  fi
  case "${DEP_OS}_${DEP_ARCH}" in
    linux_x64) asset="linux_x64"; sum=${GITLEAKS_SHA256_AMD64:-} ;;
    linux_arm64) asset="linux_arm64"; sum=${GITLEAKS_SHA256_ARM64:-} ;;
    darwin_x64) asset="darwin_x64"; sum=${GITLEAKS_SHA256_DARWIN_X64:-} ;;
    darwin_arm64) asset="darwin_arm64"; sum=${GITLEAKS_SHA256_DARWIN_ARM64:-} ;;
    *) dep_note_missing "gitleaks ${GITLEAKS_VERSION}. Unsupported CPU. Install it yourself: brew install gitleaks"; return 0 ;;
  esac
  if [ "$DRY" = 1 ]; then dep_note_installed "gitleaks ${GITLEAKS_VERSION}"; return 0; fi
  url="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_${asset}.tar.gz"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-gl.XXXXXX")
  if dep_fetch "$url" "$sum" "$tmp/gl.tgz" && tar -xzf "$tmp/gl.tgz" -C "$tmp" gitleaks && dep_place_bin "$tmp/gitleaks" gitleaks; then
    DEP_GITLEAKS="bin:$PREFIX/bin/gitleaks"
    dep_note_installed "gitleaks ${GITLEAKS_VERSION}"
    rm -rf "$tmp"
    return 0
  fi
  rm -rf "$tmp"
  dep_note_missing "gitleaks ${GITLEAKS_VERSION}. Install it yourself: brew install gitleaks"
}

dep_install_shellcheck() {
  local url sum plat tmp found
  dep_ok shellcheck "${SHELLCHECK_VERSION:-0.11.0}" && { dep_note_skip "shellcheck"; return 0; }
  if ! have shellcheck && dep_brew shellcheck "${SHELLCHECK_VERSION:-0.11.0}"; then
    [ "$DRY" = 1 ] || DEP_SHELLCHECK="brew:shellcheck"
    dep_note_installed "shellcheck (Homebrew)"
    return 0
  fi
  case "${DEP_OS}_${DEP_ARCH}" in
    linux_x64) plat=linux.x86_64; sum=${SHELLCHECK_SHA256_LINUX_X64:-} ;;
    linux_arm64) plat=linux.aarch64; sum=${SHELLCHECK_SHA256_LINUX_ARM64:-} ;;
    darwin_x64) plat=darwin.x86_64; sum=${SHELLCHECK_SHA256_DARWIN_X64:-} ;;
    darwin_arm64) plat=darwin.aarch64; sum=${SHELLCHECK_SHA256_DARWIN_ARM64:-} ;;
    *) dep_note_missing "shellcheck ${SHELLCHECK_VERSION}. Unsupported CPU. Install it yourself: brew install shellcheck"; return 0 ;;
  esac
  if [ "$DRY" = 1 ]; then dep_note_installed "shellcheck ${SHELLCHECK_VERSION}"; return 0; fi
  url="https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.${plat}.tar.xz"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-sc.XXXXXX")
  if ! dep_fetch "$url" "$sum" "$tmp/sc.tar.xz"; then
    rm -rf "$tmp"
    dep_note_missing "shellcheck ${SHELLCHECK_VERSION}. Install it yourself: brew install shellcheck"
    return 0
  fi
  tar -xf "$tmp/sc.tar.xz" -C "$tmp"
  found=$(find "$tmp" -type f -name shellcheck | head -n 1 || true)
  if [ -n "$found" ] && dep_place_bin "$found" shellcheck; then
    DEP_SHELLCHECK="bin:$PREFIX/bin/shellcheck"
    dep_note_installed "shellcheck ${SHELLCHECK_VERSION}"
    rm -rf "$tmp"
    return 0
  fi
  rm -rf "$tmp"
  dep_note_missing "shellcheck ${SHELLCHECK_VERSION}. Install it yourself: brew install shellcheck"
}

dep_install_rg() {
  local url sum target tmp found
  # srt on macOS shells out to rg. Install it whenever it is missing.
  dep_ok rg "${RG_VERSION:-14.1.1}" && { dep_note_skip "ripgrep"; return 0; }
  if ! have rg && dep_brew ripgrep "${RG_VERSION:-14.1.1}"; then
    [ "$DRY" = 1 ] || DEP_RG="brew:ripgrep"
    dep_note_installed "ripgrep (Homebrew)"
    return 0
  fi
  case "${DEP_OS}_${DEP_ARCH}" in
    linux_x64) target=x86_64-unknown-linux-musl; sum=${RG_SHA256_LINUX_X64:-} ;;
    linux_arm64) target=aarch64-unknown-linux-gnu; sum=${RG_SHA256_LINUX_ARM64:-} ;;
    darwin_x64) target=x86_64-apple-darwin; sum=${RG_SHA256_DARWIN_X64:-} ;;
    darwin_arm64) target=aarch64-apple-darwin; sum=${RG_SHA256_DARWIN_ARM64:-} ;;
    *) dep_note_missing "ripgrep ${RG_VERSION}. Install it yourself: brew install ripgrep"; return 0 ;;
  esac
  if [ "$DRY" = 1 ]; then dep_note_installed "ripgrep ${RG_VERSION}"; return 0; fi
  url="https://github.com/BurntSushi/ripgrep/releases/download/${RG_VERSION}/ripgrep-${RG_VERSION}-${target}.tar.gz"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-rg.XXXXXX")
  if ! dep_fetch "$url" "$sum" "$tmp/rg.tgz"; then
    rm -rf "$tmp"
    dep_note_missing "ripgrep ${RG_VERSION}. Install it yourself: brew install ripgrep"
    return 0
  fi
  tar -xzf "$tmp/rg.tgz" -C "$tmp"
  found=$(find "$tmp" -type f -name rg | head -n 1 || true)
  if [ -n "$found" ] && dep_place_bin "$found" rg; then
    DEP_RG="bin:$PREFIX/bin/rg"
    dep_note_installed "ripgrep ${RG_VERSION}"
    rm -rf "$tmp"
    return 0
  fi
  rm -rf "$tmp"
  dep_note_missing "ripgrep ${RG_VERSION}. Install it yourself: brew install ripgrep"
}

dep_install_semgrep() {
  local sum py tmp wheel
  dep_ok semgrep "${SEMGREP_VERSION:-1.188.0}" && { dep_note_skip "semgrep"; return 0; }
  if ! have semgrep && dep_brew semgrep "${SEMGREP_VERSION:-1.188.0}"; then
    [ "$DRY" = 1 ] || DEP_SEMGREP="brew:semgrep"
    dep_note_installed "semgrep (Homebrew)"
    return 0
  fi
  case "${DEP_OS}_${DEP_ARCH}" in
    linux_x64) sum=${SEMGREP_SHA256_LINUX_X64:-} ;;
    linux_arm64) sum=${SEMGREP_SHA256_LINUX_ARM64:-} ;;
    darwin_arm64) sum=${SEMGREP_SHA256_DARWIN_ARM64:-} ;;
    *)
      dep_note_missing "semgrep ${SEMGREP_VERSION}. No pinned wheel for this CPU. Install it yourself: brew install semgrep"
      return 0
      ;;
  esac
  if [ "$DRY" = 1 ]; then dep_note_installed "semgrep ${SEMGREP_VERSION}"; return 0; fi
  if ! have python3; then
    dep_note_missing "semgrep ${SEMGREP_VERSION}. python3 is required. Install it yourself: brew install semgrep"
    return 0
  fi
  py=$(command -v python3)
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-sem.XXXXXX")
  if ! "$py" -m pip download --disable-pip-version-check -d "$tmp" --only-binary=:all: "semgrep==${SEMGREP_VERSION}"; then
    rm -rf "$tmp"
    dep_note_missing "semgrep ${SEMGREP_VERSION}. Install it yourself: brew install semgrep"
    return 0
  fi
  wheel=$(find "$tmp" -type f -name "semgrep-${SEMGREP_VERSION}-*.whl" | head -n 1 || true)
  if [ -z "$wheel" ] || [ "$(dep_sha256 "$wheel")" != "$sum" ]; then
    say "refusing semgrep: wheel sha256 does not match versions.env"
    rm -rf "$tmp"
    dep_note_missing "semgrep ${SEMGREP_VERSION}. Install it yourself: brew install semgrep"
    return 0
  fi
  rm -rf "$PREFIX/opt/semgrep"
  if "$py" -m venv "$PREFIX/opt/semgrep" 2>/dev/null && "$PREFIX/opt/semgrep/bin/pip" install --disable-pip-version-check "$wheel"; then
    dep_link_tree semgrep "$PREFIX/opt/semgrep/bin/semgrep"
  else
    # Debian/Ubuntu often has python3 without ensurepip. --target does not need a venv.
    rm -rf "$PREFIX/opt/semgrep"
    mkdir -p "$PREFIX/opt/semgrep/pkgs"
    if ! "$py" -m pip install --disable-pip-version-check --no-index --find-links "$tmp" --target "$PREFIX/opt/semgrep/pkgs" "$wheel"; then
      rm -rf "$tmp" "$PREFIX/opt/semgrep"
      dep_note_missing "semgrep ${SEMGREP_VERSION}. Install it yourself: brew install semgrep"
      return 0
    fi
    # osemgrep execs "pysemgrep" from PATH. Both wrappers live in the tree so uninstall removes them.
    for pair in "semgrep semgrep.console_scripts.entrypoint" "pysemgrep semgrep.console_scripts.pysemgrep"; do
      name=${pair%% *}
      mod=${pair#* }
      cat >"$PREFIX/opt/semgrep/$name" <<EOF
#!/bin/sh
export PYTHONPATH="$PREFIX/opt/semgrep/pkgs\${PYTHONPATH:+:\$PYTHONPATH}"
exec $py -c 'from $mod import main; raise SystemExit(main())' "\$@"
EOF
      chmod 755 "$PREFIX/opt/semgrep/$name"
      dep_link_tree "$name" "$PREFIX/opt/semgrep/$name"
    done
  fi
  DEP_SEMGREP="tree:$PREFIX/opt/semgrep"
  dep_note_installed "semgrep ${SEMGREP_VERSION}"
  rm -rf "$tmp"
  export PATH="$PREFIX/bin:$PATH"
}

dep_install_ssh() {
  have ssh-keygen && { dep_note_skip "ssh-keygen"; return 0; }
  if dep_brew openssh ""; then
    [ "$DRY" = 1 ] || DEP_SSH="brew:openssh"
    dep_note_installed "openssh (Homebrew)"
    return 0
  fi
  if [ "$(uname -s)" = Darwin ]; then
    dep_note_missing "ssh-keygen. Install it yourself: brew install openssh"
  else
    dep_note_missing "ssh-keygen. Install it yourself: sudo apt-get install openssh-client"
  fi
}

dep_linux_pkg_note() {
  local cmd="$1" pkgs="$2"
  have "$cmd" && { dep_note_skip "$cmd"; return 0; }
  if [ "$(uname -s)" = Darwin ] && dep_brew "$1" ""; then
    return 0
  fi
  dep_note_missing "$cmd. Install it yourself: sudo apt-get install $pkgs"
}

dep_install_sandbox_extras() {
  case "${SANDBOX:-srt}" in
    srt)
      if [ "$(uname -s)" = Linux ]; then
        if ! have bwrap; then
          dep_note_missing "bubblewrap. Install it yourself: sudo apt-get install bubblewrap"
        else dep_note_skip "bubblewrap"; fi
        if ! have socat; then
          dep_note_missing "socat. Install it yourself: sudo apt-get install socat"
        else dep_note_skip "socat"; fi
      fi
      ;;
    bwrap)
      if ! have bwrap; then
        if [ "$(uname -s)" = Darwin ]; then
          dep_note_missing "bubblewrap. bwrap is a Linux tool. Use --sandbox srt on macOS."
        else
          dep_note_missing "bubblewrap. Install it yourself: sudo apt-get install bubblewrap"
        fi
      else dep_note_skip "bubblewrap"; fi
      ;;
    colima)
      if have colima && have docker; then
        dep_note_skip "colima"; dep_note_skip "docker"
      elif [ "$(uname -s)" = Darwin ] && have brew; then
        if [ "$DRY" = 1 ]; then
          say "  would: brew install colima docker"
          dep_note_installed "colima, docker (Homebrew)"
        else
          had_colima=0; have colima && had_colima=1
          had_docker=0; have docker && had_docker=1
          if brew install colima docker; then
            [ "$had_colima" = 0 ] && DEP_COLIMA="brew:colima"
            [ "$had_docker" = 0 ] && DEP_DOCKER="brew:docker"
            dep_note_installed "colima, docker (Homebrew)"
          else
            dep_note_missing "colima and docker. Install them yourself: brew install colima docker"
          fi
        fi
      else
        dep_note_missing "colima and docker. Install them yourself: brew install colima docker"
      fi
      ;;
    container)
      if have docker || have podman; then
        dep_note_skip "docker"
      elif [ "$(uname -s)" = Darwin ] && have brew; then
        if [ "$DRY" = 1 ]; then
          say "  would: brew install docker"
          dep_note_installed "docker (Homebrew)"
        elif brew install docker; then
          DEP_DOCKER="brew:docker"
          dep_note_installed "docker (Homebrew)"
        else
          dep_note_missing "docker. Install it yourself: brew install docker"
        fi
      else
        dep_note_missing "docker. Install it yourself: brew install docker"
      fi
      ;;
    sbx)
      if have sbx; then dep_note_skip "sbx"
      else dep_note_missing "sbx. Install it yourself: brew install docker/tap/sbx    then    sbx login"
      fi
      ;;
    openshell)
      if have openshell; then dep_note_skip "openshell"
      else dep_note_missing "openshell. Install the OpenShell CLI yourself, then re-run doctor."
      fi
      ;;
  esac
}

dep_read_sandbox() {
  local f
  [ -n "${PROFILE:-}" ] || return 0
  [ -n "${SANDBOX:-}" ] && return 0
  f="$SRC/profiles/$PROFILE/profile.json"
  [ -f "$f" ] || { SANDBOX=srt; return 0; }
  if have jq; then
    SANDBOX=$(jq -r '.sandbox' "$f")
  elif have python3; then
    SANDBOX=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sandbox"])' "$f")
  else
    SANDBOX=srt
  fi
}

# Tools mise.toml installs. herdr is lazy and is not in this list.
MISE_TOOLS="node python jq ripgrep shellcheck gitleaks semgrep npm:@anthropic-ai/sandbox-runtime"

dep_mise_version() {
  case "$1" in
    node) printf '%s\n' "${NODE_VERSION:-}" ;;
    python) printf '%s\n' "${PYTHON_VERSION:-}" ;;
    jq) printf '%s\n' "${JQ_VERSION:-}" ;;
    ripgrep) printf '%s\n' "${RG_VERSION:-}" ;;
    shellcheck) printf '%s\n' "${SHELLCHECK_VERSION:-}" ;;
    gitleaks) printf '%s\n' "${GITLEAKS_VERSION:-}" ;;
    semgrep) printf '%s\n' "${SEMGREP_VERSION:-}" ;;
    npm:@anthropic-ai/sandbox-runtime) printf '%s\n' "${SRT_VERSION:-}" ;;
    *) return 1 ;;
  esac
}

dep_use_mise() {
  if [ "${PI_HARNESS_NIX:-}" = 1 ]; then
    return 1
  fi
  if ! have mise; then
    if [ "${USE_MISE:-0}" = 1 ]; then
      dep_note_missing "mise. Falling back to pinned downloads. See https://mise.jdx.dev"
    fi
    return 1
  fi
  if [ ! -f "${SRC:-}/mise.toml" ]; then
    dep_note_missing "mise.toml is not in ${SRC:-the checkout}. Falling back to pinned downloads."
    return 1
  fi
  local ver missing="" t where
  for t in $MISE_TOOLS; do
    ver=$(dep_mise_version "$t")
    [ -n "$ver" ] || continue
    if ! mise where "${t}@${ver}" >/dev/null 2>&1; then
      if [ -z "$missing" ]; then missing="${t}@${ver}"
      else missing="${missing},${t}@${ver}"; fi
    fi
  done
  say "installing harness tools with mise ($(mise --version 2>/dev/null | head -n 1 || echo mise))"
  if [ "$DRY" = 1 ]; then
    say "  would: mise install (in $SRC)"
    dep_note_installed "mise tools"
    return 0
  fi
  if ! (cd "$SRC" && mise install); then
    dep_note_missing "mise install failed. Falling back to pinned downloads."
    return 1
  fi
  for t in $MISE_TOOLS; do
    where=$(mise where "$t" 2>/dev/null || true)
    if [ -n "$where" ] && [ -d "$where/bin" ]; then
      PATH="$where/bin:$PATH"
    fi
  done
  export PATH
  if [ -n "$missing" ]; then
    if [ -n "${DEP_MISE:-}" ]; then DEP_MISE="${DEP_MISE},$missing"
    else DEP_MISE=$missing; fi
    dep_note_installed "mise ($missing)"
  else
    dep_note_skip "mise tools already installed"
  fi
  INSTALL_USE_MISE=1
  return 0
}

ensure_deps() {
  INSTALLED_LIST=""
  SKIPPED_LIST=""
  dep_apply_ca
  dep_platform
  dep_load_previous
  dep_prefix_ready
  if dep_use_mise; then
    dep_install_git
    dep_install_ssh
    dep_read_sandbox
    dep_install_sandbox_extras
  else
    dep_install_git
    dep_install_jq
    dep_install_node
    dep_install_python
    dep_install_ssh
    dep_read_sandbox
    dep_install_rg
    dep_install_gitleaks
    dep_install_semgrep
    dep_install_shellcheck
    dep_install_srt
    dep_install_sandbox_extras
  fi
  say "installed: ${INSTALLED_LIST:-nothing new}"
  say "already present: ${SKIPPED_LIST:-nothing}"
  # install.sh writes these into the receipt. Referenced here so the assignments stay.
  : "${DEP_SRT-} ${DEP_GITLEAKS-} ${DEP_SEMGREP-} ${DEP_SHELLCHECK-} ${DEP_JQ-} ${DEP_RG-} ${DEP_NODE-} ${DEP_PYTHON-} ${DEP_GIT-} ${DEP_BWRAP-} ${DEP_SOCAT-} ${DEP_DOCKER-} ${DEP_COLIMA-} ${DEP_SBX-} ${DEP_SSH-} ${DEP_MISE-} ${INSTALL_USE_MISE-}"
}

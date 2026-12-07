#!/usr/bin/env bash
# Install the Pi trust harness.
#
#   ./install.sh --profile work --sandbox srt --prefix ~/.local
#   ./install.sh --dry-run       # show what would change
#   ./install.sh --uninstall --profile work --prefix ~/.local [--yes]
#   ./install.sh --project DIR   # add the project template to a repository
#   ./install.sh --workspace DIR # create a filesystem-first workspace (or add what is missing)
#
# ~/.pi/agent/settings.json is merged (your keys stay; on conflicts this config wins).
# ~/.pi/agent/models.json is never touched; models.example.json is placed next to it.

set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"
AGENT_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
HARNESS_DIR="$HOME/.pi/harness"
DRY=0
PROJECT=""
WORKSPACE=""
PROFILE=""
PREFIX="$HOME/.local"
PREFIX_SET=0
SANDBOX=""
UNINSTALL=0
YES=0
ALL=0
PURGE_SESSIONS=0
PURGE_SECRETS=0
RESTORE=0
NO_DEPS=0
USE_MISE=0
export USE_MISE
INSTALL_USE_MISE=0
FROM_RELEASE=""
PI_INSTALLED_THIS_RUN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --project) PROJECT="${2:?--project needs a directory}"; shift ;;
    --workspace) WORKSPACE="${2:?--workspace needs a directory}"; shift ;;
    --profile) PROFILE="${2:?--profile needs home|work|shed}"; shift ;;
    --prefix) PREFIX="${2:?--prefix needs a directory}"; PREFIX_SET=1; shift ;;
    --sandbox) SANDBOX="${2:?--sandbox needs srt|bwrap|container|colima|sbx|openshell}"; shift ;;
    --uninstall) UNINSTALL=1 ;;
    --yes) YES=1 ;;
    --all) ALL=1 ;;
    --purge-sessions) PURGE_SESSIONS=1 ;;
    --purge-secrets) PURGE_SECRETS=1 ;;
    --restore) RESTORE=1 ;;
    --no-deps) NO_DEPS=1 ;;
    --use-mise) USE_MISE=1 ;;
    --from-release) FROM_RELEASE="${2:?--from-release needs a version}"; shift ;;
    -h|--help)
      cat <<EOF
usage: ./install.sh [--profile home|work|shed] [--sandbox srt|bwrap|container|colima|sbx|openshell] [--prefix ~/.local] [--no-deps] [--use-mise]
       ./install.sh --uninstall --profile home|work|shed [--prefix DIR] [--yes] [--dry-run]
       ./install.sh --uninstall --all [--prefix DIR] [--yes]
       ./install.sh --project DIR
       ./install.sh --workspace DIR
       ./install.sh --dry-run
Profiles install into ~/.pi/profiles/<profile> so work and personal config never share a directory.
install.sh installs missing git, jq, Node, Python, srt, ripgrep, gitleaks, semgrep and shellcheck.
When mise is on PATH, or with --use-mise, it runs `mise install` from mise.toml.
Otherwise it downloads the pinned checksummed binaries. --no-deps skips that.
Colima and Docker are installed only for --sandbox colima when Homebrew is already on the Mac.
Uninstall prints a plan and deletes nothing until --yes. Sessions and the keychain item
pi-work-litellm stay unless you pass --purge-sessions or --purge-secrets.
EOF
      exit 0
      ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$UNINSTALL" = 1 ]; then
  if [ -n "$PROJECT" ] || [ -n "$WORKSPACE" ] || [ -n "$SANDBOX" ]; then
    echo "--uninstall cannot be combined with --project, --workspace, or --sandbox" >&2
    exit 2
  fi
  # A home-manager shell sets PI_HARNESS_NIX. This checkout command still removes
  # files install.sh wrote. The Nix wrapper itself refuses and tells you to drop the module.
  cmd=(bash "$SRC/bin/pi-harness" uninstall)
  [ -n "$PROFILE" ] && cmd+=(--profile "$PROFILE")
  [ "$PREFIX_SET" = 1 ] && cmd+=(--prefix "$PREFIX")
  [ "$DRY" = 1 ] && cmd+=(--dry-run)
  [ "$YES" = 1 ] && cmd+=(--yes)
  [ "$ALL" = 1 ] && cmd+=(--all)
  [ "$PURGE_SESSIONS" = 1 ] && cmd+=(--purge-sessions)
  [ "$PURGE_SECRETS" = 1 ] && cmd+=(--purge-secrets)
  [ "$RESTORE" = 1 ] && cmd+=(--restore)
  exec env -u PI_HARNESS_NIX "${cmd[@]}"
fi
if [ "$YES" = 1 ] || [ "$ALL" = 1 ] || [ "$PURGE_SESSIONS" = 1 ] || [ "$PURGE_SECRETS" = 1 ] || [ "$RESTORE" = 1 ]; then
  echo "--yes, --all, --purge-sessions, --purge-secrets and --restore require --uninstall" >&2
  exit 2
fi

# Load pins when present.
[ -f "$SRC/versions.env" ] && . "$SRC/versions.env"

say() { printf '%s\n' "$*"; }
run() { if [ "$DRY" = 1 ]; then say "  would: $*"; else "$@"; fi; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------- workspace mode
# Creates the workspace from workspace-template. Existing files are never overwritten: only
# missing ones are added, so this is safe to run on an existing notes repository.
# Needs only git; runs before the Pi dependency check.
if [ -n "$WORKSPACE" ]; then
  run mkdir -p "$WORKSPACE"
  if [ -d "$WORKSPACE" ]; then WS="$(cd "$WORKSPACE" && pwd)"; else WS="$WORKSPACE"; fi
  say "Workspace: $WS"
  NEW=0; [ -d "$WS/.git" ] || NEW=1
  added=0; kept=0
  while IFS= read -r rel; do
    if [ -e "$WS/$rel" ]; then kept=$((kept + 1)); [ "$(basename "$rel")" = .gitkeep ] || say "  exists, left alone: $rel"
    else run mkdir -p "$(dirname "$WS/$rel")"; run cp -p "$SRC/workspace-template/$rel" "$WS/$rel"; added=$((added + 1)); fi
  done < <(cd "$SRC/workspace-template" && find . -type f | sed 's|^\./||' | sort)
  say "  $added files added, $kept already present"
  if [ "$NEW" = 1 ]; then
    run git -C "$WS" init -q
    if [ "$DRY" = 0 ]; then
      git -C "$WS" add -A
      if git -C "$WS" commit -qm "workspace: initial layout from pi-harness" 2>/dev/null; then
        say "  git repository created with an initial commit (snapshots = git history)"
      else say "  git repository created; commit it yourself (git identity not set?)"; fi
    fi
  fi
  if [ "$DRY" = 0 ]; then
    EXCL="$(git -C "$WS" rev-parse --git-path info/exclude)"; case "$EXCL" in /*) ;; *) EXCL="$WS/$EXCL" ;; esac
    for p in .pi/evidence/ .pi/progress/ .pi/gate-waiver; do grep -qxF "$p" "$EXCL" 2>/dev/null || printf '%s\n' "$p" >>"$EXCL"; done
  fi
  say "Next:"
  say "  cd $WS && tools/lint && tools/index      # should pass on a fresh workspace"
  say "  pi                                        # approve project trust once, so .pi/trust.json is honoured"
  say "  Container instead: WORKSPACE_DIR=$WS docker compose -f ~/.pi/harness/container/compose.yaml run --rm pi"
  exit 0
fi

# ---------------------------------------------------------------- dependencies
if [ -z "$PROJECT" ]; then
  PROFILE="${PROFILE:-home}"
  case "$PROFILE" in home|work|shed) ;; *) say "unknown profile: $PROFILE"; exit 2 ;; esac
  AGENT_DIR="$HOME/.pi/profiles/$PROFILE/agent"
fi
if [ "$NO_DEPS" = 1 ]; then
  say "skipping dependency install (--no-deps)"
  if [ -z "$PROJECT" ] && [ -z "$SANDBOX" ]; then
    if have jq; then SANDBOX=$(jq -r '.sandbox' "$SRC/profiles/$PROFILE/profile.json")
    elif have python3; then SANDBOX=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sandbox"])' "$SRC/profiles/$PROFILE/profile.json")
    else SANDBOX=srt; fi
  fi
elif [ -z "$PROJECT" ]; then
  # shellcheck disable=SC1091
  . "$SRC/core/install-deps.sh"
  ensure_deps
fi
if ! have npm; then
  say "missing: npm (it ships with Node ${NODE_VERSION:-22.23.5}). pi was not installed."
fi
pi_semver() {
  # pi 1.8.0 prints "1.8.0". Keep the first semver if a build adds a banner.
  pi --version 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true
}
install_pinned_pi() {
  say "Installing Pi ${PI_VERSION} into $PREFIX with --ignore-scripts"
  if [ -n "${PI_INTEGRITY:-}" ] && have npm; then
    got=$(npm view "@earendil-works/pi-coding-agent@${PI_VERSION}" dist.integrity 2>/dev/null || true)
    if [ -n "$got" ] && [ "$got" != "$PI_INTEGRITY" ]; then
      say "refusing to install: npm integrity $got does not match versions.env"
      exit 1
    fi
  fi
  if [ "$DRY" = 0 ]; then
    mkdir -p "$PREFIX"
    npm install -g --prefix "$PREFIX" --ignore-scripts "@earendil-works/pi-coding-agent@${PI_VERSION}"
    PI_INSTALLED_THIS_RUN=1
  fi
  export PATH="$PREFIX/bin:$PATH"
}
if ! have npm; then
  :
elif ! have pi; then
  install_pinned_pi
else
  cur=$(pi_semver)
  if [ "$cur" != "${PI_VERSION}" ]; then
    say "pi on PATH is ${cur:-not a semver}; the pin is ${PI_VERSION}. Installing the pin into $PREFIX."
    install_pinned_pi
  else
    export PATH="$PREFIX/bin:$PATH"
  fi
fi
for t in git jq node npm pi; do
  have "$t" || say "still missing: $t (doctor or the gates will fail until it is on PATH)"
done

merge_settings() { # <existing> <ours> -> stdout
  jq -s '
    def uniq: reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end);
    . as $in
    | ($in[0] * $in[1])
    | reduce ("extensions", "skills", "prompts", "packages") as $k (.;
        if (($in[0][$k] // []) + ($in[1][$k] // [])) == [] then .
        else .[$k] = ((($in[0][$k] // []) + ($in[1][$k] // [])) | uniq) end)
  ' "$1" "$2"
}

# ---------------------------------------------------------------- project mode
if [ -n "$PROJECT" ]; then
  cd "$PROJECT"
  ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { say "$PROJECT is not a git repository"; exit 1; }
  cd "$ROOT"
  say "Project: $ROOT"
  run mkdir -p .pi
  if [ -f AGENTS.md ]; then say "  AGENTS.md exists: left alone (template: $SRC/project-template/AGENTS.md)"
  else run cp "$SRC/project-template/AGENTS.md" AGENTS.md; say "  + AGENTS.md (fill in the placeholders)"; fi
  if [ -f .pi/gates.sh ]; then say "  .pi/gates.sh exists: left alone"
  else run cp "$SRC/project-template/.pi/gates.sh" .pi/gates.sh; run chmod +x .pi/gates.sh; say "  + .pi/gates.sh"; fi
  if [ -f .pi/trust.json ]; then say "  .pi/trust.json exists: left alone"
  else run cp "$SRC/project-template/.pi/trust.json" .pi/trust.json; say "  + .pi/trust.json (replace the REPLACE host)"; fi
  EXCL="$(git rev-parse --git-path info/exclude)"
  for p in .pi/evidence/ .pi/progress/ .pi/gate-waiver; do
    grep -qxF "$p" "$EXCL" 2>/dev/null || { if [ "$DRY" = 1 ]; then say "  would exclude $p"; else printf '%s\n' "$p" >>"$EXCL"; fi; }
  done
  say "  personal state (.pi/evidence, .pi/progress, .pi/gate-waiver) excluded via .git/info/exclude"
  say "Next: fill in AGENTS.md and .pi/gates.sh, then commit AGENTS.md, .pi/gates.sh and .pi/trust.json."
  say "The first time you start pi in this repo, approve project trust so .pi/trust.json is honoured."
  exit 0
fi

# ---------------------------------------------------------------- user mode
TS=$(date +%Y%m%d-%H%M%S)
BACKUP="$HOME/.pi/backup-harness-$TS"
say "Installing into $AGENT_DIR and $HARNESS_DIR (backup of replaced files: $BACKUP)"
run mkdir -p "$AGENT_DIR" "$HARNESS_DIR" "$BACKUP"

backup() { # <path> <label>
  local orig
  [ -e "$1" ] || return 0
  run mkdir -p "$BACKUP/$2"
  run cp -R "$1" "$BACKUP/$2/"
  if [ "$DRY" = 0 ]; then
    if [ -d "$1" ]; then
      orig="$(cd "$1" && pwd)"
    else
      orig="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
    fi
    printf '%s\t%s\n' "$orig" "$2/$(basename "$1")" >>"$BACKUP/manifest.tsv"
  fi
}

replace_dir() { # <src> <dst>
  backup "$2" "$(basename "$(dirname "$2")")"
  if [ -e "$2" ]; then
    chmod u+w "$(dirname "$2")" 2>/dev/null || true
    chmod -R u+w "$2" 2>/dev/null || true
  fi
  run rm -rf "$2"
  run mkdir -p "$(dirname "$2")"
  run cp -R "$1" "$2"
}

# Harness-owned directories: replaced wholesale.
replace_dir "$SRC/core" "$HARNESS_DIR/core"
run chmod +x "$HARNESS_DIR"/core/*.sh
replace_dir "$SRC/test" "$HARNESS_DIR/test"
replace_dir "$SRC/project-template" "$HARNESS_DIR/project-template"
replace_dir "$SRC/workspace-template" "$HARNESS_DIR/workspace-template"
replace_dir "$SRC/container" "$HARNESS_DIR/container"
replace_dir "$SRC/profiles" "$HARNESS_DIR/profiles"
replace_dir "$SRC/sandbox" "$HARNESS_DIR/sandbox"
run cp "$SRC/selftest.sh" "$HARNESS_DIR/selftest.sh"
run cp "$SRC/versions.env" "$HARNESS_DIR/versions.env"
run cp "$SRC/VERSION" "$HARNESS_DIR/VERSION"
run mkdir -p "$PREFIX/bin"
run cp "$SRC/bin/pi-harness" "$PREFIX/bin/pi-harness"
run chmod +x "$PREFIX/bin/pi-harness"
if [ -f "$HARNESS_DIR/sandbox.json" ]; then say "  ~/.pi/harness/sandbox.json exists: left alone (your allowlist)"
else run cp "$SRC/harness/sandbox.json" "$HARNESS_DIR/sandbox.json"; fi
replace_dir "$SRC/agent/extensions/trust" "$AGENT_DIR/extensions/trust"

# Shared directories: only our files.
for kind in agents skills; do
  for f in "$SRC/agent/$kind"/*; do
    dst="$AGENT_DIR/$kind/$(basename "$f")"
    backup "$dst" "$kind"
    run mkdir -p "$AGENT_DIR/$kind"
    if [ -e "$dst" ]; then
      chmod u+w "$(dirname "$dst")" 2>/dev/null || true
      chmod -R u+w "$dst" 2>/dev/null || true
    fi
    run rm -rf "$dst"
    run cp -R "$f" "$dst"
  done
done

if [ -f "$AGENT_DIR/AGENTS.md" ] && ! cmp -s "$AGENT_DIR/AGENTS.md" "$SRC/agent/AGENTS.md"; then
  backup "$AGENT_DIR/AGENTS.md" root
  say "  ~/.pi/agent/AGENTS.md replaced; your previous version is in the backup. Merge anything personal back in."
fi
run cp "$SRC/agent/AGENTS.md" "$AGENT_DIR/AGENTS.md"

if [ -f "$AGENT_DIR/settings.json" ]; then
  backup "$AGENT_DIR/settings.json" root
  if [ "$DRY" = 0 ]; then
    merge_settings "$AGENT_DIR/settings.json" "$SRC/agent/settings.json" >"$AGENT_DIR/settings.json.new"
    mv "$AGENT_DIR/settings.json.new" "$AGENT_DIR/settings.json"
  fi
  say "  ~/.pi/agent/settings.json merged"
else
  run cp "$SRC/agent/settings.json" "$AGENT_DIR/settings.json"
fi
# Own + vendored first-party extensions (plan-mode, git-checkpoint, notify, todo, questionnaire).
for f in "$SRC/agent/extensions"/*; do
  name=$(basename "$f")
  [ "$name" = trust ] && continue
  dst="$AGENT_DIR/extensions/$name"
  backup "$dst" extensions
  if [ -e "$dst" ]; then
    chmod u+w "$(dirname "$dst")" 2>/dev/null || true
    chmod -R u+w "$dst" 2>/dev/null || true
  fi
  run rm -rf "$dst"
  run cp -R "$f" "$dst"
done

# Pinned community packages from our settings.json (exact versions, no auto-update).
for spec in $(jq -r '.packages[]? | select(type == "string")' "$SRC/agent/settings.json"); do
  if [ "$DRY" = 1 ]; then say "  would: pi install $spec"
  elif pi install "$spec" >/dev/null 2>&1; then say "  + $spec"
  else say "  ! pi install $spec failed: run it by hand"; fi
done

run cp "$SRC/agent/models.example.json" "$AGENT_DIR/models.example.json"
PROF_DIR="$HOME/.pi/profiles/$PROFILE"
if [ ! -f "$AGENT_DIR/models.json" ]; then
  run cp "$SRC/profiles/$PROFILE/models.json" "$AGENT_DIR/models.json"
  say "  models.json installed from profiles/$PROFILE (edit the REPLACE hosts; do not copy another profile's file)"
else
  say "  models.json exists: left alone"
fi
run mkdir -p "$PROF_DIR"
run cp "$SRC/profiles/$PROFILE/profile.json" "$PROF_DIR/profile.json"
run cp "$SRC/profiles/$PROFILE/sandbox.json" "$PROF_DIR/sandbox.json"
if [ "$DRY" = 0 ]; then
  chmod -R a-w "$AGENT_DIR/extensions" "$AGENT_DIR/skills" "$AGENT_DIR/agents" 2>/dev/null || true
  PREFIX_BIN="$(cd "$PREFIX" && pwd)/bin"
  cat >"$PROF_DIR/env.sh" <<EOF
# Generated by install.sh. Source this; do not share it with another profile.
export PI_PROFILE=$PROFILE
export PI_PROFILE_FILE=\$HOME/.pi/profiles/$PROFILE/profile.json
export PI_PROFILE_DIR=\$HOME/.pi/profiles/$PROFILE
export PI_CODING_AGENT_DIR=\$HOME/.pi/profiles/$PROFILE/agent
export PI_CODING_AGENT_SESSION_DIR=\$HOME/.pi/profiles/$PROFILE/sessions
export PI_HARNESS_STATE_DIR=\$HOME/.local/state/pi-harness
export PI_SANDBOX_FILE=\$HOME/.pi/profiles/$PROFILE/sandbox.json
export PI_SANDBOX=${SANDBOX}
export HARNESS_SHARE=\$HOME/.pi/harness
export HARNESS_CORE_DIR=\$HOME/.pi/harness/core
export PATH="${PREFIX_BIN}:\$PATH"
EOF
  case "$PROFILE" in
    work)
      cat >>"$PROF_DIR/env.sh" <<'EOF'
export PI_GATE_WAIVER=off
export PI_ATTEST_REQUIRED=1
export PI_TRUST_SANDBOX=required
export NODE_USE_SYSTEM_CA=1
EOF
      ;;
    shed)
      cat >>"$PROF_DIR/env.sh" <<'EOF'
export PI_GATE_WAIVER=off
export PI_ATTEST_REQUIRED=1
export PI_SANDBOX=container
export PI_TRUST_SANDBOX=off
EOF
      ;;
    *)
      cat >>"$PROF_DIR/env.sh" <<'EOF'
export PI_GATE_WAIVER=ask
export PI_TRUST_SANDBOX=required
EOF
      ;;
  esac
  prefix_abs="$(cd "$PREFIX" && pwd)"
  pi_flag=0
  if [ -f "$HARNESS_DIR/installed-by-us.env" ] && grep -q '^PI_INSTALLED_BY_US=1$' "$HARNESS_DIR/installed-by-us.env"; then
    pi_flag=1
  fi
  if [ "$PI_INSTALLED_THIS_RUN" = 1 ]; then
    pi_flag=1
  fi
  receipt_new="$HARNESS_DIR/installed-by-us.env.new"
  {
    printf 'PI_PREFIX=%q\n' "$prefix_abs"
    printf 'PI_INSTALLED_BY_US=%s\n' "$pi_flag"
    printf 'PI_VERSION=%q\n' "${PI_VERSION:-}"
    printf 'STATE_DIR=%q\n' "$HOME/.local/state/pi-harness"
    if [ -n "$FROM_RELEASE" ]; then
      printf 'INSTALL_SOURCE=%q\n' release
      printf 'RELEASE_VERSION=%q\n' "$FROM_RELEASE"
    else
      printf 'INSTALL_SOURCE=%q\n' git
      printf 'CLONE_PATH=%q\n' "$SRC"
    fi
    printf 'HARNESS_VERSION=%q\n' "$(tr -d '[:space:]' <"$SRC/VERSION")"
    printf 'INSTALL_PROFILE=%q\n' "$PROFILE"
    printf 'INSTALL_SANDBOX=%q\n' "${SANDBOX:-srt}"
    printf 'INSTALL_PREFIX=%q\n' "$prefix_abs"
    printf 'INSTALL_USE_MISE=%q\n' "${INSTALL_USE_MISE:-0}"
    key=""
    for key in DEP_SRT DEP_GITLEAKS DEP_SEMGREP DEP_SHELLCHECK DEP_JQ DEP_RG DEP_NODE DEP_PYTHON DEP_GIT DEP_BWRAP DEP_SOCAT DEP_DOCKER DEP_COLIMA DEP_SBX DEP_SSH DEP_MISE; do
      eval "val=\${$key-}"
      if [ -n "$val" ]; then
        printf '%s=%q\n' "$key" "$val"
      elif [ -f "$HARNESS_DIR/installed-by-us.env" ]; then
        line=$(grep "^${key}=" "$HARNESS_DIR/installed-by-us.env" 2>/dev/null | head -n 1 || true)
        [ -n "$line" ] && printf '%s\n' "$line"
      fi
    done
  } >"$receipt_new"
  mv "$receipt_new" "$HARNESS_DIR/installed-by-us.env"
  {
    printf 'PROFILE=%q\n' "$PROFILE"
    printf 'PI_PREFIX=%q\n' "$prefix_abs"
    printf 'BACKUP=%q\n' "$BACKUP"
  } >"$PROF_DIR/installed.env"
fi

say ""
say "Done ($PROFILE, sandbox ${SANDBOX:-srt}). Next:"
say "  1. source ~/.pi/profiles/$PROFILE/env.sh"
if [ "$PROFILE" = work ]; then
  say "  2. pi-harness setup work"
  say "  3. pi-harness doctor --security"
else
  say "  2. edit ~/.pi/profiles/$PROFILE/agent/models.json"
  say "  3. pi-harness doctor --security"
fi

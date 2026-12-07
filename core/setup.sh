#!/usr/bin/env bash
# Sourced by bin/pi-harness. Writes profile config. Never writes an API key to disk.

setup_usage() {
  cat <<'EOF'
usage: pi-harness setup work|home|shed [--yes]
       work:  --litellm-url URL --models a,b --git-host HOST [--key-stdin] [--ca system|FILE|none]
       home:  --inference-url URL --models NAME [--sandbox srt|bwrap|container|colima|sbx|openshell] [--yes]
       shed:  same as home (default sandbox is container)
The API key is read from the terminal (hidden) or --key-stdin and stored in the macOS
keychain item pi-work-litellm. It is not written to models.json or anywhere else on disk.
EOF
}

setup_say() { printf '%s\n' "$*"; }
setup_die() { printf '%s\n' "$*" >&2; exit 1; }

setup_have_gum() {
  command -v gum >/dev/null 2>&1 && [ -t 0 ] && [ "${SETUP_YES:-0}" != 1 ]
}

setup_confirm() {
  if [ "${SETUP_YES:-0}" = 1 ]; then
    return 0
  fi
  if setup_have_gum; then
    gum confirm "$1"
    return $?
  fi
  if [ ! -t 0 ]; then
    setup_say "not a terminal. Re-run with --yes to write this change."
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

setup_show_diff() {
  local dest="$1" tmp="$2" pager="${ROOT:-}/core/diff-pager.sh"
  if [ -x "$pager" ]; then
    if [ -f "$dest" ]; then diff -u "$dest" "$tmp" | "$pager" || true
    else diff -u /dev/null "$tmp" | "$pager" || true
    fi
    return 0
  fi
  if [ -f "$dest" ]; then diff -u "$dest" "$tmp" || true
  else diff -u /dev/null "$tmp" || true
  fi
}

setup_commit() { # dest tempfile label
  local dest="$1" tmp="$2" label="$3" backup
  if [ -f "$dest" ] && cmp -s "$dest" "$tmp"; then
    setup_say "unchanged: $dest"
    rm -f "$tmp"
    return 0
  fi
  setup_say "diff: $label"
  setup_show_diff "$dest" "$tmp"
  if setup_confirm "Write $dest?"; then
    backup="$HOME/.pi/backup-setup-${SETUP_TS}"
    mkdir -p "$backup"
    if [ -f "$dest" ]; then
      mkdir -p "$backup/$(dirname "${dest#"$HOME/.pi/"}")"
      cp -p "$dest" "$backup/${dest#"$HOME/.pi/"}"
      setup_say "backup: $backup/${dest#"$HOME/.pi/"}"
    fi
    mkdir -p "$(dirname "$dest")"
    mv "$tmp" "$dest"
    setup_say "wrote $dest"
  else
    rm -f "$tmp"
    setup_say "left $dest unchanged"
    return 1
  fi
}

setup_store_key() {
  local key=""
  if [ "${SETUP_KEY_STDIN:-0}" = 1 ]; then
    IFS= read -r key || true
  elif setup_have_gum; then
    key=$(gum input --password --prompt "LiteLLM API key (hidden, not stored on disk): ") || key=""
  elif [ -t 0 ]; then
    printf 'LiteLLM API key (hidden, not stored on disk): '
    read -rs key || true
    printf '\n'
  else
    setup_say "no API key given. Pass --key-stdin or run in a terminal. models.json keeps the keychain command."
    return 0
  fi
  if [ -z "$key" ]; then
    setup_say "empty API key. Not stored."
    return 0
  fi
  if [ "$(uname)" = Darwin ] && command -v security >/dev/null 2>&1; then
    security add-generic-password -U -s pi-work-litellm -a "${USER:-work}" -w "$key"
    setup_say "stored keychain item pi-work-litellm"
  else
    setup_say "macOS keychain is not available. The key was not written to disk or to a keychain."
  fi
  unset key
}

setup_render_work() {
  local models="$1" url="$2" git_host="$3" src_models="$4" src_profile="$5" out_models="$6" out_profile="$7"
  python3 - "$models" "$url" "$git_host" "$src_models" "$src_profile" "$out_models" "$out_profile" <<'PY'
import json, sys, urllib.parse
models_csv, url, git_host, src_models, src_profile, out_models, out_profile = sys.argv[1:]
names = [m.strip() for m in models_csv.split(",") if m.strip()]
if not names:
    sys.exit("setup: at least one model name is required")
host = urllib.parse.urlparse(url).hostname
if not host:
    sys.exit("setup: LiteLLM URL has no host")
models = json.load(open(src_models))
prov = models.setdefault("providers", {}).setdefault("company-litellm", {})
prov["name"] = prov.get("name") or "Company LiteLLM"
prov["baseUrl"] = url
prov["api"] = prov.get("api") or "openai-completions"
prov["apiKey"] = "!security find-generic-password -s pi-work-litellm -w"
prov["models"] = [{
    "id": name,
    "name": name,
    "reasoning": True,
    "input": ["text"],
    "contextWindow": 128000,
    "maxTokens": 16384,
} for name in names]
with open(out_models, "w") as fh:
    json.dump(models, fh, indent=2)
    fh.write("\n")
profile = json.load(open(src_profile))
profile["sandbox"] = profile.get("sandbox") or "srt"
allowed = [git_host]
profile["allowedRemoteSubstrings"] = allowed
denied = [d for d in profile.get("deniedRemoteSubstrings", []) if d != git_host]
profile["deniedRemoteSubstrings"] = denied
policy = profile.setdefault("modelPolicy", {})
policy["requireHostSubstrings"] = [host]
with open(out_profile, "w") as fh:
    json.dump(profile, fh, indent=2)
    fh.write("\n")
PY
}

setup_render_personal() {
  local url="$1" model="$2" sandbox="$3" src_models="$4" src_profile="$5" out_models="$6" out_profile="$7"
  python3 - "$url" "$model" "$sandbox" "$src_models" "$src_profile" "$out_models" "$out_profile" <<'PY'
import json, sys, urllib.parse
url, model, sandbox, src_models, src_profile, out_models, out_profile = sys.argv[1:]
host = urllib.parse.urlparse(url).hostname or ""
if not host:
    sys.exit("setup: inference URL has no host")
models = json.load(open(src_models))
prov = models.setdefault("providers", {}).setdefault("home-inference", {})
prov["name"] = "Home inference server (vLLM)"
prov["baseUrl"] = url
prov["api"] = prov.get("api") or "openai-completions"
prov["apiKey"] = "local"
models_list = prov.get("models") or [{}]
first = models_list[0] if models_list else {}
first["id"] = model
first["name"] = model
first.setdefault("reasoning", True)
first.setdefault("input", ["text"])
first.setdefault("contextWindow", 131072)
first.setdefault("maxTokens", 16384)
prov["models"] = [first]
with open(out_models, "w") as fh:
    json.dump(models, fh, indent=2)
    fh.write("\n")
profile = json.load(open(src_profile))
profile["sandbox"] = sandbox
profile["homeInference"] = True
profile["companyGateway"] = False
with open(out_profile, "w") as fh:
    json.dump(profile, fh, indent=2)
    fh.write("\n")
PY
}

setup_env_ca() {
  local envf="$1" spec="$2" mode ca_file tmp
  case "$spec" in
    system|none|"") mode=$spec ;;
    *) mode="file"; ca_file=$spec ;;
  esac
  [ -n "$mode" ] || mode=none
  tmp=$(mktemp)
  if [ -f "$envf" ]; then
    grep -v '^export NODE_TLS_REJECT_UNAUTHORIZED=' "$envf" | grep -v '^NODE_TLS_REJECT_UNAUTHORIZED=' >"$tmp" || true
  else
    printf '%s\n' "# Generated by pi-harness setup. Source this; do not share it with another profile." >"$tmp"
  fi
  case "$mode" in
    system)
      grep -q 'NODE_USE_SYSTEM_CA=1' "$tmp" || printf '%s\n' 'export NODE_USE_SYSTEM_CA=1' >>"$tmp"
      ;;
    file)
      grep -q 'NODE_USE_SYSTEM_CA=1' "$tmp" || printf '%s\n' 'export NODE_USE_SYSTEM_CA=1' >>"$tmp"
      grep -v '^export NODE_EXTRA_CA_CERTS=' "$tmp" >"$tmp.ca" || true
      mv "$tmp.ca" "$tmp"
      printf 'export NODE_EXTRA_CA_CERTS=%q\n' "$ca_file" >>"$tmp"
      ;;
    none|"")
      ;;
    *)
      setup_die "unknown --ca $mode (system, a PEM path, or none)"
      ;;
  esac
  if grep -q 'NODE_TLS_REJECT_UNAUTHORIZED=0' "$tmp"; then
    setup_die "refusing to leave TLS verification disabled"
  fi
  setup_commit "$envf" "$tmp" "env.sh" || true
  dotenv="${envf%/env.sh}/profile.env"
  if [ -f "$dotenv" ]; then
    # shellcheck disable=SC1091
    . "${ROOT:-}/core/profile-env.sh"
    case "$mode" in
      system)
        profile_dotenv_upsert "$dotenv" NODE_USE_SYSTEM_CA 1
        ;;
      file)
        profile_dotenv_upsert "$dotenv" NODE_USE_SYSTEM_CA 1
        profile_dotenv_upsert "$dotenv" NODE_EXTRA_CA_CERTS "$ca_file"
        ;;
    esac
    profile_env_reject_secrets "$dotenv" || setup_die "profile.env contains a secret assignment"
  fi
}

setup_prompt() {
  local label="$1" default="${2:-}" value=""
  if setup_have_gum; then
    if [ -n "$default" ]; then
      value=$(gum input --prompt "$label: " --placeholder "$default" --value "$default") || value=""
    else
      value=$(gum input --prompt "$label: " --placeholder "$label") || value=""
    fi
  else
    if [ -n "$default" ]; then
      printf '%s [%s]: ' "$label" "$default" >&2
    else
      printf '%s: ' "$label" >&2
    fi
    read -r value || value=""
  fi
  if [ -z "$value" ]; then
    printf '%s\n' "$default"
  else
    printf '%s\n' "$value"
  fi
}

setup_main() {
  local profile="" litellm="" models="" git_host="" inference="" sandbox="" ca="none"
  SETUP_YES=0
  SETUP_KEY_STDIN=0
  SETUP_TS=$(date +%Y%m%d-%H%M%S)
  while [ $# -gt 0 ]; do
    case "$1" in
      home|work|shed) profile="$1" ;;
      --yes) SETUP_YES=1 ;;
      --key-stdin) SETUP_KEY_STDIN=1 ;;
      --litellm-url) litellm="${2:?}"; shift ;;
      --models) models="${2:?}"; shift ;;
      --git-host) git_host="${2:?}"; shift ;;
      --inference-url) inference="${2:?}"; shift ;;
      --sandbox) sandbox="${2:?}"; shift ;;
      --ca) ca="${2:?}"; shift ;;
      -h|--help) setup_usage; return 0 ;;
      *) printf '%s\n' "unknown argument: $1" >&2; setup_usage >&2; return 2 ;;
    esac
    shift
  done
  case "$profile" in
    home|work|shed) ;;
    *) setup_usage >&2; return 2 ;;
  esac
  [ -n "${HOME:-}" ] && [ "$HOME" != / ] || setup_die "HOME is not set"
  local template_root="${ROOT:-}"
  [ -n "$template_root" ] || setup_die "pi-harness: no harness root. Run ./install.sh first."
  local prof="$HOME/.pi/profiles/$profile"
  local src_models src_profile
  if [ -f "$prof/agent/models.json" ]; then src_models="$prof/agent/models.json"
  else src_models="$template_root/profiles/$profile/models.json"; fi
  if [ -f "$prof/profile.json" ]; then src_profile="$prof/profile.json"
  else src_profile="$template_root/profiles/$profile/profile.json"; fi
  [ -f "$src_models" ] && [ -f "$src_profile" ] || setup_die "missing templates for $profile"

  if [ "$SETUP_YES" != 1 ] && [ ! -t 0 ]; then
    setup_die "setup needs a terminal, or --yes and the flags for this profile"
  fi

  local tmpdir
  tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/pi-setup.XXXXXX")
  case "$profile" in
    work)
      [ -n "$sandbox" ] || sandbox=srt
      if [ "$SETUP_YES" != 1 ]; then
        [ -n "$litellm" ] || litellm=$(setup_prompt "Company LiteLLM base URL (https://...)")
        [ -n "$models" ] || models=$(setup_prompt "Model names, comma-separated")
        [ -n "$git_host" ] || git_host=$(setup_prompt "Company git host (for allowedRemoteSubstrings)")
        if [ "$ca" = none ]; then
          ca=$(setup_prompt "Corporate CA: system, a PEM path, or none" "system")
        fi
      fi
      [ -n "$litellm" ] && [ -n "$models" ] && [ -n "$git_host" ] || setup_die "work setup needs --litellm-url, --models, and --git-host"
      case "$litellm" in
        https://*|http://*) ;;
        *) setup_die "LiteLLM URL must start with https:// or http://" ;;
      esac
      setup_render_work "$models" "$litellm" "$git_host" "$src_models" "$src_profile" "$tmpdir/models.json" "$tmpdir/profile.json"
      setup_commit "$prof/agent/models.json" "$tmpdir/models.json" "models.json" || true
      setup_commit "$prof/profile.json" "$tmpdir/profile.json" "profile.json" || true
      setup_env_ca "$prof/env.sh" "$ca"
      setup_store_key
      ;;
    home|shed)
      [ -n "$sandbox" ] || { [ "$profile" = shed ] && sandbox=container || sandbox=srt; }
      if [ "$SETUP_YES" != 1 ]; then
        [ -n "$inference" ] || inference=$(setup_prompt "Home inference server URL" "http://home-inference:8000/v1")
        [ -n "$models" ] || models=$(setup_prompt "Model name on that server")
      fi
      [ -n "$inference" ] && [ -n "$models" ] || setup_die "$profile setup needs --inference-url and --models"
      case "$inference" in
        https://*|http://*) ;;
        *) setup_die "inference URL must start with https:// or http://" ;;
      esac
      case "$sandbox" in
        srt|bwrap|container|colima|sbx|openshell) ;;
        *) setup_die "unknown sandbox: $sandbox" ;;
      esac
      setup_render_personal "$inference" "$models" "$sandbox" "$src_models" "$src_profile" "$tmpdir/models.json" "$tmpdir/profile.json"
      setup_commit "$prof/agent/models.json" "$tmpdir/models.json" "models.json" || true
      setup_commit "$prof/profile.json" "$tmpdir/profile.json" "profile.json" || true
      ;;
  esac
  rm -rf "$tmpdir"
  setup_say "setup $profile: done"
}

#!/usr/bin/env bash
# Content-free ntfy client for home and shed. Work cannot enable it.
# The official ntfy phone app does not decrypt age or libsodium payloads, so the
# body is only "agent NAME needs input id=UUID". No task text is sent.

ntfy_die() { printf '%s\n' "$*" >&2; exit 1; }

ntfy_url_ok() {
  local url="$1" host rest
  case "$url" in
    https://*) ;;
    *) return 1 ;;
  esac
  case "$url" in
    *'@'*) return 1 ;;
    *'?'*) return 1 ;;
  esac
  rest=${url#https://}
  host=${rest%%/*}
  host=${host%%:*}
  case "$host" in
    ""|*[!A-Za-z0-9.-]*|ntfy.sh|*.ntfy.sh) return 1 ;;
  esac
  case "$host" in
    *.ts.net) return 0 ;;
  esac
  python3 -c 'import ipaddress,sys
try:
    ip = ipaddress.ip_address(sys.argv[1])
except ValueError:
    sys.exit(1)
sys.exit(0 if ip in ipaddress.ip_network("100.64.0.0/10") else 1)' "$host"
}

ntfy_enabled() {
  local profile="$1"
  if [ -n "${NTFY_URL:-}${NTFY_TOKEN:-}${NTFY_PASSWORD:-}${PI_NTFY:-}" ]; then
    return 0
  fi
  [ -n "${HOME:-}" ] && [ -f "$HOME/.pi/profiles/$profile/ntfy.url" ]
}

ntfy_token() {
  local account="${USER:-ntfy}"
  if [ "$(uname -s)" = Darwin ] && command -v security >/dev/null 2>&1; then
    security find-generic-password -s pi-harness-ntfy -a "$account" -w
    return
  fi
  if command -v secret-tool >/dev/null 2>&1; then
    secret-tool lookup service pi-harness-ntfy username "$account"
    return
  fi
  printf '%s\n' "ntfy: no keychain tool. The token is not read from a file." >&2
  return 1
}

ntfy_curl() {
  local token="$1" body="$2" url="$3"
  local args=(--proto '=https' --tlsv1.2 --retry 3 --retry-delay 2 -fsS)
  if [ -n "${CURL_CA_BUNDLE:-}" ] && [ -f "$CURL_CA_BUNDLE" ]; then
    args+=(--cacert "$CURL_CA_BUNDLE")
  elif [ -n "${NODE_EXTRA_CA_CERTS:-}" ] && [ -f "$NODE_EXTRA_CA_CERTS" ]; then
    args+=(--cacert "$NODE_EXTRA_CA_CERTS")
  fi
  command curl "${args[@]}" \
    -H "Authorization: Bearer ${token}" \
    -H "Content-Type: text/plain; charset=utf-8" \
    --data-binary "$body" \
    "$url"
}

ntfy_store_token() {
  local token="$1" account="${USER:-ntfy}"
  if [ "$(uname -s)" = Darwin ] && command -v security >/dev/null 2>&1; then
    security add-generic-password -U -s pi-harness-ntfy -a "$account" -w "$token"
    return
  fi
  if command -v secret-tool >/dev/null 2>&1; then
    printf '%s' "$token" | secret-tool store --label "pi-harness ntfy" service pi-harness-ntfy username "$account"
    return
  fi
  printf '%s\n' "ntfy: no keychain tool. The token was not written to disk." >&2
  return 1
}

ntfy_send() {
  local profile="$1" agent="$2" url token id body dir
  case "$profile" in
    home|shed) ;;
    work) ntfy_die "ntfy: disabled for the work profile" ;;
    *) ntfy_die "ntfy: profile must be home or shed" ;;
  esac
  case "$agent" in
    [A-Za-z0-9_.-][A-Za-z0-9_.-]*) ;;
    *) ntfy_die "ntfy: agent name must be letters, digits, dot, underscore, or dash" ;;
  esac
  [ "${#agent}" -le 40 ] || ntfy_die "ntfy: agent name is too long"
  url=$(head -n 1 "$HOME/.pi/profiles/$profile/ntfy.url" 2>/dev/null || true)
  url=${url%$'\r'}
  ntfy_url_ok "$url" || ntfy_die "ntfy: URL must be https on a Tailscale name (*.ts.net or 100.64.0.0/10), with no userinfo and no query"
  token=$(ntfy_token) || ntfy_die "ntfy: token lookup failed"
  [ -n "$token" ] || ntfy_die "ntfy: empty token"
  id=$(python3 -c 'import uuid; print(uuid.uuid4())')
  body="agent ${agent} needs input id=${id}"
  dir="$HOME/.local/state/pi-harness/$profile"
  mkdir -p "$dir"
  chmod 700 "$dir"
  printf '%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$id" >>"$dir/notify-ids"
  chmod 600 "$dir/notify-ids"
  printf '%s\n' "$body"
  ntfy_curl "$token" "$body" "$url" >/dev/null
}

ntfy_doctor_line() {
  local profile="$1" url
  if [ "$profile" = work ]; then
    if ntfy_enabled work; then
      printf '%s\n' "ntfy is enabled for work"
      return 1
    fi
    printf '%s\n' "ntfy is not enabled for work"
    return 0
  fi
  if ! ntfy_enabled "$profile"; then
    printf '%s\n' "ntfy is not configured"
    return 0
  fi
  url=$(head -n 1 "$HOME/.pi/profiles/$profile/ntfy.url" 2>/dev/null || true)
  if ! ntfy_url_ok "$url"; then
    printf '%s\n' "ntfy URL is not an https Tailscale address"
    return 1
  fi
  printf '%s\n' "ntfy URL is an https Tailscale address"
  return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  cmd="${1:-}"
  shift || true
  case "$cmd" in
    send) ntfy_send "$@" ;;
    *) ntfy_die "usage: ntfy.sh send home|shed AGENT" ;;
  esac
fi

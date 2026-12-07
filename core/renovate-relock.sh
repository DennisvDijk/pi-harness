#!/usr/bin/env bash
# Refresh mise.lock after Renovate edits a pin. HTTPS only. No trust-policy bypass.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v mise >/dev/null 2>&1; then
  printf '%s\n' "mise is not on PATH; leaving mise.lock unchanged" >&2
  exit 0
fi
mise trust
mise lock

#!/usr/bin/env bash
# Restore the agent configuration from the read-only harness on every start, so anything the
# agent changed in its config during a previous run does not survive a restart.
# Writable state (sessions, project trust) lives in a separate volume.
set -eu
SRC="${PI_HARNESS_ROOT:-/opt/pi-harness}/agent"
DST="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
mkdir -p "$DST" "$(dirname "${PI_CODING_AGENT_SESSION_DIR:-$HOME/.pi/state/sessions}")"
for item in AGENTS.md settings.json agents extensions skills; do
  rm -rf "${DST:?}/$item"
  cp -R "$SRC/$item" "$DST/$item"
done
# models.json is the personal inject-gateway file. Work sets PI_MODELS_FILE=models.work.json
# (company LiteLLM only). models.env.json is the placeholder file for sbx/OpenShell.
MODELS="${PI_MODELS_FILE:-models.json}"
case "$MODELS" in */*|.*) echo "PI_MODELS_FILE must be a file name in $SRC" >&2; exit 2 ;; esac
cp "$SRC/$MODELS" "$DST/models.json"
# Core and sandbox allowlist are read from /opt directly (HARNESS_CORE_DIR).
mkdir -p "$HOME/.pi/harness" && ln -sfn "${PI_HARNESS_ROOT:-/opt/pi-harness}/sandbox.json" "$HOME/.pi/harness/sandbox.json"
exec "$@"

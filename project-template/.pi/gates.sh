#!/usr/bin/env bash
# Project quality gates. This file IS the definition of "done" for this repo:
# the trust extension runs `gates.sh fast` before the agent may finish, and the merge-ready
# skill runs `gates.sh full`. Exit 0 = pass, anything else = fail.
#
# Start from the auto-detected defaults and add what only this repo knows.
# The agent can only change this file with your confirmation, and diff-smells flags changes to it.
set -euo pipefail
MODE="${1:-fast}"
cd "$(git rev-parse --show-toplevel)"

# 1. Auto-detected checks (lint/typecheck/tests per language, + secrets/SAST/smells in full mode).
"${HARNESS_CORE_DIR:-$HOME/.pi/harness/core}/run-gates.sh" --defaults "$MODE"

# 2. Repo-specific checks. Examples, uncomment what applies:
# [ "$MODE" = full ] && uv run pytest -q -m integration
# [ "$MODE" = full ] && helm template charts/app -f charts/app/values-prd.yaml | kubeconform -strict -summary
# [ "$MODE" = full ] && uv run python scripts/check_openapi_in_sync.py
# [ "$MODE" = full ] && pnpm run build

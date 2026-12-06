#!/usr/bin/env bash
# Workspace quality gate: the run may not finish while the workspace conventions are broken.
set -euo pipefail
MODE="${1:-fast}"
cd "$(git rev-parse --show-toplevel)"
tools/lint
# Shell/code checks for changed tools (shellcheck etc.), plus secrets/SAST/smells in full mode.
"${HARNESS_CORE_DIR:-$HOME/.pi/harness/core}/run-gates.sh" --defaults "$MODE"

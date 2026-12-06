#!/usr/bin/env bash
# Example .pi/mutation.sh for a repo that wants diff-scoped mutation testing on `gates full`.
# Copy to the repo as .pi/mutation.sh and chmod +x. Exit non-zero when the score is below the bar.
# This file is not executed by the harness until a project opts in.
set -eu
echo "mutation example: install mutmut, stryker or cargo-mutants and scope them to the diff"
echo "PI_MUTATION=required makes a missing .pi/mutation.sh a full-gate failure"
exit 0

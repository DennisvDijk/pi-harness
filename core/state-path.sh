#!/usr/bin/env bash
# Print the host state directory for the repo in the current working directory.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
state_dir

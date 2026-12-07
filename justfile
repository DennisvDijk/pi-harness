set shell := ["bash", "-euo", "pipefail", "-c"]

# List the recipes
default:
    @just --list

# Work Mac: mise tools, install, setup, doctor --security
work:
    #!/usr/bin/env bash
    set -euo pipefail
    mise install
    prefix="${PREFIX:-$HOME/.local}"
    if [ -d .git ]; then
      ./install.sh --profile work --sandbox srt --prefix "$prefix"
    else
      ./install.sh --profile work --sandbox srt --prefix "$prefix" --from-release "$(tr -d '[:space:]' <VERSION)"
    fi
    # shellcheck disable=SC1091
    . "$HOME/.pi/profiles/work/env.sh"
    pi-harness setup work
    pi-harness doctor --security

# Personal Mac: mise tools, install, setup, doctor
home:
    #!/usr/bin/env bash
    set -euo pipefail
    mise install
    prefix="${PREFIX:-$HOME/.local}"
    if [ -d .git ]; then
      ./install.sh --profile home --sandbox srt --prefix "$prefix"
    else
      ./install.sh --profile home --sandbox srt --prefix "$prefix" --from-release "$(tr -d '[:space:]' <VERSION)"
    fi
    # shellcheck disable=SC1091
    . "$HOME/.pi/profiles/home/env.sh"
    pi-harness setup home
    pi-harness doctor

# Personal shed: container sandbox, setup, doctor --security
shed:
    #!/usr/bin/env bash
    set -euo pipefail
    mise install
    prefix="${PREFIX:-$HOME/.local}"
    if [ -d .git ]; then
      ./install.sh --profile shed --sandbox container --prefix "$prefix"
    else
      ./install.sh --profile shed --sandbox container --prefix "$prefix" --from-release "$(tr -d '[:space:]' <VERSION)"
    fi
    # shellcheck disable=SC1091
    . "$HOME/.pi/profiles/shed/env.sh"
    pi-harness setup shed
    pi-harness doctor --security

# Install one profile. Non-interactive. Example: just install work sandbox=srt prefix=$HOME/.local
install profile *args:
    #!/usr/bin/env bash
    set -euo pipefail
    profile="{{profile}}"
    sandbox=srt
    prefix="${PREFIX:-$HOME/.local}"
    # just 1.59 passes sandbox= and prefix= as positional strings. Parse them here.
    set -- {{args}}
    while [ $# -gt 0 ]; do
      arg=$1
      shift
      case "$arg" in
        sandbox=*) sandbox=${arg#sandbox=} ;;
        prefix=*) prefix=${arg#prefix=} ;;
        *) echo "unknown install argument: $arg" >&2; exit 2 ;;
      esac
    done
    ./install.sh --profile "$profile" --sandbox "$sandbox" --prefix "$prefix"

# Run the setup wizard. Extra args are passed through, including --yes.
setup profile *args:
    #!/usr/bin/env bash
    set -euo pipefail
    envf="$HOME/.pi/profiles/{{profile}}/env.sh"
    if [ -f "$envf" ]; then
      # shellcheck disable=SC1090
      . "$envf"
    fi
    if command -v pi-harness >/dev/null 2>&1; then
      pi-harness setup {{profile}} {{args}}
    else
      bash bin/pi-harness setup {{profile}} {{args}}
    fi

# doctor, including --security when you pass it
doctor *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v pi-harness >/dev/null 2>&1; then
      pi-harness doctor {{args}}
    else
      bash bin/pi-harness doctor {{args}}
    fi

# doctor --fix. Pass --yes to skip the questions.
fix *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v pi-harness >/dev/null 2>&1; then
      pi-harness doctor --fix {{args}}
    else
      bash bin/pi-harness doctor --fix {{args}}
    fi

# Fast-forward the recorded clone, or fetch a release, then doctor --security
update *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v pi-harness >/dev/null 2>&1; then
      pi-harness update {{args}}
    else
      bash bin/pi-harness update {{args}}
    fi

# Print the harness version, profile, and whether an install receipt exists
status:
    #!/usr/bin/env bash
    set -euo pipefail
    if command -v pi-harness >/dev/null 2>&1; then
      pi-harness status
    else
      bash bin/pi-harness status
    fi

# Print the uninstall plan. Add --yes to delete.
[confirm("Continue uninstall? Without --yes this only prints the plan.")]
uninstall profile *args:
    #!/usr/bin/env bash
    set -euo pipefail
    prefix="${PREFIX:-$HOME/.local}"
    if [ -x "$prefix/bin/pi-harness" ]; then
      "$prefix/bin/pi-harness" uninstall --profile "{{profile}}" --prefix "$prefix" {{args}}
    else
      ./install.sh --uninstall --profile "{{profile}}" --prefix "$prefix" {{args}}
    fi

# Gate selftest against the pinned Pi in node_modules
selftest:
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="$PWD/node_modules/.bin:$PATH"
    export PI_PKG_DIR="${PI_PKG_DIR:-$PWD/node_modules/@earendil-works/pi-coding-agent}"
    bash selftest.sh ./core

# Render README and the docs. glow when it is installed, otherwise cat.
docs:
    #!/usr/bin/env bash
    set -euo pipefail
    files=(README.md docs/security.md docs/philosophy.md docs/work.md docs/threat-model.md)
    if command -v glow >/dev/null 2>&1; then
      for f in "${files[@]}"; do
        glow "$f"
      done
    else
      printf '%s\n' "glow is not installed. Showing the markdown as text."
      for f in "${files[@]}"; do
        printf '\n# %s\n\n' "$f"
        cat "$f"
      done
    fi

# shellcheck the scripts CI checks
lint:
    shellcheck -S warning core/*.sh bin/pi-harness sandbox/bwrap-run.sh sandbox/work-shed/up.sh install.sh selftest.sh test/security.sh test/prefix-install.sh test/uninstall.sh test/versions-sync.sh test/setup-work.sh test/doctor-fix.sh test/update.sh test/update-release.sh test/release-tarball.sh test/work-restrictions.sh evals/run.sh core/release.sh core/release-tarball.sh

# The CI suite
test: lint
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="$PWD/node_modules/.bin:$PATH"
    export PI_PKG_DIR="${PI_PKG_DIR:-$PWD/node_modules/@earendil-works/pi-coding-agent}"
    bash test/versions-sync.sh
    bash test/work-restrictions.sh
    bash selftest.sh ./core
    bash evals/run.sh
    bash bin/pi-harness doctor --repo
    bash test/prefix-install.sh
    bash test/uninstall.sh
    bash test/setup-work.sh
    bash test/doctor-fix.sh
    bash test/update.sh
    bash test/update-release.sh
    bash test/release-tarball.sh

# Bump VERSION and CHANGELOG, commit, and push an annotated tag
[confirm("Commit, tag, and push {{version}}? The release workflow publishes the tarball.")]
release version:
    bash core/release.sh "{{version}}"

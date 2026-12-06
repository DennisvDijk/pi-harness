#!/usr/bin/env bash
# Start the local work shed on this Mac: Colima (VZ + Rosetta) if it is installed,
# otherwise explain the srt fallback. Does not touch a personal Tailscale shed.
set -eu
say() { printf '%s\n' "$*"; }
if [ "$(uname -s)" != Darwin ]; then
  say "The work shed helper targets the work Mac. On the personal Linux box use the shed profile and deploy/shed/."
  exit 0
fi
if ! command -v colima >/dev/null 2>&1 || ! command -v docker >/dev/null 2>&1; then
  say "Colima or the Docker CLI is not installed."
  say "No-admin fallback (Seatbelt, no Docker Desktop):"
  say "  ./install.sh --profile work --sandbox srt --prefix ~/.local"
  say "  source ~/.pi/profiles/work/env.sh && pi-harness doctor --security"
  say "When IT allows a local VM (no Docker Desktop license):"
  say "  brew install colima docker"
  say "  pi-harness shed up"
  exit 0
fi
if ! colima status >/dev/null 2>&1; then
  colima start --vm-type vz --vz-rosetta --mount-type virtiofs --cpu 4 --memory 8
fi
say "Colima is up (one Linux VM, vz + Rosetta). Each agent still gets its own worktree and compose project."
say "This is container isolation inside that VM, not a microVM per agent."
say "For a VM per container on macOS 26, see docs/adr/0006-work-shed-local.md (Apple container)."
say "Next: source ~/.pi/profiles/work/env.sh && docker compose -f container/compose.yaml ..."

#!/usr/bin/env bash
# Linux bubblewrap backend. Filesystem isolation plus no network unless PI_BWRAP_NET=1.
# Landlock is not a separate CLI here: OpenShell is the Landlock backend.
#   sandbox/bwrap-run.sh --repo DIR -- command...
set -eu
REPO=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=${2:?}; shift 2 ;;
    --) shift; break ;;
    *) echo "usage: bwrap-run.sh --repo DIR -- command..." >&2; exit 2 ;;
  esac
done
[ -n "$REPO" ] && [ -d "$REPO" ] || { echo "bwrap-run: --repo must be a directory" >&2; exit 2; }
command -v bwrap >/dev/null 2>&1 || { echo "bwrap-run: bubblewrap is not installed" >&2; exit 127; }
REPO=$(cd "$REPO" && pwd -P)
args=(
  --die-with-parent
  --unshare-user --unshare-pid --unshare-ipc --unshare-uts
  --proc /proc --dev /dev --tmpfs /tmp
  --bind "$REPO" /work --chdir /work
  --clearenv --setenv PATH /usr/bin:/bin --setenv HOME /tmp --setenv TMPDIR /tmp
)
if [ "${PI_BWRAP_NET:-0}" != 1 ]; then
  args+=(--unshare-net)
fi
for d in /usr /bin /lib /lib64; do
  [ -d "$d" ] && args+=(--ro-bind "$d" "$d")
done
exec bwrap "${args[@]}" -- "$@"

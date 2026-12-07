#!/bin/sh
# GIT_PAGER for profile env. delta reads a unified diff on stdin. cat is the fallback.
if command -v delta >/dev/null 2>&1; then
  exec delta
fi
exec cat

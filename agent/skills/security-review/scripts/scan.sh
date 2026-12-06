#!/usr/bin/env bash
# Run the approved, installed scanners read-only. Never installs anything.
#   scan.sh [path=.] [base-ref]     with base-ref: only files changed since it
set -u
TARGET="${1:-.}"; BASE="${2:-}"
cd "$TARGET" 2>/dev/null || { echo "no such path: $TARGET"; exit 2; }
have() { command -v "$1" >/dev/null 2>&1; }
FILES=""
if [ -n "$BASE" ] && git rev-parse --git-dir >/dev/null 2>&1; then
  FILES=$({ git diff --name-only "$BASE" --; git ls-files --others --exclude-standard; } | sort -u | while IFS= read -r f; do [ -f "$f" ] && printf '%s\n' "$f"; done)
  [ -n "$FILES" ] || { echo "no changed files vs $BASE"; exit 0; }
fi
section() { printf '\n== %s\n' "$1"; }
if have gitleaks; then
  section "gitleaks (secrets)"
  if [ -n "$BASE" ]; then git diff "$BASE" -- | gitleaks stdin --no-banner --redact --exit-code 0 2>&1 | tail -n 40
  else gitleaks dir . --no-banner --redact --exit-code 0 2>&1 | tail -n 40; fi
else section "gitleaks: not installed (skipped)"; fi
if have semgrep; then
  section "semgrep (${SEMGREP_CONFIG:-p/default})"
  # shellcheck disable=SC2086
  semgrep scan --config "${SEMGREP_CONFIG:-p/default}" --metrics=off --quiet --disable-version-check ${FILES:-.} 2>&1 | tail -n 80
else section "semgrep: not installed (skipped)"; fi
if have trivy; then
  section "trivy fs (vulnerabilities, misconfig)"
  trivy fs --quiet --scanners vuln,misconfig --skip-db-update . 2>&1 | tail -n 80
elif have osv-scanner; then
  section "osv-scanner (dependencies)"
  osv-scanner scan source -r . 2>&1 | tail -n 60
else section "trivy/osv-scanner: not installed (skipped)"; fi
have hadolint && ls Dockerfile* >/dev/null 2>&1 && { section "hadolint"; hadolint Dockerfile* 2>&1 | tail -n 40; }
echo; echo "Scanner output is a lead, not a verdict: confirm each hit in the code."

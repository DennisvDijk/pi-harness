#!/usr/bin/env bash
# Settle gate: the agent may not end its run while the fast quality gates fail.
# Input: JSON on stdin. Exit 2 + stderr = keep working; exit 0 (+ optional
# {"systemMessage": "..."} on stdout) = may stop.
#
# Waivers:
#   PI_GATE_WAIVER=off   ignore .pi/gate-waiver (unattended, container, work, shed). Default for those profiles.
#   PI_GATE_WAIVER=ask   (default on an interactive home session) a waiver file does nothing until a person
#                        confirms it. The host extension then passes waiverApproved:true (or PI_GATE_WAIVER_APPROVED=1).
#                        The agent cannot set that flag inside the sandboxed shell.
# State:
#   Recorded outside the repo. stateMode=external means the host extension owns the files and passes
#   lastPass/baseline/failCount in. A fingerprint planted in .git/agent-harness is never read.
#   On exit 2 in external mode the first stderr line is: GATE_STATE {"failCount":N,"fingerprint":"..."}

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

INPUT=$(cat)
[ "${AGENT_GATE:-on}" = off ] && exit 0

CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
if [ -n "$CWD" ]; then cd "$CWD" 2>/dev/null || true; fi
ROOT=$(repo_root) || exit 0
cd "$ROOT" || exit 0

MODE=$(printf '%s' "$INPUT" | jq -r '.stateMode // "local"' 2>/dev/null)
WAIVER_MODE="${PI_GATE_WAIVER:-ask}"
APPROVED=$(printf '%s' "$INPUT" | jq -r 'if .waiverApproved == true then "1" else empty end' 2>/dev/null)
[ "$APPROVED" != 1 ] && [ "${PI_GATE_WAIVER_APPROVED:-}" = 1 ] && APPROVED=1
# An off switch wins over a forged approval bit in the environment of a later hop.
[ "$WAIVER_MODE" = off ] && APPROVED=0

say_user() { jq -n --arg m "$1" '{systemMessage:$m}'; }

if [ "$MODE" = external ]; then
  LAST=$(printf '%s' "$INPUT" | jq -r '.lastPass // empty')
  BASELINE=$(printf '%s' "$INPUT" | jq -r '.baseline // empty')
  COUNT=$(printf '%s' "$INPUT" | jq -r '.failCount // 0')
else
  STATE=$(state_dir) || {
    say_user "QUALITY GATE NOT VERIFIED: gate state could not be created outside the repository."
    exit 0
  }
  LAST=$(cat "$STATE/last_pass" 2>/dev/null || true)
  BASELINE=$(cat "$STATE/session_baseline" 2>/dev/null || true)
  COUNT=$(cat "$STATE/fail_count" 2>/dev/null || echo 0)
fi

BASE=$(base_ref)
[ -z "$(changed_files "$BASE")" ] && exit 0
FP=$(fingerprint "$BASE")

[ -n "$LAST" ] && [ "$FP" = "$LAST" ] && exit 0
[ -n "$BASELINE" ] && [ "$FP" = "$BASELINE" ] && exit 0

if [ -s .pi/gate-waiver ]; then
  REASON=$(head -c 1500 .pi/gate-waiver)
  if [ "$WAIVER_MODE" = off ]; then
    echo "QUALITY GATE WAIVER IGNORED (PI_GATE_WAIVER=off). An agent-written waiver is not a pass." >&2
  elif [ "$APPROVED" = 1 ]; then
    if [ "$MODE" != external ]; then
      mkdir -p "$STATE/waivers"
      mv .pi/gate-waiver "$STATE/waivers/$(git rev-parse --short HEAD 2>/dev/null || echo x)-$$.txt" 2>/dev/null || rm -f .pi/gate-waiver
    fi
    # Do not record last_pass: a waiver is not a green gate, and the next real change must be checked.
    jq -n --arg m "QUALITY GATE WAIVED BY THE USER for this change. Reason given: ${REASON}" --arg fp "$FP" \
      '{systemMessage:$m,fingerprint:$fp,waived:true,failCount:0}'
    exit 0
  else
    {
      echo "A .pi/gate-waiver file is present but has not been confirmed by a person."
      echo "Unattended runs cannot waive. Remove the file and fix the gates."
      echo "Reason the agent wrote: ${REASON}"
    } >&2
    exit 2
  fi
fi

OUT=$("$HERE/run-gates.sh" fast 2>&1)
RC=$?

case "$COUNT" in ''|*[!0-9]*) COUNT=0 ;; esac

if [ "$RC" = 0 ]; then
  if [ "$MODE" = external ]; then
    jq -n --arg fp "$FP" '{fingerprint:$fp,failCount:0,passed:true}'
  else
    printf '%s\n' "$FP" >"$STATE/last_pass"
    rm -f "$STATE/fail_count"
  fi
  exit 0
fi

COUNT=$((COUNT + 1))
MAX="${AGENT_GATE_MAX_ATTEMPTS:-5}"

if [ "$COUNT" -gt "$MAX" ]; then
  MSG="QUALITY GATE STILL FAILING after $MAX attempts: this work is NOT done. Last result: $(printf '%s' "$OUT" | grep -E '^(FAIL|RESULT)' | head -n 8 | tr '\n' ' ')"
  if [ "$MODE" = external ]; then
    jq -n --arg m "$MSG" --arg fp "$FP" '{systemMessage:$m,fingerprint:$fp,failCount:0,gaveUp:true}'
  else
    rm -f "$STATE/fail_count"
    say_user "$MSG"
  fi
  exit 0
fi

if [ "$MODE" != external ]; then
  printf '%s\n' "$COUNT" >"$STATE/fail_count"
else
  echo "GATE_STATE $(jq -n --argjson c "$COUNT" --arg fp "$FP" '{failCount:$c,fingerprint:$fp}')" >&2
fi

{
  echo "Quality gate failed (attempt $COUNT/$MAX). The task is not done yet."
  echo "Fix the root cause. Do not weaken, skip or delete tests, assertions, lint or type rules, or the gate itself."
  if [ "$WAIVER_MODE" = off ]; then
    echo "Gate waivers are disabled in this profile. Do not write .pi/gate-waiver."
  else
    echo "If a failure clearly pre-dates your change, stop and ask the user. A waiver file is ignored until a person confirms it."
  fi
  echo
  printf '%s\n' "$OUT" | tail_bytes 8500
} >&2
exit 2

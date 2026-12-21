#!/bin/sh
# What an off line says (spec 009, "The line for runners"): SipNShip keeps why the line is off and when its rest ends,
# and words both (GET /v1/repos/{id}/queue/line). Said in the queue's log on every pass, on a batch's checks line
# (scripts/pr-checks.sh) and, past its rest, by the nightly audit (scripts/ci/line-audit.sh). Functions only; every
# one is silent and succeeds without SipNShip, without a sign-in, and when the service cannot be read.
# Run by itself (sh scripts/ci/queue/line-off.sh) it prints each off of the last week, oldest first, with its reason.

# line_off_read CIDIR: the service's lines, "say<TAB>words" and "overdue<TAB>words"; nothing while the line is not off.
# CIDIR is the folder that holds service-auth.sh.
line_off_read() {
  command -v service_sign_in >/dev/null 2>&1 || { [ -f "$1/service-auth.sh" ] && . "$1/service-auth.sh"; } || return 0
  service_sign_in || return 0
  printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s -f --max-time 5 -H @- "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/queue/line" 2>/dev/null | tr -d '\r' || true
}

# line_off_word KIND LINES: the words of KIND ("say" or "overdue") in LINES, or nothing. Pure.
line_off_word() {
  printf '%s\n' "${2:-}" | awk -F'\t' -v k="$1" '$1 == k { print $2; exit }'
}

# line_off_history LINES: every off the record holds, one a line. Pure.
line_off_history() {
  printf '%s\n' "${1:-}" | awk -F'\t' '$1 == "off" { print $2 }'
}

# line_off_say: the queue's own log, one line a pass while the line is off. Uses merge-queue.sh's $here and say.
line_off_say() {
  los_word=$(line_off_word say "$(line_off_read "$here")")
  [ -z "$los_word" ] || say "$los_word"
  return 0
}

# line_off_batch_say CIDIR PR: the same words under a batch's "Line:" line; nothing for any other change. The branch is
# read only when the line is off.
line_off_batch_say() {
  lobs_word=$(line_off_word say "$(line_off_read "$1")")
  [ -n "$lobs_word" ] || return 0
  case "$(gh api "repos/{owner}/{repo}/pulls/$2" --jq .head.ref 2>/dev/null | tr -d '\r')" in
    batch-*) printf '%s\n' "$lobs_word" ;;
  esac
  return 0
}

# Sourced, $0 is the caller's, so this runs only when the file itself is run.
case "$0" in
  */line-off.sh | line-off.sh)
    loh=$(line_off_history "$(line_off_read "$(dirname "$0")/..")")
    printf '%s\n' "${loh:-No off is on record, or SipNShip could not be read.}" ;;
esac

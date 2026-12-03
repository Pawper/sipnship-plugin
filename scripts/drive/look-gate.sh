#!/bin/sh
# The gate in front of every drive look, wake or press (#3362): `check` prints one line, "skip: WHY", "light: WHY"
# or "go: WHY"; `record` marks the look that just ended as quiet; `spent N` counts what a model look spent.
# The hour's budget reading is free (GitHub's rate_limit counts against nothing); the fingerprint is three
# conditional reads, which an unchanged project answers with a 304, also free. Nothing is read when the hour
# is nearly spent. A fingerprint that could not be read never skips a look.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/look-gate.sh" check|record|spent N
here=$(dirname "$0")
. "$here/look-gate-lib.sh"
. "$here/look-cache-lib.sh"
. "$here/../../hooks/scripts/budget-rest-lib.sh"
[ -z "${SIPNSHIP_DRIVE_TOKEN:-}" ] || export GH_TOKEN="$SIPNSHIP_DRIVE_TOKEN"
state=.scratch/drive/look-quiet.txt
now=${LOOK_GATE_NOW:-$(date +%s)}

# The newest-updated issue or pull request (a comment, label or push moves it), main's head and the newest
# workflow run, as one line; empty when any of the three cannot be read.
look_fingerprint() {
  lf_a=$(cond_get api 'repos/{owner}/{repo}/issues?state=all&sort=updated&direction=desc&per_page=1' --jq '.[0] | "\(.number) \(.updated_at)"' 2>/dev/null | tr -d '\r')
  lf_b=$(cond_get api 'repos/{owner}/{repo}/commits/main' --jq '.sha' 2>/dev/null | tr -d '\r')
  lf_c=$(cond_get api 'repos/{owner}/{repo}/actions/runs?per_page=1' --jq '.workflow_runs[0] | "\(.id) \(.status) \(.conclusion)"' 2>/dev/null | tr -d '\r')
  if [ -n "$lf_a" ] && [ -n "$lf_b" ] && [ -n "$lf_c" ]; then printf '%s|%s|%s\n' "$lf_a" "$lf_b" "$lf_c"; fi
}

# The issues and pull requests that moved since the last look that went ahead (#3364), one read, written for the
# plan, which answers from its kept copy what is not on the list. "all" when the list cannot be had, is long, or
# no earlier look is on record. The next window starts at this look.
look_changed_write() {
  lc_last=$(head -n 1 .scratch/drive/look-last.txt 2>/dev/null | tr -d '\r')
  mkdir -p .scratch/drive 2>/dev/null
  lc_items=all
  case "$lc_last" in
    ''|*[!0-9]*) ;;
    *) lc_iso=$(date -u -d "@$lc_last" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$lc_last" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)
       if [ -n "$lc_iso" ] && lc_got=$(gh api "repos/{owner}/{repo}/issues?state=all&since=$lc_iso&per_page=30" --jq 'if length >= 30 then "all" else ([.[].number | tostring] | join(" ")) end' 2>/dev/null); then lc_items=$(printf '%s' "$lc_got" | tr -d '\r'); fi ;;
  esac
  printf '%s\t%s\n' "$now" "$lc_items" > .scratch/drive/look-changed.txt
  printf '%s\n' "$now" > .scratch/drive/look-last.txt
}

case "${1:-check}" in
  check)
    # GitHub already refused a call and named its reset (#3572): wait for it, read nothing.
    ru=$(budget_refusal_until "$now")
    if [ -n "$ru" ]; then printf 'skip: %s\n' "$(budget_refusal_line "$ru" "$now")"; exit 0; fi
    rem=$(gh api rate_limit --jq '.resources.core.remaining' 2>/dev/null | tr -d '\r')
    spent=$(look_gate_drive_spent "$(budget_history_file)" "$now")
    fp=""
    case "$rem" in ''|*[!0-9]*) rem="" ;; esac
    if [ -z "$rem" ] || [ "$rem" -ge "${LOOK_GATE_STOP:-1000}" ]; then fp=$(look_fingerprint); fi
    prev=$(look_gate_state_read "$state")
    d=$(look_gate_decide "$(printf '%s' "$prev" | cut -f1)" "$fp" "$(printf '%s' "$prev" | cut -f2)" "$now" "$rem" "$spent")
    [ "$(printf '%s' "$d" | cut -f1)" != go ] || look_changed_write
    printf '%s: %s\n' "$(printf '%s' "$d" | cut -f1)" "$(printf '%s' "$d" | cut -f2)" ;;
  record)
    fp=$(look_fingerprint)
    mkdir -p "$(dirname "$state")" 2>/dev/null
    if [ -n "$fp" ]; then printf '%s\t%s\n' "$fp" "$now" > "$state"; else rm -f "$state" 2>/dev/null; fi ;;
  spent)
    case "${2:-}" in ''|*[!0-9]*|0) ;; *) budget_history_add N "$now" drive-look "$2" ;; esac ;;
esac
exit 0

#!/bin/sh
# The order a look reads the ready issues' comments in (#3876). Sourced by plan.sh.
#
# A look reads only so many issues' comments (plan-ready-lib.sh). Taken in the board's order (the most recently
# updated first) the same quiet issues would never have theirs read. So the issues asked for first in the next round
# lead, then the fixes for a failure on main (rank-lib.sh's order), then the rest by number, starting at a place the
# clock turns: a look keeps nothing between runs (its checkout is cleaned and the next look may run on another
# machine's folder), so the place comes from the ten-minute period it runs in, stepped by the golden ratio, which
# spreads the starting places of any run of looks evenly round the list, so over a few looks every ready issue's
# turn comes. Every ready issue is placed by every look, whatever its turn (#3955).

# plan_period: the ten-minute period of the clock (PLAN_PERIOD when set, for a test).
plan_period() {
  case "${PLAN_PERIOD:-}" in ''|*[!0-9]*) echo $(( $(date +%s) / 600 )) ;; *) echo "$PLAN_PERIOD" ;; esac
}

# plan_ready_order FACTS FIRST MAINFIX PERIOD
# FACTS' issue lines, the ready ones first in that order (FIRST and MAINFIX are space separated numbers), the rest by
# number starting at the place PERIOD gives, then every other issue line in FACTS' order. One process.
plan_ready_order() {
  printf '%s\n' "$1" | tr -d '\r' | PRO_FIRST=" $2 " PRO_FIX=" $3 " PRO_PERIOD=${4:-0} awk -F'\t' "$(labels_awk)"'
    $1 != "issue" { next }
    { label_facts($4) }
    st != "ready" || standing || red { other[++no] = $0; next }
    index(ENVIRON["PRO_FIRST"], " " $2 " ") { first[++nf] = $0; next }
    index(ENVIRON["PRO_FIX"], " " $2 " ") { fix[++nx] = $0; next }
    { k = ++nt; tail[k] = $0; tn[k] = $2 + 0 }
    END {
      for (i = 2; i <= nt; i++) { l = tail[i]; v = tn[i]; for (j = i - 1; j >= 1 && tn[j] > v; j--) { tail[j + 1] = tail[j]; tn[j + 1] = tn[j] } tail[j + 1] = l; tn[j + 1] = v }
      p = ENVIRON["PRO_PERIOD"] * 0.6180339887498949; p = p - int(p); s = (nt ? int(p * nt) : 0) + 1
      for (i = 1; i <= nf; i++) print first[i]
      for (i = 1; i <= nx; i++) print fix[i]
      for (i = 0; i < nt; i++) print tail[((s - 1 + i) % nt) + 1]
      for (i = 1; i <= no; i++) print other[i]
    }'
}

# plan_unread_verb: what this look did not do with the work in flight. A read cut because the plan was out of time
# did not fail, and is never said as one that did (#7250).
plan_unread_verb() {
  if command -v plan_late_now >/dev/null 2>&1 && [ "$(plan_late_now "$(plan_elapsed)")" = yes ]; then echo "ran short of time before it read"; else echo "could not read"; fi
}

# plan_unread_sized: the round's "sized" line when the work in flight could not be read (the drive issue's notes or the
# list of open pull requests): nothing is started, and the line that reaches the person says why, never a count of
# units the limit held back (#3876).
plan_unread_sized() {
  if [ "$(plan_unread_verb)" = "could not read" ]; then printf 'the notes of the work in flight could not be read, so nothing starts this time\n'
  else printf 'this look ran short of time before it read the work in flight, so nothing starts this time\n'; fi
}

# plan_unread_stall: the note's first line when the work in flight could not be read.
plan_unread_stall() {
  printf 'stall: this look %s what is already being worked on, so it starts nothing; the next look tries again\n' "$(plan_unread_verb)"
}

# plan_drive_read_word DRIVE_LINE COMMENTS: "yes" when the drive issue and its comments were read (or there is no drive
# issue), "no" when the lookup failed or a page of comments could not be read. Not read is never read as no comments: the
# started units, the asked issues and the round's start all come from them (#3876).
plan_drive_read_word() {
  case "$1" in lookup-failed*) echo no; return 0 ;; esac
  case "
$2
" in *"
$DRIVE_UNREAD_MARK
"*) echo no ;; *) echo yes ;; esac
}

# plan_may_settle DRIVE_READ: "yes" when the look may set In progress issues right (back to Ready, or waiting on the
# builder): the drive issue was read, the look has not reached its late mark and no read was left unmade. Otherwise
# nothing is freed and nothing is set right, since a claim or a round that could not be read is not no claim (#3876).
plan_may_settle() {
  [ "${1:-yes}" = yes ] || { echo no; return 0; }
  [ "$(issue_reads_late)" = no ] || { echo no; return 0; }
  [ "$(plan_late_now "$(plan_elapsed)")" = no ] || { echo no; return 0; }
  echo yes
}

# plan_settle_note: the plain line a look that set nothing right says.
plan_settle_note() {
  printf 'note: this look could not read everything it needs to tell whether an issue in progress is still worked on, so it left every issue in progress as it was\n'
}

# plan_keep_looked ROUND DRIVE_READ: ROUND, or when the drive issue could not be read ROUND with no start proposed at
# all, each issue it would have started held with the reason, and a note that says why: a start is never dropped without
# a line (#7121). A hold that names nothing it waits on is not carried into the next round (held-round-lib.sh).
plan_keep_looked() {
  pkl=$1
  if [ "${2:-yes}" != yes ]; then
    pkl=$(printf '%s\n' "$pkl" | awk -F'\t' -v verb="$(plan_unread_verb)" '
      !/^dispatch [0-9]/ { print; next }
      { n = $1; sub(/^dispatch /, "", n); k = split(n, id, " "); m = split($2, t, " \\| ")
        for (i = 1; i <= k; i++) printf "hold %s\t%s\tNot started: this look %s what is already being worked on; the next look tries again\n", id[i], (m == k ? t[i] : $2), verb }')
    pkl=$(add_release "$pkl" "note: $(plan_unread_sized)")
  fi
  printf '%s\n' "$pkl"
}

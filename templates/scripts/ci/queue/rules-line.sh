#!/bin/sh
# Pure rules for the runner line's lease (spec 009, "The line for runners").
# Loaded by scripts/ci/queue/line-lease.sh; nothing here calls git or gh.
#
# While SipNShip keeps the order of a repository's checks, the variable
# CI_LINE is "on" and a push starts nothing heavy; SipNShip renews
# CI_LINE_UNTIL (a time) each time it finds the line healthy. When that time
# passes with no renewal, the queue turns the switch off, so every push starts
# its own checks again with no person acting. A mark never stays for ever:
# a lease that cannot be read counts as run out, and a cleared lease is the
# word "none", never an empty value (GitHub refuses an empty variable).

# line_lease_lapsed UNTIL NOW: whether SipNShip's hold on the order has run out.
#   leave  UNTIL is empty or "none": no lease of SipNShip's (a person set the
#          switch by hand), so the queue leaves it alone
#   yes    UNTIL is a time at or before NOW (seconds since 1970), or a value
#          that is present but is not a date and time
#   no     UNTIL is a time after NOW
line_lease_lapsed() {
  lll_until=$(printf '%s' "${1:-}" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
  case "$lll_until" in ''|none) echo leave; return 0 ;; esac
  # Only a date and time is a lease: digits alone would be read as a time of day.
  case "$lll_until" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]*) ;; *) echo yes; return 0 ;; esac
  lll_at=$(date -u -d "$lll_until" +%s 2>/dev/null) || { echo yes; return 0; }
  case "$lll_at" in ''|*[!0-9-]*) echo yes; return 0 ;; esac
  if [ "$lll_at" -le "${2:-0}" ]; then echo yes; else echo no; fi
}

# line_run_stranded STATUS ATTEMPT JOBS: "yes" when a pull request's own CI
# run was left without its checks by the switch and may be run again once:
# it has ended, it is its first attempt (so a re-run that still read the old
# switch is never run again, and nothing loops), and its "classify" or
# "checks" job was skipped. JOBS is one "NAME<TAB>CONCLUSION" a line.
line_run_stranded() {
  if [ "${1:-}" != completed ] || [ "${2:-}" != 1 ]; then echo no; return 0; fi
  if printf '%s\n' "${3:-}" | tr -d '\r' | awk -F'\t' '($1 == "classify" || $1 == "checks") && $2 == "skipped" { f = 1 } END { exit !f }'; then
    echo yes
  else
    echo no
  fi
}

# line_give_back STATUS ATTEMPT JOBS GIVEN: what the queue does for one open
# change's newest own run once the switch is off, so none is left without its
# checks whether or not a run started again reads the switch afresh (the same
# rule as the service's, core runner-line-enter's giveBackOf). JOBS is one
# "NAME<TAB>CONCLUSION" a line; GIVEN is "yes" when its head already carries
# a "CI passed" status (its checks were started another way already).
#   rerun     its first run ended with its checks skipped: start it again,
#             and keep the lease until that run has ended
#   wait      a first run not ended yet with its checks skipped, or a run
#             started again that has not ended and whose checks have not said
#   dispatch  a run started again that ended with its checks skipped again (it
#             read the switch as it was): start its checks by dispatch, once
#   none      it has its checks, or never lost them
line_give_back() {
  lgb_jobs=$(printf '%s\n' "${3:-}" | tr -d '\r')
  lgb_skipped=no; lgb_said=no
  printf '%s\n' "$lgb_jobs" | awk -F'\t' '($1 == "classify" || $1 == "checks") && $2 == "skipped" { f = 1 } END { exit !f }' && lgb_skipped=yes
  printf '%s\n' "$lgb_jobs" | awk -F'\t' '($1 == "classify" || $1 == "checks") && $2 != "" && $2 != "skipped" { f = 1 } END { exit !f }' && lgb_said=yes
  if [ "${2:-1}" = 1 ]; then
    [ "$lgb_skipped" = yes ] || { echo none; return 0; }
    if [ "${1:-}" = completed ]; then echo rerun; else echo wait; fi
    return 0
  fi
  if [ "${1:-}" != completed ]; then
    if [ "$lgb_said" = yes ]; then echo none; else echo wait; fi
    return 0
  fi
  if [ "$lgb_skipped" = yes ] && [ "${4:-no}" != yes ]; then echo dispatch; else echo none; fi
}

# The queue's mark of the heads whose checks it started by dispatch under one
# hold of SipNShip's (the variable CI_LINE_GIVEN): "KEY HEAD HEAD ...", KEY
# the hold's lease with no spaces. A dispatched run says nothing on its head
# until a machine takes it, and a second dispatch would cancel the first and
# send the change to the back of GitHub's order, so a head in the mark is
# never sent again under the same hold; a mark from another hold is nothing.
# line_given_heads MARK UNTIL: the heads the mark holds for this hold. Pure.
line_given_heads() {
  lgh_key=$(printf '%s' "${2:-none}" | tr -d '\r' | tr -s ' \t' '__')
  printf '%s' "${1:-}" | tr -d '\r' | awk -v k="$lgh_key" 'NF && $1 == k { for (i = 2; i <= NF; i++) print $i }'
}
# line_given_mark MARK UNTIL HEAD...: the mark with HEADs added for this hold. Pure.
line_given_mark() {
  lgm_old=$(line_given_heads "${1:-}" "${2:-}" | tr '\n' ' ')
  lgm_key=$(printf '%s' "${2:-none}" | tr -d '\r' | tr -s ' \t' '__')
  shift 2
  printf '%s %s %s' "$lgm_key" "$lgm_old" "$*" | awk '{ o = $1; for (i = 2; i <= NF; i++) if (!s[$i]++) o = o " " $i; print o }'
}

# line_probe_warning: the words a person sees when the queue could not show it
# may change the repository's variables while SipNShip keeps the order of the
# checks; said once a queue run, never every round.
line_probe_warning() {
  echo "::warning title=The queue could not show it can hand the order of your checks back::SipNShip keeps the order of your checks now, and if it stopped, the queue would hand that order back to GitHub. The queue could not show it is allowed to. The project's owner can fix this: give the queue's own sign-in leave to change this project's variables."
}

# line_run_unended STATUS ATTEMPT JOBS: "yes" when a pull request's own first
# run has not ended yet but its "classify" or "checks" job was already
# skipped by the switch: it cannot be run again until it ends, so whoever
# gives the checks back keeps the lease until it has.
line_run_unended() {
  if [ "${1:-}" = completed ] || [ "${2:-}" != 1 ]; then echo no; return 0; fi
  if printf '%s\n' "${3:-}" | tr -d '\r' | awk -F'\t' '($1 == "classify" || $1 == "checks") && $2 == "skipped" { f = 1 } END { exit !f }'; then
    echo yes
  else
    echo no
  fi
}

# line_fallback_unstarted JOBS (a "NAME<TAB>STATUS<TAB>CONCLUSION" line per
# job): "yes" when a change's own run carries its checks itself (neither
# "classify" nor "checks" was skipped, so it was started while the switch was
# off) and no part of it has started: nothing but the sorting job and the
# sign-off has taken a machine. With the line back on, the line sends those
# parts, so such a run would only do the same work beside it (#5216).
line_fallback_unstarted() {
  if printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' '
      $1 == "classify" || $1 == "checks" { own = 1; if ($3 == "skipped") off = 1 }
      $1 != "classify" && $1 != "CI passed" && $1 != "" && ($2 == "in_progress" || ($2 == "completed" && $3 != "skipped" && $3 != "cancelled")) { started = 1 }
      END { exit !(own && !off && !started) }'; then
    echo yes
  else
    echo no
  fi
}

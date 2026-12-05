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

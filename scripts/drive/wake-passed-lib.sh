#!/bin/sh
# The note the plugin wake leaves when it did not take a press. Pure: it only
# prints. Sourced by wake-passed.sh; wake-report-lib.sh reads its marker back.

# wake_passed_comment WORD WHY [MACHINE] [MORE]
# MORE is how many presses like this one were heard since the last such note
# and left unposted; the marker carries it, so the report counts them (#6763).
# The comment the plugin wake leaves on the drive issue when it heard a press
# and did not take the start (#3013, #3017): WORD is which of its two kinds
# heard it ("wake" or "look", as wake_started_by prints them; anything else
# reads as "wake"); WHY is one of runner-wake-busy (the project's own runner
# wake had a run going or waiting, so it was left to that run), check-failed
# (the plain-script check could not run on that computer) or agent-not-started
# (the coding agent could not be started there); any other reason is kept as
# "other". MACHINE is the connected computer's own name, as the builder gave it
# when connecting; quotes, backslashes, angle brackets and line breaks are
# dropped from it so the marker stays one readable line. The marker is what
# wake-report-lib.sh's wake_report_rows reads back, beside the started-by one.
wake_passed_comment() {
  case "${1:-}" in wake|look) wpc_by=$1 ;; *) wpc_by=wake ;; esac
  case "${2:-}" in
    runner-wake-busy) wpc_why=$2; wpc_say="it was left to the project's own wake, which was already on it" ;;
    check-failed) wpc_why=$2; wpc_say="the check could not run on that computer, so your drive's next look takes it" ;;
    agent-not-started) wpc_why=$2; wpc_say="the coding agent could not be started on that computer, so your drive's next look takes it" ;;
    nothing-started) wpc_why=$2; wpc_say="the look ended with none of its agents still working, so your drive's next look takes it" ;;
    held-back) wpc_why=$2; wpc_say="nothing had changed since the last quiet look there, or GitHub's hourly allowance was nearly used" ;;
    signed-out) wpc_why=$2; wpc_say="the coding agent is signed out on that computer" ;;
    did-not-finish) wpc_why=$2; wpc_say="the look there did not finish, so your drive's next look takes it" ;;
    *) wpc_why=other; wpc_say="it was not taken there, so your drive's next look takes it" ;;
  esac
  wpc_m=$(printf '%s' "${3:-}" | tr -d '"\<>\r\n' | cut -c1-80)
  wpc_on="A computer connected to this project"
  [ -n "$wpc_m" ] && wpc_on="$wpc_m, connected to this project,"
  printf '%s heard a press and did not start the round: %s.\n\n' "$wpc_on" "$wpc_say"
  wpc_more=
  case "${4:-0}" in 0|*[!0-9]*) ;; *) wpc_more=",\"more\":$4"
    printf 'The same happened %s more %s since the last note like this.\n\n' "$4" "$([ "$4" = 1 ] && echo time || echo times)" ;; esac
  printf '<!-- sipnship-wake-passed {"by":"%s","why":"%s","machine":"%s"%s} -->\n' "$wpc_by" "$wpc_why" "$wpc_m" "$wpc_more"
}

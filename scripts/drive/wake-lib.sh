#!/bin/sh
# Pure helpers for the drive's wake (specs/025-drive-wake): a workflow on
# a runner of its own runs one drive tick when a round's last pull request has
# landed or a start was asked for. Nothing here runs git or gh.

# wake_decision APPROVAL_OUTPUT [REQUESTS_OUTPUT]
# APPROVAL_OUTPUT is what approval.sh printed; REQUESTS_OUTPUT, when given, is
# what work-requests.sh printed (the Start next, Start now and hold requests
# the drive still owes an answer, one a line). Prints "start<TAB>N goals" when
# approval names at least one approved goal, "start<TAB>N requests" when only
# requests are owed, and "nothing<TAB>REASON" otherwise (approval.sh's own
# "nothing:" line, or "held:" lines only), so a wake with nothing to do ends
# at once and spends no model. A "note:" line is the approval saying
# something, never a goal (#5384), and so is a "settle:" line, which tells of
# an issue the approval settled before it answered (#5694).
wake_decision() {
  _wk_req=$(printf '%s\n' "${2:-}" | tr -d '\r' | awk 'NF > 0 && !/^nothing/ { n++ } END { print n + 0 }')
  printf '%s\n' "$1" | tr -d '\r' | awk -v req="$_wk_req" '
    /^nothing: / { why = substr($0, 10); next }
    /^held: / { if (why == "") why = substr($0, 7); next }
    /^approved by / { next }
    /^note: / { next }
    /^settle: / { next }
    NF > 0 { goals++ }
    END {
      if (goals > 0) printf "start\t%d goal%s\n", goals, (goals == 1 ? "" : "s")
      else if (req > 0) printf "start\t%d request%s\n", req, (req == 1 ? "" : "s")
      else printf "nothing\t%s\n", (why == "" ? "nothing approved" : why)
    }'
}

# board_unread_of PLAN
# Why the plan could not read the board, from its "not published:" line; nothing when it read it (#5975).
board_unread_of() {
  printf '%s\n' "$1" | tr -d '\r' | sed -n 's/^not published: the board could not be read (\(.*\)), so the Work tab.*$/\1/p' | tail -n 1
}

# plan_is_partial PLAN
# yes when the plan says it ran short of time and planned only part of the board (plan_late_note, which the plan
# prints when it stopped reading). A partial plan keeps the whole round proposed earlier on the drive issue, so a
# goal it does not print is not one it dropped (#5344).
plan_is_partial() {
  if printf '%s\n' "$1" | tr -d '\r' | grep -q 'this look ran short of time, so it stopped reading GitHub partway'; then echo yes; else echo no; fi
}

# approved_not_planned PLAN APPROVAL
# PLAN is what plan.sh printed this tick, APPROVAL what approval.sh printed. The
# issues (one unit a line, as "12 14") of the approved dispatch goals the plan no
# longer prints: they were approved from an older posted proposal, so the tick
# starts none of them and says so (#2104). Nothing when every approved dispatch
# is one the plan prints, or when there is no approved dispatch.
approved_not_planned() {
  { printf '%s\n' "$1" | tr -d '\r' | sed 's/^[0-9]*\. //' | awk -F'\t' '$1 ~ /^dispatch [0-9]/ { print "P " substr($1, 10) }'
    printf '%s\n' "$2" | tr -d '\r' | sed 's/^[0-9]*\. //' | awk -F'\t' '$1 ~ /^dispatch [0-9]/ { print "A " substr($1, 10) }'; } \
    | awk '
      # The goal is its set of issues, so the key sorts the numbers: a bundle is the same goal in any order (#2341).
      function key(s,   n, a, i, j, v, o) { n = split(s, a, " "); for (i = 2; i <= n; i++) { v = a[i]; for (j = i - 1; j > 0 && a[j] + 0 > v + 0; j--) a[j + 1] = a[j]; a[j + 1] = v } o = ""; for (i = 1; i <= n; i++) o = o (i > 1 ? " " : "") a[i]; return o }
      { k = key(substr($0, 3)); if ($1 == "P") planned[k] = 1; else if (!(k in planned) && !(k in said)) { said[k] = 1; print k } }'
}

# drop_stale_goals APPROVAL STALE
# APPROVAL as approval.sh printed it, STALE what approved_not_planned printed (one
# sorted key a line). The approval without the dispatch goals named in STALE,
# whatever order the approval wrote their issues in; every other line is kept.
drop_stale_goals() {
  printf '%s\n' "$1" | awk -F'\t' -v s="$2" '
    function key(t,   n, a, i, j, v, o) { n = split(t, a, " "); for (i = 2; i <= n; i++) { v = a[i]; for (j = i - 1; j > 0 && a[j] + 0 > v + 0; j--) a[j + 1] = a[j]; a[j + 1] = v } o = ""; for (i = 1; i <= n; i++) o = o (i > 1 ? " " : "") a[i]; return o }
    BEGIN { n = split(s, a, "\n"); for (i = 1; i <= n; i++) bad[a[i]] = 1 }
    $1 ~ /^dispatch [0-9]/ { k = $1; sub(/^dispatch /, "", k); if (key(k) in bad) next }
    { print }'
}

# wake_fix_owed NOW ROWS [MINUTES]
# The red changes the wake asks a fix agent for first, for that one change each,
# before the plan runs (specs/023-drive-on-work, "A stall is named"; the rule is
# core's fixAgentsOwed). ROWS: one open pull request a line,
# "NUMBER<TAB>RED<TAB>HELD<TAB>PUSH_EPOCH<TAB>ASKED_EPOCH": RED is "yes" when its
# newest commit's checks all ended and one failed, HELD "yes" when it is held for the
# builder, PUSH_EPOCH the head commit's time, ASKED_EPOCH the time of the last
# "Fix agent asked" comment on it. Prints "fix-agent NUMBER" for each one red and
# not held whose last push is at least MINUTES (default 5) less a minute of grace
# old, and which no fix agent was asked for since that push (a push is the agent's
# evidence, so a later look never asks twice for the same commit). An optional sixth field is how many ready issues wait on
# the change (red-wait-lib.sh, #2445): each takes a minute off the wait, down to none, and the change most issues wait on
# goes first; otherwise the longest first.
wake_fix_owed() {
  printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v now="$1" -v m="${3:-5}" '
    $1 != "" && $2 == "yes" && $3 != "yes" && $4 ~ /^[0-9]+$/ {
      w = ($6 ~ /^[0-9]+$/) ? $6 + 0 : 0; me = m - w; if (me < 1) me = 1
      if (now - $4 >= (me - 1) * 60 && !($5 ~ /^[0-9]+$/ && $5 >= $4)) print (100000 - w) "\t" $4 "\t" $1 }' \
    | sort -n -k1,1 -k2,2n | cut -f3 | sed 's/^/fix-agent /'
}

# wake_fix_asked_comment
# The one line left on a pull request when its fix agent is asked for, so the next
# look reads it as asked until a new push lands.
wake_fix_asked_comment() {
  echo "Fix agent asked: this change's checks ended red with nobody on it, so an agent was sent to fix it. A new push from it, or the next failure, is looked at again."
}

# fix_ask_current ASKED NOW [TTL]: ASKED (the last "Fix agent asked" time, epoch seconds) while it is under TTL (default
# four hours, the claim's own limit) old, else nothing. An agent asked for and then turned away by its claim (another
# worktree live on the branch, claim.sh) pushes nothing; the look only asks again once nobody is on the change, so an ask
# older than the claim's limit is no longer an agent on the way, and the change is asked for again (#3841).
fix_ask_current() {
  case "$1" in ''|*[!0-9]*) return 0 ;; esac
  [ $(( $2 - $1 )) -ge "${3:-14400}" ] || printf '%s\n' "$1"
}

# wake_event_wanted EVENT BODY
# Which events may start a tick. "yes" for a dispatch (by hand or sent by the
# service), a finished queue drain, and a comment on the drive issue that is
# dashboard's start form (`Queue request: start-round`, `start-now`,
# `start-next`, `hold-agent` or `send-agent`, the requests the drive answers),
# the service's `Queue ahead:` line naming changes to bring up to date (ahead.sh),
# and the builder's answer to an ask on any issue (a `Builder answer: #N`
# line), which reshapes the proposal at once (#2101); "no" for any other
# comment, a landing request included (the queue's own wake hears it).
wake_event_wanted() {
  case "$1" in
    workflow_dispatch|repository_dispatch|workflow_run) echo yes ;;
    issue_comment)
      case "$2" in 'Queue request: start-round'*|'Queue request: start-now'*|'Queue request: start-next'*|'Queue request: hold-agent'*|'Queue request: send-agent'*|'Queue ahead: #'*|*'Builder answer: #'*) echo yes ;; *) echo no ;; esac ;;
    *) echo no ;;
  esac
}

# wake_unit_state NOW DISPATCHED_EPOCH BRANCH PR COMMIT LIVE [GRACE_SECONDS]
# What a started unit really is, so a dashboard dot is never blue for an agent
# that made nothing (specs/025-drive-wake, "A woken tick's agents outlive it").
# BRANCH, PR and COMMIT are "yes" or "no" (its branch exists, a pull request is
# open or landed, a commit is on the branch); LIVE is "yes" while an agent
# session for the unit is still running. Prints:
#   working   a branch, commit or pull request exists: "agent on it" is true
#   starting  nothing made yet, but it is young (GRACE_SECONDS, default 600)
#             or its agent is still running; the dashboard says "starting"
#   restart   nothing made, old, and no agent running: it died; the unit goes
#             back to Ready, first in the round
wake_unit_state() {
  if [ "$3" = yes ] || [ "$4" = yes ] || [ "$5" = yes ]; then echo working; return 0; fi
  case "$2" in ''|*[!0-9]*) echo starting; return 0 ;; esac
  if [ $(( $1 - $2 )) -lt "${7:-600}" ] || [ "$6" = yes ]; then echo starting; else echo restart; fi
}

# wake_units_read NOW UNITS [GRACE_SECONDS]
# UNITS: one started unit a line,
# "NUMBER<TAB>DISPATCHED_EPOCH<TAB>BRANCH<TAB>PR<TAB>COMMIT<TAB>LIVE".
# Prints "NUMBER<TAB>STATE" for each, STATE as wake_unit_state says.
wake_units_read() {
  printf '%s\n' "$2" | tr -d '\r' | while IFS='	' read -r wu_n wu_t wu_b wu_p wu_c wu_l; do
    [ -n "$wu_n" ] || continue
    printf '%s\t%s\n' "$wu_n" "$(wake_unit_state "$1" "$wu_t" "$wu_b" "$wu_p" "$wu_c" "$wu_l" "${3:-}")"
  done
}

# wake_restart_comment
# The one line left on an issue sent back to Ready because its agent died.
wake_restart_comment() {
  echo "Restarted: the agent for this stopped before it made a branch, so nothing was lost. It is back in Ready and starts first in the next round."
}

# wake_agents_left COUNT
# The tick's closing line: how many agents it left running when it ended.
wake_agents_left() {
  case "$1" in
    0|'') echo "Left running when this tick ended: no agents." ;;
    1) echo "Left running when this tick ended: 1 agent." ;;
    *) echo "Left running when this tick ended: $1 agents." ;;
  esac
}

# wake_round_key ROUND_FILE
# ROUND_FILE is the round the plan wrote this tick (.scratch/drive/round.txt,
# propose-lib.sh's round_file): its "unit: N M | ..." lines name the round's
# issues. Prints every one of them, ascending and space separated, so two
# ticks that propose the same round print the same key whatever order their
# unit lines named the issues in (a bundle is the same goal in any order,
# #2341); empty when the round named no unit (held work only, or nothing).
wake_round_key() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^[ \t]*unit:/ {
      body = $0; sub(/^[ \t]*unit:[ \t]*/, "", body); sub(/\|.*/, "", body)
      n = split(body, a, /[ ,]+/)
      for (i = 1; i <= n; i++) if (a[i] ~ /^[0-9]+$/) seen[a[i]] = 1
    }
    END { for (k in seen) print k }' | sort -n | tr '\n' ' ' | sed 's/ *$//'
}

# wake_repeat_count PREV_KEY PREV_COUNT ROUND_KEY STARTED
# How many wakes running have now proposed ROUND_KEY (as wake_round_key
# prints it) and started nothing (specs/023-drive-on-work, "A round proposed
# again and again without starting shows as a stall"): PREV_COUNT + 1 when
# ROUND_KEY is the same round PREV_KEY/PREV_COUNT already tracked (the drive
# issue's own tracking comment, between separate runs) and STARTED is "no";
# 1 for a different round (empty counts as a round of its own, so two empty
# looks in a row still count); 0 once STARTED is "yes", clearing the count at
# once the way a start always does.
wake_repeat_count() {
  wrc_pc=$2
  case "$wrc_pc" in ''|*[!0-9]*) wrc_pc=0 ;; esac
  if [ "$4" = yes ]; then echo 0; return 0; fi
  if [ "$3" = "$1" ]; then echo $((wrc_pc + 1)); else echo 1; fi
}

# wake_repeat_note COUNT REASON
# The line named once a round has been proposed three times running with
# nothing started: the wake's own reason (its "nothing: " line, or "held: "),
# carried into the drive's log and, as a "stall:" line added to the round
# file, into the Work tab the way any other stall is shown. Nothing before
# three, so two repeats still read as an ordinary proposed round.
wake_repeat_note() {
  case "${1:-}" in ''|*[!0-9]*) return 0 ;; esac
  [ "$1" -ge 3 ] || return 0
  echo "proposed $1 times running with nothing started: ${2:-nothing approved}"
}

# wake_repeat_comment ROUND_KEY COUNT
# The one line kept on the drive issue between ticks, read back by the next
# look with wake_repeat_read: the house pattern wake_fix_asked_comment already
# uses to keep a pull request's own state between runs, here carrying the
# round's key and how many times running it was proposed with nothing started.
wake_repeat_comment() {
  if [ -n "${3:-}" ]; then printf '<!-- sipnship-wake-repeat {"key":"%s","since":%s,"count":%s} -->\n' "$1" "$3" "${2:-0}"
  else printf '<!-- sipnship-wake-repeat {"key":"%s","count":%s} -->\n' "$1" "${2:-0}"; fi
}

# wake_repeat_since COMMENTS
# The epoch seconds the newest tracking comment says its round was first proposed with nothing started (the optional
# third argument of wake_repeat_comment), or empty when it says none (#3030).
wake_repeat_since() {
  printf '%s\n' "$1" | tr -d '\r' | grep -o 'sipnship-wake-repeat {[^}]*}' | tail -n 1 | sed -n 's/.*"since":\([0-9][0-9]*\).*/\1/p'
}

# wake_idle_long SINCE NOW [SECONDS]
# "yes" when SINCE (epoch, empty for none) is at least SECONDS (default 900, fifteen minutes) before NOW: a round proposed
# and left unstarted that long, with Ready work waiting, is an idle drive, so the tick checks the round's evidence at once
# rather than wait for a third look (#3030). Anything else, or no time known, is "no".
wake_idle_long() {
  case "${1:-}" in ''|*[!0-9]*) echo no; return 0 ;; esac
  case "${2:-}" in ''|*[!0-9]*) echo no; return 0 ;; esac
  if [ $(($2 - $1)) -ge "${3:-900}" ]; then echo yes; else echo no; fi
}

# wake_repeat_read COMMENTS
# COMMENTS, one per line ("id<TAB>body", bodies with newlines flattened, as
# publish-round.sh already reads the drive issue's comments). Prints
# "KEY<TAB>COUNT" from the newest wake_repeat_comment line found, or an empty
# key with count 0 when there is none yet.
wake_repeat_read() {
  wrr_line=$(printf '%s\n' "$1" | tr -d '\r' | grep -o 'sipnship-wake-repeat {[^}]*}' | tail -n 1)
  if [ -z "$wrr_line" ]; then printf '\t0\n'; return 0; fi
  wrr_k=$(printf '%s' "$wrr_line" | sed 's/.*"key":"//; s/".*//')
  wrr_c=$(printf '%s' "$wrr_line" | sed 's/.*"count"://; s/}.*//')
  printf '%s\t%s\n' "$wrr_k" "$wrr_c"
}

# wake_started_by SCHEDULED WAKE_KIND RUNNER_WAKE
# Which of the four things started this tick, in one word, written by the
# tick itself (#2984): SCHEDULED is CLAUDE_CODE_HOST_SCHEDULED_RUN ("1" for
# the desktop app's timed drive, specs/025-drive-wake); WAKE_KIND is
# SIPNSHIP_WAKE_KIND (wake-tick.js's own "wake" or "look", set on the child
# it spawns); RUNNER_WAKE is SIPNSHIP_RUNNER_WAKE ("1", the runner-wake
# workflow's own marker on its "Run one drive tick" step). None of them:
# "by-hand", an open session run directly. The word travels with
# publish-round.sh's own comment, so a repeat of #2957's count can be built
# later from the drive issue's own comments, whichever path posts it.
wake_started_by() {
  [ "${1:-}" = 1 ] && { echo timed-drive; return 0; }
  case "${2:-}" in wake|look) echo "$2"; return 0 ;; esac
  [ "${3:-}" = 1 ] && { echo runner-wake; return 0; }
  echo by-hand
}

# wake_passed_comment WORD WHY [MACHINE]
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
    *) wpc_why=other; wpc_say="it was not taken there, so your drive's next look takes it" ;;
  esac
  wpc_m=$(printf '%s' "${3:-}" | tr -d '"\<>\r\n' | cut -c1-80)
  wpc_on="A computer connected to this project"
  [ -n "$wpc_m" ] && wpc_on="$wpc_m, connected to this project,"
  printf '%s heard a press and did not start the round: %s.\n\n' "$wpc_on" "$wpc_say"
  printf '<!-- sipnship-wake-passed {"by":"%s","why":"%s","machine":"%s"} -->\n' "$wpc_by" "$wpc_why" "$wpc_m"
}

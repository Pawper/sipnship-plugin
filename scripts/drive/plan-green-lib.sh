#!/bin/sh
# How long each green pull request has sat green, read from the pull request's
# own head commit (its check runs), never from a window of the repository's
# latest workflow runs: in a project whose housekeeping workflows run on every
# issue event, that window is used up in hours and a green pull request's age
# read as nothing. Sourced by plan.sh after round-lib.sh.

# head_green_minutes LINES NOW
# LINES are a head commit's check runs, "STATUS<TAB>COMPLETED_EPOCH" each. The
# whole minutes since the newest one finished; nothing when none finished or
# the lines are empty (the age is then unknown, never 0).
head_green_minutes() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" '
    $1 == "completed" && $2 + 0 > last { last = $2 + 0 }
    END { if (last > 0) print int((now - last) / 60) }'
}

# green_ages GREEN_PRS SHAS NOW
# GREEN_PRS are pull request numbers, space separated; SHAS are
# "NUMBER<TAB>HEAD_SHA" lines. Prints "NUMBER<TAB>MINUTES" for each, with "?" as
# the minutes when the head commit's check runs cannot be read (one REST call each).
green_ages() {
  for ga_p in $1; do
    ga_sha=$(printf '%s\n' "$2" | awk -F'\t' -v n="$ga_p" '$1 == n { print $2; exit }')
    ga_m=""
    if [ -n "$ga_sha" ]; then
      ga_m=$(head_green_minutes "$(gh api "repos/{owner}/{repo}/commits/$ga_sha/check-runs?per_page=100" --jq '.check_runs[] | [.status, ((.completed_at // "") | if . == "" then "" else fromdateiso8601 | tostring end)] | @tsv' 2>/dev/null)" "$3")
    fi
    printf '%s\t%s\n' "$ga_p" "${ga_m:-?}"
  done
}

# The reading of a head commit's jobs, one way for the plan and the fix-owed look (#3876), as the service's own rule
# reads them (packages/core/src/run-reading.ts): LINES are "STATUS<TAB>CONCLUSION[<TAB>NAME[<TAB>RUN[<TAB>STEPFAILED]]]".
# A job queued or waiting is waiting, one not completed is running; a skipped job is skipped; a cancelled job is
# stopped unless one of its own steps failed (STEPFAILED "yes", check_lines_steps); success or neutral passed; any
# other end (failure, timed out, startup failure) failed. A failed summary job (its name ends in "passed", the "CI
# passed" job) beside a stopped job only reports the stop: it fails by design when its jobs were cancelled.
checks_awk() {
  printf '%s\n' '
    BEGIN { FS = "\t" }
    $1 == "" { next }
    { n++; st = $1; c = $2; nm = tolower($3); gsub(/[ \t\r]+$/, "", nm) }
    st == "queued" || st == "waiting" || st == "pending" || st == "requested" { open = 1; next }
    st != "completed" { open = 1; next }
    c == "skipped" { next }
    c == "cancelled" && $5 == "unknown" { unknown = 1; next }
    c == "cancelled" && $5 != "yes" { stopped = 1; next }
    c == "success" || c == "neutral" { passed = 1; next }
    c == "failure" || c == "timed_out" || c == "startup_failure" || c == "cancelled" { if (nm ~ /(^|[^a-z0-9_])passed$/) summary = 1; else real = 1; next }
    { next }  # action_required, stale or no end yet: not red, as on main
    END { failed = real || (summary && !stopped && !open && !unknown); verdict() }'
}

# settled_red LINES: "yes" when the jobs read failed and none still runs: the board's rollup can still read pending
# then, and the pull request is red, not running. A change whose jobs were only stopped, queued or waiting is never red.
settled_red() {
  printf '%s\n' "$1" | tr -d '\r' | awk "$(checks_awk)"'
    function verdict() { print ((failed && !open) ? "yes" : "no") }'
}

# any_failed LINES: "yes" when the jobs read failed, whether or not others still run: a red change that other work waits
# on is not left until its slowest check ends.
any_failed() {
  printf '%s\n' "$1" | tr -d '\r' | awk "$(checks_awk)"'
    function verdict() { print (failed ? "yes" : "no") }'
}

# checks_say LINES
# Three words for a head commit's jobs: whether it is settled red (settled_red), whether any job still runs
# (checks_pending), and "failed" when a job failed, "unknown" when a cancelled job's own steps could not be read
# (never red and never owed a fix that look: past the late mark every stopped change's read is refused; the
# plan says its checks could not be read, and reads them again at the next look), "waiting" when none failed and some job runs, waits or was stopped,
# "passed" when every job finished and none of them failed or stopped (all skipped included): then a red the board
# gives comes from outside the jobs (a commit status), and stays red. "none" when there are no jobs. A failed summary
# job counts only when no job is stopped, running or waiting, as the service reads it.
checks_say() {
  printf '%s\n' "$1" | tr -d '\r' | awk "$(checks_awk)"'
    function verdict() { print ((failed && !open) ? "yes" : "no") " " (open ? "yes" : "no") " " (failed ? "failed" : unknown ? "unknown" : !n ? "none" : (open || stopped) ? "waiting" : "passed") }'
}

# check_lines_steps LINES: LINES with STEPFAILED "yes" on a cancelled job one of whose own steps failed, read from its
# run's job list (one REST call a run, only when a cancelled job is there and nothing failed outright): this
# project's checks job cancels its own run after a check fails, so that job can end cancelled on a really red run.
check_lines_steps() {
  cls_runs=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "completed" && $2 == "cancelled" && $4 ~ /^[0-9]+$/ && !s[$4]++ { print $4 }')
  [ -n "$cls_runs" ] || { printf '%s\n' "$1"; return 0; }
  cls_bad=""; cls_unread=" "
  for cls_r in $cls_runs; do
    # A read refused, failed or left unmade past the late mark marks that run's cancelled jobs "unknown": neither
    # "stopped, nothing failed" nor red, so no fix agent is owed on a guess (#3876).
    cls_out=$(gh api "repos/{owner}/{repo}/actions/runs/$cls_r/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "cancelled") | select([.steps[]? | select(.conclusion == "failure")] | length > 0) | "\(.run_id)\t\(.name)"' 2>/dev/null) || cls_unread="$cls_unread$cls_r "
    cls_bad="${cls_bad}$(printf '%s' "$cls_out" | tr -d '\r')
"
  done
  printf '%s\n' "$1" | tr -d '\r' | CLS_BAD=$cls_bad CLS_UNREAD=$cls_unread awk -F'\t' -v OFS='\t' 'BEGIN { n = split(ENVIRON["CLS_BAD"], b, "\n"); for (i = 1; i <= n; i++) if (b[i] != "") bad[b[i]] = 1 }
    $1 == "completed" && $2 == "cancelled" && index(ENVIRON["CLS_UNREAD"], " " $4 " ") { $5 = "unknown" }
    $1 == "completed" && $2 == "cancelled" && (($4 "\t" $3) in bad) { $5 = "yes" } { print }'
}

# head_settled_red SHA: settled_red for a head commit (one REST call).
head_settled_red() {
  settled_red "$(head_check_lines "$1")"  # check runs, or the Actions runs and statuses when the token has no Checks permission (board-checks-lib.sh)
}

# say_every_pr ROUND SNAPSHOT
# Every open pull request gets a line in the proposal, whatever its checks say.
# One no line of ROUND names (a held one, one whose checks are still running or
# whose merge state is unknown) gets an unnumbered one before the stop line: a
# "hold" for a held one, a "busy" for the rest. Other lines pass through.
say_every_pr() {
  { printf '%s\n' "$1" | sed 's/^/R	/'; printf '%s\n' "$2" | sed 's/^/S	/'; } | tr -d '\r' | awk -F'\t' '
    $1 == "R" { line[++n] = $2; for (i = 3; i <= NF; i++) line[n] = line[n] "\t" $i; head = $2; if (head ~ /^(merge|merge-batch|fix-pr|set-aside|merge-main|busy|landing|drain|hold|held) /) { sub(/[:\t].*/, "", head); k = split(head, w, / +/); for (j = 2; j <= k; j++) said[w[j]] = 1 } next }
    $1 == "S" && $2 == "pr" && !($3 in said) {
      if ($9 == "yes") extra = extra "hold " $3 "\t" $4 "\t" ($16 == "paused" ? "Its pull request is paused by a person, so nothing lands or is sent to it until it is resumed" : $16 == "draft" ? "Its pull request is a draft, so nothing lands or is sent to it until it is ready for review" : "Its pull request is held for your read; nothing is sent to it") "\n"
      else extra = extra "busy " $3 "\t" $4 "\t" (($5 == "pending") ? "its checks are still running" : ($5 == "unread") ? "its checks could not be read this look; they are read again at the next" : "GitHub has not said yet whether it can merge") "\n"
    }
    END {
      for (i = 1; i <= n; i++) { if (line[i] ~ /^stop:/ && !done) { printf "%s", extra; done = 1 } print line[i] }
      if (!done) printf "%s", extra
    }'
}

# held_green_line ROUND SNAPSHOT
# A green pull request held for the builder's read (the queue:hold label or a
# Queue: hold line) is never landed by the queue, so it is neither on the
# "landing" line nor counted toward a drain. It still shows, on one
# unnumbered line before the stop line: "held 41 42: green, waiting for the
# builder's read". Nothing is added when none is green and held.
held_green_line() {
  # One line a reason (#4180): held for the read (the label or a hold line), paused by a person, or a draft. None is landed.
  hg_all=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' '$1 == "pr" && $4 == "green" && $8 == "yes" { print $2 "\t" ($15 == "" ? "hold" : $15) }')
  [ -n "$hg_all" ] || { printf '%s\n' "$1"; return 0; }
  hg_hold=$(printf '%s\n' "$hg_all" | awk -F'\t' '$2 == "hold" { printf "%s ", $1 }' | sed 's/ $//')
  hg_paused=$(printf '%s\n' "$hg_all" | awk -F'\t' '$2 == "paused" { printf "%s ", $1 }' | sed 's/ $//')
  hg_draft=$(printf '%s\n' "$hg_all" | awk -F'\t' '$2 == "draft" { printf "%s ", $1 }' | sed 's/ $//')
  printf '%s\n' "$1" | awk -v a="$hg_hold" -v b="$hg_paused" -v c="$hg_draft" '
    function say() {
      if (a != "") print "held " a ": green, waiting for the builder'\''s read"
      if (b != "") print "held " b ": green, paused by a person, so it waits until it is resumed"
      if (c != "") print "held " c ": green, a draft, so it waits until it is ready for review"
    }
    /^stop:/ && !done { say(); done = 1 }
    { print }
    END { if (!done) say() }'
}

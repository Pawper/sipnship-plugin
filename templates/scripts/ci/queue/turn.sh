#!/bin/sh
# While a batch is in its run, changes' own checks that have not started wait their turn (spec 009, "A batch goes
# first"). Sourced by queue/rush.sh; functions only. GitHub gives a free machine to whichever job has waited longest,
# and its line cannot be reordered, so a batch's last parts once waited behind eleven changes' own checks until the
# queue closed it at its limit. The owner's order for the line: behind what is in the machines now, batches with a
# rushed change, then rushed changes, then batches, then ordinary changes; a later arrival of higher rank goes ahead
# of a change only while none of that change's jobs has entered a machine. Until the line is kept in SipNShip, the
# queue keeps that order for a batch by stopping, and later starting again, the ordinary changes' check runs that
# have not started, with the rush levels' own pause: a row in rush.paused (its sixth column "batch", its fifth the
# batch), a ref on GitHub (queue/paused-PR-RUN-EPOCH-for-BATCH-batch) read back by a later run, the drain's retry
# and attention leaving it out (rush_unpaused), the Queue tab showing it as paused for the batch, never as failed.
# QUEUE_BATCH_FIRST=off turns it off. Every function ends 0, on empty input and on a failed read or write: the queue
# runs under set -e and calls them as x=$(f ...) or as a step.

# turn_on: true unless QUEUE_BATCH_FIRST is "off".
turn_on() { [ "${QUEUE_BATCH_FIRST:-on}" != off ]; }

# turn_pick RUNS BASE KEEP STOPPED: the runs to keep waiting, one "run<TAB>attempt<TAB>pr<TAB>head" a line. RUNS is
# "id<TAB>attempt<TAB>status<TAB>event<TAB>branch<TAB>pr<TAB>head" a line. Only a pull request's run that is
# queued (none of its jobs started), never one on BASE, a release's (branch release-N...), one with no pull request,
# one of KEEP (the batches, their members, the rushed changes, rush test heads; never a held or paused change, #3912), nor a run
# at an attempt already stopped (STOPPED, "run<TAB>attempt" a line): a run started again keeps its number and gets a
# new attempt, so the number alone would miss every restarted run. Pure.
turn_pick() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v base="$2" -v keep=" $(printf '%s' "$3" | tr '\n' ' ') " -v stopped="$(printf '%s' "$4" | tr -d '\r' | tr '\t\n' ': ')" '
    BEGIN { n = split(stopped, s, " "); for (i = 1; i <= n; i++) if (s[i] != "") done[s[i]] = 1 }
    NF >= 6 && $3 == "queued" && $4 == "pull_request" && $5 != base && $5 !~ /^release-[0-9]/ && $6 != "" && index(keep, " " $6 " ") == 0 && !done[$1 ":" $2] && !seen[$1]++ {
      printf "%s\t%s\t%s\t%s\n", $1, $2, $6, ($7 != "" ? $7 : "-") }'
}

# turn_started JOBS: "yes" when one of a run's jobs has entered a machine: it names a runner, or is in progress, or
# ended with anything but skipped. JOBS is "status<TAB>conclusion<TAB>runner" a line. Pure.
turn_started() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' 'NF && ($3 != "" || $1 == "in_progress" || ($1 == "completed" && $2 != "skipped")) { f = 1 } END { if (f) print "yes" }'
}

# turn_on_machine JOBS NOW GRACE: "yes" when one of a run's jobs is on a machine now: in progress, or named a runner
# and not ended, or ended (not skipped) within GRACE seconds of NOW, the moment between one part and the next. JOBS is
# "status<TAB>conclusion<TAB>runner<TAB>ended" a line, ended in epoch seconds. A part that finished long ago, with the
# rest still waiting for a machine, is not one (#3997). Pure.
turn_on_machine() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="${2:-0}" -v grace="${3:-180}" '
    NF && ($1 == "in_progress" || ($3 != "" && $1 != "completed") || ($1 == "completed" && $2 != "skipped" && $4 ~ /^[0-9]+$/ && now - $4 <= grace)) { f = 1 }
    END { if (f) print "yes" }'
}

# turn_release_rows PAUSED IN_RUN MEMBERS: the changes whose wait for a batch is over, a number a line, each once:
# rows of PAUSED (rush.paused) kept for a batch that is no longer in its run, and whose change is not a member of
# one that is. Pure.
turn_release_rows() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v run=" $(printf '%s ' $2) " -v mem=" $(printf '%s ' $3) " '
    NF >= 6 && $6 == "batch" && index(run, " " $5 " ") == 0 && index(mem, " " $1 " ") == 0 && !seen[$1]++ { print $1 }'
}

# turn_said BATCH PR RUN: the log's line for one stop.
turn_said() { printf 'kept waiting for batch #%s: #%s (run %s); it starts again by itself once the batch lands or is closed.\n' "$1" "$2" "$3"; }

# turn_paused_say N: the Queue tab's words for paused change N (publish-state.sh): one kept waiting only for a
# batch's run says so, with the most it can wait (the batch's ceiling, turn_ceiling_minutes) and no number (the row has
# no secondary field for it); any other pause keeps the rush's words.
turn_paused_say() {
  tps_b=$(awk -F'\t' -v n="$1" '$1 == n { if ($6 == "batch") b = $5; else r = 1 } END { if (!r) print b }' "$flaky_dir/rush.paused" 2>/dev/null || true)
  if [ -n "$tps_b" ]; then printf 'Waiting its turn while a batch runs its check. It starts again by itself when the batch lands or is closed, and after %s minutes at the most.' "$(turn_ceiling_minutes)"; else printf '%s' "${RUSH_PAUSED_SAY:-Paused for a rush change}"; fi
  return 0
}

# turn_keep BATCH MEMBERS: every pull request never kept waiting: BATCH and MEMBERS, the rushed changes, and from one
# list of the open pull requests (every page) the batches and rush test heads (a held or
# paused change is not kept: its checks wait their turn like anyone's, #3912). Ends non-zero
# when the list cannot be read, so a failed read stops nothing.
turn_keep() {
  tk_open=$(gh api --paginate "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select((.body // "") | (contains("<!-- merge-queue:batch -->") or contains("<!-- merge-queue:rush -->") or startswith("One integration run for the pull requests below"))) | .number' 2>/dev/null) || return 1
  printf '%s %s %s %s %s' "$1" "${2:-}" "$(printf '%s' "$tk_open" | tr -d '\r' | tr '\n' ' ')" \
    "$({ cat "$flaky_dir/rush.list" 2>/dev/null || true; } | tr -d '\r' | tr '\n' ' ')" "$({ cut -f3 "$flaky_dir/rush.asked" 2>/dev/null || true; } | tr -d '\r' | tr '\n' ' ')"
}

# turn_hold BATCH MEMBERS: while BATCH is in its run, every other change's check run in which no job has started is
# stopped and remembered for BATCH. One list of the check workflow's queued runs; only when one is found, one list of
# the open pull requests and one read of each one's jobs before it is stopped. A stop is a cancel, then, after
# QUEUE_TURN_SETTLE_SECONDS (5), a force-cancel of a run not yet ended: a run only cancelled still asks a machine for
# its sign-off job, which runs whatever happened, in the very line the batch waits in.
turn_hold() {
  turn_on || return 0
  [ -n "${1:-}" ] || return 0
  th_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?status=queued&event=pull_request&per_page=100" --jq '.workflow_runs[] | [.id, (.run_attempt | tostring), .status, .event, .head_branch, ((.pull_requests[0].number // "") | tostring), .head_sha] | @tsv' 2>/dev/null) || return 0
  th_stopped=$(cat "$flaky_dir/turn.stopped" 2>/dev/null || true)
  [ -n "$(turn_pick "$th_runs" "${base:-main}" "$1 ${2:-}" "$th_stopped")" ] || return 0
  th_keep=$(turn_keep "$1" "${2:-}") || { say "kept waiting for batch #$1: the open pull requests could not be read, so nothing is stopped at this tick."; return 0; }
  th_new=""
  th_pick=$(turn_pick "$th_runs" "${base:-main}" "$th_keep" "$th_stopped")
  th_tab=$(printf '\t')
  while IFS="$th_tab" read -r th_run th_att th_pr th_head; do
    [ -n "$th_run" ] || continue
    th_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$th_run/attempts/$th_att/jobs?per_page=100" --jq '.jobs[] | [.status, (.conclusion // ""), (.runner_name // "")] | @tsv' 2>/dev/null) || continue
    [ -z "$(turn_started "$th_jobs")" ] || continue
    gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$th_run/cancel" >/dev/null 2>&1 || continue
    printf '%s\t%s\n' "$th_run" "$th_att" >> "$flaky_dir/turn.stopped"
    printf '%s\n' "$th_run" >> "$flaky_dir/rush.cancelled"
    printf '%s\t%s\t%s\t%s\t%s\tbatch\n' "$th_pr" "$th_run" "$(date +%s)" "$th_head" "$1" >> "$flaky_dir/rush.paused"
    rush_pause_record "$th_pr" "$th_run" "$(printf '%s' "$th_head" | sed 's/^-$//')" "$1-batch"
    say "$(turn_said "$1" "$th_pr" "$th_run")"
    th_new="$th_new $th_run"
  done <<EOF
$th_pick
EOF
  [ -n "$th_new" ] || return 0
  sleep "${QUEUE_TURN_SETTLE_SECONDS:-5}"
  for th_run in $th_new; do
    th_st=$(gh api "repos/{owner}/{repo}/actions/runs/$th_run" --jq .status 2>/dev/null | tr -d '\r') || th_st=""
    [ "$th_st" = completed ] || gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$th_run/force-cancel" >/dev/null 2>&1 || true
  done
  return 0
}

# turn_batch_now: the queue's own batch while it is in its run (its record names it and does not say landed or closed),
# else nothing. Ends 0.
turn_batch_now() {
  turn_on || return 0
  tbn_pr=$(rush_batch_pr)
  [ -n "$tbn_pr" ] || return 0
  case "$({ cat "$flaky_dir/batch.state" 2>/dev/null || true; } | awk -F'\t' '$1 == "stage" { s = $2 } $1 == "turn" && $2 == "closed" { c = 1 } END { print (c ? "closed" : s) }')" in landed|closed) return 0 ;; esac
  printf '%s' "$tbn_pr"
  return 0
}

# turn_release PRS: start again the checks of PRS, kept waiting for a batch, by the rush levels' own restart
# (rush_resume: the newest run on the change's current head, its refs cleared once started).
turn_release() {
  [ -n "$(printf '%s' "${1:-}" | tr -d ' \n')" ] || return 0
  rush_resume "$(printf '%s ' $1)"
  return 0
}

# turn_release_for BATCH: BATCH has landed or been closed: every change kept waiting for it starts again. Nothing to
# do, and no call, when none waits for it. Runs with the switch off too, so turning it off never strands a change.
turn_release_for() {
  [ -n "${1:-}" ] && [ -s "$flaky_dir/rush.paused" ] || return 0
  if [ "$1" = "${turn_handing:-}" ] && turn_on; then printf '%s\n' "$1" >> "$flaky_dir/turn.handover"; return 0; fi # another batch takes them
  turn_release "$(awk -F'\t' -v b="$1" 'NF >= 6 && $6 == "batch" && $5 == b && !seen[$1]++ { print $1 }' "$flaky_dir/rush.paused" 2>/dev/null | tr '\n' ' ')"
  return 0
}

# turn_open_batches: the settling's one list of the open batch pull requests (merge-queue.sh), as a step: sets
# turn_batches; a failed read sets in_run to "unread", so the settling neither stops nor starts anything this round.
turn_open_batches() {
  turn_batches=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below"))) | .number' 2>/dev/null) || { turn_batches=""; in_run=unread; }
  return 0
}

# turn_ceiling_minutes: the most a batch holds anyone, in minutes of its run: QUEUE_TURN_BATCH_CEILING_MINUTES, else
# twice QUEUE_TURN_BATCH_MINUTES (30).
turn_ceiling_minutes() {
  tcm=${QUEUE_TURN_BATCH_CEILING_MINUTES:-$(( ${QUEUE_TURN_BATCH_MINUTES:-30} * 2 ))}
  case "$tcm" in ''|*[!0-9]*) tcm=$(( ${QUEUE_TURN_BATCH_MINUTES:-30} * 2 )) ;; esac
  echo "$tcm"
}

# turn_live_step AGE STATUSES [LIMIT SETTLE STARTED RUNAGE CEILING]: whether a batch AGE seconds old counts as in its
# run, for keeping the rest waiting. "over" once LIMIT seconds (QUEUE_TURN_BATCH_MINUTES, 30) have passed: a batch whose
# check never comes or never ends holds nobody for ever; "live" within SETTLE seconds (QUEUE_TURN_START_MINUTES, 3) of
# opening, before its run is listed, or while one of its runs (STATUSES, a status a line) is queued, waiting or in
# progress; "no-run" otherwise, as for STATUSES "none" (none listed). STATUSES "-" means not read yet: "read" asks for
# them. The limit is counted from when the batch's run began (RUNAGE, AGE when none has), and a batch with a job on a
# machine now (STARTED "yes", turn_on_machine) is given the time to finish, never replaced by a new batch over the same
# changes (#3997), up to CEILING seconds of its run (twice LIMIT): past that it is "over" whatever runs. Pure.
turn_live_step() {
  case "${1:-}" in ''|*[!0-9]*) echo over; return 0 ;; esac
  tls_run=${6:-$1}; case "$tls_run" in ''|*[!0-9]*) tls_run=$1 ;; esac
  tls_cap=${7:-$(( ${3:-1800} * 2 ))}; case "$tls_cap" in ''|*[!0-9]*) tls_cap=$(( ${3:-1800} * 2 )) ;; esac
  if [ "$tls_run" -ge "${3:-1800}" ] && { [ "${5:-}" != yes ] || [ "$tls_run" -ge "$tls_cap" ]; }; then echo over; return 0; fi
  if [ "$1" -lt "${4:-180}" ]; then echo live; return 0; fi
  if [ "${2:-}" = - ]; then echo read; return 0; fi
  if printf '%s\n' "${2:-}" | tr -d '\r' | grep -qxE 'queued|in_progress|waiting|pending|requested'; then echo live; else echo no-run; fi
}

# turn_batch_live BATCH: "live", "over", "no-run" (turn_live_step), "ended" when its runs were read and listed, every
# one has ended (whatever its age), and the newest ended QUEUE_TURN_START_MINUTES (3) ago or more, or "unread" when
# GitHub could not be read. A run that ended moments ago is still "live": its sign-off may be only late to show in
# GitHub's answer, and a good batch is never closed for that. The age for the limit is the newest run's own (run_started_at), and
# a run past the limit but under its ceiling is read once more, from its jobs: one with a job on a machine now
# (turn_on_machine) is given the time to finish.
turn_batch_live() {
  tbl=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '"\(.created_at | fromdateiso8601)\t\(.head.ref)"' 2>/dev/null) || { echo unread; return 0; }
  tbl=$(printf '%s' "$tbl" | tr -d '\r'); tbl_at=${tbl%%	*}; tbl_ref=${tbl#*	}
  case "$tbl_at" in ''|*[!0-9]*) echo unread; return 0 ;; esac
  tbl_lim=$(( ${QUEUE_TURN_BATCH_MINUTES:-30} * 60 )); tbl_set=$(( ${QUEUE_TURN_START_MINUTES:-3} * 60 )); tbl_now=$(date +%s); tbl_age=$(( tbl_now - tbl_at )); tbl_cap=$(( $(turn_ceiling_minutes) * 60 ))
  tbl_s=$(turn_live_step "$tbl_age" - "$tbl_lim" "$tbl_set")
  if [ "$tbl_s" = read ] || { [ "$tbl_s" = over ] && [ "$tbl_age" -ge "$tbl_lim" ]; }; then
    tbl_rows=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$tbl_ref&per_page=5" --jq '.workflow_runs[] | [.status, ((.run_started_at // .created_at) | fromdateiso8601 | tostring), (.id | tostring), (if .status == "completed" and .updated_at then (.updated_at | fromdateiso8601 | tostring) else "" end)] | @tsv' 2>/dev/null) || { echo unread; return 0; }
    tbl_rows=$(printf '%s\n' "$tbl_rows" | tr -d '\r')
    tbl_runs=$(printf '%s\n' "$tbl_rows" | cut -f1)
    tbl_new=$(printf '%s\n' "$tbl_rows" | sed -n 1p)
    tbl_began=$(printf '%s' "$tbl_new" | cut -s -f2); tbl_rid=$(printf '%s' "$tbl_new" | cut -s -f3)
    tbl_ra=$tbl_age; case "$tbl_began" in ''|*[!0-9]*) ;; *) tbl_ra=$(( tbl_now - tbl_began )) ;; esac
    tbl_st=""
    if [ "$tbl_ra" -ge "$tbl_lim" ] && [ "$tbl_ra" -lt "$tbl_cap" ] && [ -n "$tbl_rid" ] && printf '%s\n' "$tbl_runs" | grep -qxE 'queued|in_progress|waiting|pending|requested'; then
      tbl_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$tbl_rid/jobs?per_page=100" --jq '.jobs[] | [.status, (.conclusion // ""), (.runner_name // ""), ((.completed_at // "") | if . == "" then "" else (fromdateiso8601 | tostring) end)] | @tsv' 2>/dev/null) || { echo unread; return 0; }
      tbl_st=$(turn_on_machine "$tbl_jobs" "$tbl_now" "$tbl_set")
    fi
    tbl_s=$(turn_live_step "$tbl_age" "${tbl_runs:-none}" "$tbl_lim" "$tbl_set" "$tbl_st" "$tbl_ra" "$tbl_cap")
    if [ -n "$(printf '%s' "$tbl_runs" | tr -d ' \n')" ] && ! printf '%s\n' "$tbl_runs" | grep -qxE 'queued|in_progress|waiting|pending|requested'; then
      tbl_end=$(printf '%s' "$tbl_new" | cut -s -f4); tbl_s=ended # a run listed with no end time is taken as long ended
      case "$tbl_end" in ''|*[!0-9]*) ;; *) [ $(( tbl_now - tbl_end )) -ge "$tbl_set" ] || tbl_s=live ;; esac
    fi
  fi
  # A batch whose own run only handed its checks to the line (CI_LINE on) has a run that ends in seconds; the real run is the
  # line's, written as commit statuses, so a batch whose line word is still pending is in its run, within the limit (#4962).
  case "$tbl_s" in ended|no-run) [ "$tbl_age" -lt "$tbl_lim" ] && [ "$(turn_line_waits "$1")" = yes ] && tbl_s=live ;; esac
  case "$tbl_s" in ended|no-run|over) ! command -v line_keeps_batch >/dev/null 2>&1 || [ "$(line_keeps_batch "$1" "$tbl_age" "$tbl_lim" "${tbl_runs:-}")" != yes ] || tbl_s=live ;; esac # the line still has parts of it queued or running (#5591)
  echo "$tbl_s"
}

# turn_line_waits BATCH: "yes" when BATCH's head left its checks to SipNShip's line and the line has not yet said whether
# they passed (line_read, queue/line-read.sh); "no" for any other head and when it cannot be read.
turn_line_waits() {
  command -v line_read >/dev/null 2>&1 || { echo no; return 0; }
  tlw_sha=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha 2>/dev/null | tr -d '\r') || { echo no; return 0; }
  [ -n "$tlw_sha" ] || { echo no; return 0; }; { mkdir -p "${flaky_dir:-.}" && echo "$tlw_sha" > "${flaky_dir:-.}/turn.head-$1"; } 2>/dev/null || true # kept for turn_line_signoff (#5613)
  tlw_lines=$(gh api "repos/{owner}/{repo}/commits/$tlw_sha/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)\t\(.status)\t\(.conclusion // "")"' 2>/dev/null) || { echo no; return 0; }
  if [ "$(line_read "$tlw_lines" "$tlw_sha")" = pending ]; then echo yes; else echo no; fi
}

# turn_over_say BATCH WHY: said once for each batch no longer counted as in its run.
turn_over_say() {
  [ ! -f "$flaky_dir/turn.over-$1" ] || return 0
  : > "$flaky_dir/turn.over-$1" 2>/dev/null || true
  case "$2" in
    over) say "batch #$1 has not finished its check within ${QUEUE_TURN_BATCH_MINUTES:-30} minutes; the changes kept waiting for it start again, and none is stopped for it any more." ;;
    *) say "batch #$1 has no check running; the changes kept waiting for it start again, and none is stopped for it while it has none." ;;
  esac
  return 0
}

# turn_settle IN_RUN MEMBERS: the drain's settling of open batches, before it ends for a batch in its run
# (merge-queue.sh). IN_RUN are the open batches whose check has not ended, or "unread" when the open batches could not
# be read; MEMBERS every open batch's members and itself. Nothing is stopped or started again on a failed read. The
# pauses a dead run left are read back (rush_paused_load); a batch counts as in its run only while turn_batch_live says
# so; every change kept waiting for a batch not in its run starts again; then, for the first batch in its run, the
# rest are kept waiting.
turn_settle() {
  case " ${1:-} " in *" unread "*) say "the open batches could not be read; nothing is stopped or started again at this tick."; return 0 ;; esac
  rush_paused_load
  ts_live=""; ts_in=${1:-}; turn_on || ts_in="" # switched off: no batch holds anyone, and whoever waits starts again
  for ts_b in $ts_in; do
    ts_s=$(turn_batch_live "$ts_b")
    case "$ts_s" in
      live) ts_live="$ts_live $ts_b" ;;
      unread) say "batch #$ts_b could not be read; nothing is stopped or started again at this tick."; return 0 ;;
      *) turn_over_say "$ts_b" "$ts_s" ;;
    esac
  done
  if [ -s "$flaky_dir/rush.paused" ]; then turn_release "$(turn_release_rows "$(cat "$flaky_dir/rush.paused" 2>/dev/null || true)" "$ts_live" "${2:-}" | tr '\n' ' ')"; fi
  turn_hold "$(printf '%s\n' $ts_live | awk 'NF { print; exit }')" "${2:-}"
  return 0
}

# turn_closed BATCH WHY: close_pr's step (queue/old-batch.sh). A batch superseded by the queue's new one hands its
# waiting changes to that batch (turn_now takes them at its start), rather than start them seconds before the new
# batch stops them again; any other close starts them again.
turn_closed() {
  # The queue's own batch closed: its record says so, so its wait's later ticks hold nobody (turn_now).
  [ -z "${1:-}" ] || [ "$1" != "$(rush_batch_pr)" ] || printf 'turn\tclosed\n' >> "$flaky_dir/batch.state" 2>/dev/null || true
  case "${2:-}" in
    Superseded*) if turn_on; then printf '%s\n' "$1" >> "$flaky_dir/turn.handover"; return 0; fi ;;
  esac
  turn_release_for "$1"
  return 0
}

# turn_now [tick]: the queue's own batch, at its start and, at most every QUEUE_TURN_TICK_SECONDS (120), at the ticks
# of its run: the batch from its record, its members (planned, merged or dropped) kept. Changes a superseded batch
# handed over wait for this one now. Past QUEUE_TURN_BATCH_MINUTES (30) from its start, once the batch reads "over" by
# the one rule (turn_batch_live: nothing on a machine, or past its ceiling), the changes waiting for it start again,
# once, said, and none is stopped for it any more; so the next run's settling, which reads the same rule, never stops
# them again while the batch has a part on a machine (#3997).
turn_now() {
  turn_on || return 0
  tn_pr=$(rush_batch_pr)
  [ -n "$tn_pr" ] || return 0
  # A batch that has landed or been closed holds nobody, though its record stays while the queue lands its dropped ones.
  case "$({ cat "$flaky_dir/batch.state" 2>/dev/null || true; } | awk -F'\t' '$1 == "stage" { s = $2 } $1 == "turn" && $2 == "closed" { c = 1 } END { print (c ? "closed" : s) }')" in landed|closed) return 0 ;; esac
  tn_now=$(date +%s)
  if [ "${1:-}" = tick ]; then
    tn_last=$(cat "$flaky_dir/turn.tick" 2>/dev/null || echo 0)
    case "$tn_last" in ''|*[!0-9]*) tn_last=0 ;; esac
    [ $((tn_now - tn_last)) -ge "${QUEUE_TURN_TICK_SECONDS:-120}" ] || return 0
  fi
  printf '%s\n' "$tn_now" > "$flaky_dir/turn.tick" 2>/dev/null || true
  if [ -s "$flaky_dir/turn.handover" ] && [ -s "$flaky_dir/rush.paused" ]; then
    ! command -v turn_hand_refs >/dev/null 2>&1 || turn_hand_refs "$tn_pr"
    awk -F'\t' -v OFS='\t' -v h=" $(tr '\n' ' ' < "$flaky_dir/turn.handover") " -v b="$tn_pr" 'NF >= 6 && $6 == "batch" && index(h, " " $5 " ") { $5 = b } { print }' "$flaky_dir/rush.paused" > "$flaky_dir/rush.paused.new" 2>/dev/null && mv "$flaky_dir/rush.paused.new" "$flaky_dir/rush.paused" || true
  fi
  : > "$flaky_dir/turn.handover" 2>/dev/null || true
  tn_at=$({ cat "$flaky_dir/batch.state" 2>/dev/null || true; } | awk -F'\t' '$1 == "started" && $2 ~ /^[0-9]+$/ { s = $2 } END { print s }')
  if [ "$(turn_live_step "$((tn_now - ${tn_at:-$tn_now}))" "queued" "$(( ${QUEUE_TURN_BATCH_MINUTES:-30} * 60 ))" 0)" = over ] && [ "$(turn_batch_live "$tn_pr")" = over ]; then
    turn_over_say "$tn_pr" over; turn_release_for "$tn_pr"; return 0
  fi
  turn_hold "$tn_pr" "$({ cat "$flaky_dir/batch.state" 2>/dev/null || true; } | awk -F'\t' '($1 == "member" || $1 == "dropped") && $2 != "" { printf "%s ", $2 }')"
  return 0
}

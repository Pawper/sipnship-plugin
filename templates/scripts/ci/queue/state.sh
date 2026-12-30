#!/bin/sh
# The merge queue's state: the writes to GitHub, the API budget, the facts
# about a pull request, the log line, the lock and the exit trap. Sourced by
# scripts/ci/merge-queue.sh; functions only, run from its variables.

# gh_write ARGS: every gh call that changes GitHub goes through here, with
# QUEUE_MERGE_TOKEN when it is set (a token whose changes start follow-on
# workflows), else GH_TOKEN. Reads keep GH_TOKEN.
gh_write() { case "$*" in *"/dispatches "*) ! command -v start_as_sipnship >/dev/null 2>&1 || ! start_as_sipnship "$@" || return 0 ;; esac; GH_TOKEN="${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}" gh "$@"; }

# queue_log_post (the queue's standing-log writes, #2319) lives in queue/log-post.sh to keep
# this file small. Guarded, never fatal: a test sourcing this file alone has no $here.
[ -z "${here:-}" ] || [ ! -f "$here/queue/log-post.sh" ] || . "$here/queue/log-post.sh"

[ -z "${here:-}" ] || [ ! -f "$here/queue/file-lock.sh" ] || . "$here/queue/file-lock.sh" # queue_lock_claim (#4496)
# set_repo_var NAME VALUE: a repository variable, which the scheduled
# drain workflow reads as vars.NAME. Needs a token that can administer the
# repository (the owner's own gh sign-in can).
set_repo_var() {
  gh_write api -X PATCH "repos/{owner}/{repo}/actions/variables/$1" -f name="$1" -f value="$2" >/dev/null 2>&1 \
    || gh_write api -X POST "repos/{owner}/{repo}/actions/variables" -f name="$1" -f value="$2" >/dev/null 2>&1
}
iso_utc() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }

say() { q_saying=1; echo "$1" || true; q_saying=; printf '%s %s\n' "$(date '+%H:%M')" "$1" >> "$log_file" 2>/dev/null || true; }
hhmm() { date -u -d "@$1" +%H:%M 2>/dev/null || date -u -r "$1" +%H:%M 2>/dev/null || echo "$1"; }

# rate_budget, rate_guard, rate_stop and rate_ok: the REST budget guard and back-off, in
# queue/rate-lib.sh (#2513) to keep this file small. Guarded, as queue_log_post above.
[ -z "${here:-}" ] || [ ! -f "$here/queue/rate-lib.sh" ] || . "$here/queue/rate-lib.sh"

# Pull request facts through REST, one call per pull request, cached for
# sixty seconds. pr_field N COL: 1 head ref, 2 head sha, 3 title, 4 draft,
# 5 mergeable_state, 6 base ref, 7 state, 8 labels (comma separated, for
# full_run_decide: no extra call, the one pull request read already carries
# them). pr_rollup SHA: the check-runs of a commit as one word, none, red,
# pending or green.
pr_tsv() {
  pt_f="$flaky_dir/pr-$1.tsv"
  # One find tells whether the cache is under a minute old (a date and two stats cost three starts).
  if [ ! -s "$pt_f" ] || [ -z "$(find "$pt_f" -mmin -1 2>/dev/null)" ]; then
    if gh api "repos/{owner}/{repo}/pulls/$1" --jq '[.head.ref, .head.sha, .title, (.draft | tostring), (.mergeable_state // ""), .base.ref, .state, ([.labels[].name] | join(","))] | @tsv' > "$pt_f.tmp" 2>"$gh_err"; then
      mv "$pt_f.tmp" "$pt_f"
    else
      rm -f "$pt_f.tmp" 2>/dev/null; rate_stop
    fi
  fi
  # read is a builtin; the file is one line.
  { IFS= read -r pt_line < "$pt_f" 2>/dev/null || true; printf '%s\n' "$pt_line"; }
}
pr_field() { pr_tsv "$1" | awk -F'\t' -v n="$2" '{ sub(/\r$/, ""); print $n }'; }
# job_real_outcome JOB_ID CONCLUSION: a cancelled job whose own step failed
# is a failure (job_outcome); one REST call, only for a cancelled job.
job_real_outcome() {
  case "$2" in
    cancelled|canceled) job_outcome "$2" "$(gh api "repos/{owner}/{repo}/actions/jobs/$1" --jq '[.steps[]?.conclusion // empty] | join(" ")' 2>/dev/null)" ;;
    *) echo "$2" ;;
  esac
}
# check_lines SHA: "name<TAB>outcome" per check run, with job_real_outcome.
check_lines() {
  ! reads_have runs "$1" 2>/dev/null || { reads_lines "$1"; return 0; } # this round read it (queue/reads.sh)
  gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)\t\(.conclusion // .status)\t\(.id)"' 2>"$gh_err" \
  | tr -d '\r' | while IFS="$(printf '\t')" read -r cl_name cl_out cl_id; do
    printf '%s\t%s\n' "$cl_name" "$(job_real_outcome "$cl_id" "$cl_out")"
  done
}
# line_roll is in queue/line-read.sh (sourced by merge-queue.sh); alone, only the plain word.
pr_rollup() {
  pr_lines=$(check_lines "$1" || { rate_stop; echo; })
  if command -v line_roll >/dev/null 2>&1; then line_roll "$pr_lines" "$1"
  else rest_rollup_named "$pr_lines" "${QUEUE_SUMMARY_CHECK:-CI passed}"; fi
}

unlock() { if [ "$have_lock" = yes ]; then rm -f "$lock_file" 2>/dev/null; remote_lock_release; fi; have_lock=no; }
# queue_exit: the one exit trap. The queue never stops without a word:
# under set -e a failing command ends it at once, and twice that was a
# drain exiting 1 with nothing printed, overnight, so nothing merged. A
# drain run in a session also clears its "draining" mark here.

# fetch_base [REFSPEC...]: fetch main (and REFSPEC), retrying when it
# fails. Another fetch in the same repository moving origin/main at that
# moment fails ours with "cannot lock ref ... is at X but expected Y"; one
# lost race once ended a batch of four green pull requests, and the drain
# called the round "nothing green". Three tries, a few seconds apart; the
# last failure is said and returned, never read as nothing to merge.
fetch_base() {
  fb_try=1
  while :; do
    if gitb fetch -q origin "$base" "$@" 2>"$flaky_dir/fetch.err"; then return 0; fi
    if [ "$fb_try" -ge 3 ]; then
      echo "Could not fetch $base: $(head -n 1 "$flaky_dir/fetch.err" 2>/dev/null | tr -d '\r')" >&2
      return 1
    fi
    fb_try=$((fb_try + 1))
    sleep 3
  done
}

# publish_now MODE [OPEN]: write the queue's state to the Merge queue issue (scripts/ci/publish-state.sh, spec 001), when the project
# has switched it on. Bounded, never fatal. publish_cap: "timeout N" when QUEUE_PUBLISH_SECONDS is set, so the exit trap's last picture
# never holds the run. publish_open: the open changes' file the picture reads instead of the board: OPEN, else for a batch's picture
# in a drain the round's own list when under ten minutes old, since reading every change again was 41 of a pass's 96 calls (#5431).
publish_cap() { [ -z "${QUEUE_PUBLISH_SECONDS:-}" ] || ! command -v timeout >/dev/null 2>&1 || printf 'timeout %s' "$QUEUE_PUBLISH_SECONDS"; }
publish_open() { if [ -n "${2:-}" ]; then echo "$2"; elif [ "$1" = batch ] && [ "${QUEUE_IN_DRAIN:-}" = 1 ] && [ -n "$(find "$flaky_dir/open.tsv" -mmin -10 2>/dev/null)" ]; then echo "$flaky_dir/open.tsv"; fi; }
publish_now() {
  [ -f "$here/publish-state.sh" ] || return 0; [ -z "${bp_pid:-}" ] || batch_picture_wait || return 0 # a batch's picture still going (#6119, queue/gather.sh)
  po=$(publish_open "$1" "${2:-}"); QUEUE_BASE="$base" QUEUE_DIR="$flaky_dir" $(publish_cap) sh "$here/publish-state.sh" --mode "$1" ${po:+--open "$po"} 2>>"$flaky_dir/publish.err" | while IFS= read -r pn_l; do say "$pn_l"; done
  return 0
}

# remote_drain_stuck RUNS NOW: a Queue drain that has sat queued on GitHub
# past QUEUE_STUCK_SECONDS (default ten minutes) never started a job; it is
# named here and no longer blocks a local landing (remote_drain_reason).
remote_drain_stuck() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" -v stuck="${QUEUE_STUCK_SECONDS:-600}" '
    NR == 1 && NF >= 3 && $1 != "" && $2 == "queued" && now - ($3 + 0) > stuck {
      printf "the Queue drain on GitHub (run %s) has sat queued for %d minute(s) and started no job\n", $1, int((now - ($3 + 0)) / 60)
      exit
    }'
}

# drain_retry_once: a drain that ended in failure while requests were open
# starts one more drain within minutes, once. "Once" is a repository variable
# read by every machine, so a retry that fails on another runner is not
# retried again for QUEUE_RETRY_GAP seconds (default 1800).
drain_retry_once() {
  [ -f "$flaky_dir/requests.open" ] || return 0
  [ -f .github/workflows/queue-drain.yml ] || return 0
  dr_now=$(date +%s)
  dr_last=$(gh api "repos/{owner}/{repo}/actions/variables/QUEUE_DRAIN_RETRIED" --jq .value 2>/dev/null | tr -d '\r')
  # A variable that does not exist answers 404 with a JSON body; that text
  # once reached the arithmetic below and ended the drain with its lock held.
  # Anything that is not a plain number reads as "not set".
  case "$dr_last" in ''|*[!0-9]*) dr_last=0 ;; esac
  [ $(( dr_now - ${dr_last:-0} )) -ge "${QUEUE_RETRY_GAP:-1800}" ] 2>/dev/null || return 0
  set_repo_var QUEUE_DRAIN_RETRIED "$dr_now" || true
  if gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/queue-drain.yml/dispatches" -f ref="$base" >/dev/null 2>&1; then
    say "The drain stopped while requests were open; one more drain is started, once."
  fi
  return 0
}

queue_pipe_exit() { [ -z "${qe_in:-}${q_saying:-}" ] || return 0; printf 'closed pipe during: %s\n' "${queue_step:-starting}" > "$flaky_dir/pipe.step" 2>/dev/null || true; exit 141; } # this shell wrote to a pipe nobody reads: it keeps its step and ends as before (141), through the exit trap, which names it; inside the exit trap, or in say (the line is in the log too), it only fails the write
queue_exit() {
  qe_rc=$?; qe_in=yes # in the exit trap a write nobody reads fails and the shell leaves with its own status (queue_pipe_exit)
  # A batch ends with the run: nothing stale is drawn after it.
  : > "$flaky_dir/batch.state" 2>/dev/null || true
  # The last word on the issue: idle, with what landed.
  case "${mode:-}" in drain|serial|batch) QUEUE_PUBLISH_SECONDS=${QUEUE_EXIT_PUBLISH_SECONDS:-60} publish_now idle ;; esac
  # The console's "what the queue is doing now" line ends with the run.
  : > "$flaky_dir/now" 2>/dev/null || true
  if [ "$qe_rc" -ne 0 ]; then
    echo "merge-queue.sh stopped (exit $qe_rc) during: $queue_step" >&2 2>/dev/null || true
    printf '%s %s\n' "$(date '+%H:%M')" "stopped (exit $qe_rc) during: $queue_step" >> "$log_file" 2>/dev/null || true
  fi
  if [ -n "${local_drain_mark:-}" ]; then set_repo_var QUEUE_LOCAL_DRAIN_UNTIL "" >/dev/null 2>&1 || true; fi
  # The run's last word, in the log as well as the terminal, after the
  # deploy and after the lock goes: four watchers once waited on a "queue
  # done" that only the terminal saw.
  if [ "$have_lock" = yes ]; then
    unlock
    { if [ "$qe_rc" -eq 0 ]; then echo "queue done; $(landed_say)"; else echo "queue stopped (exit $qe_rc); $(landed_say)"; fi || true; } 2>/dev/null
    printf '%s %s\n' "$(date '+%H:%M')" "queue done (exit $qe_rc); lock released; $(landed_say)" >> "$log_file" 2>/dev/null || true
  fi
  # The retry comes after the lock is gone: nothing it does can leave the
  # lock behind, and the drain it starts finds the lock free.
  if [ "${mode:-}" = drain ] && { [ "$qe_rc" -ne 0 ] || [ -f "$flaky_dir/requests.failed" ]; }; then drain_retry_once || true; fi
}
take_lock() {
  [ -z "$QUEUE_LOCKED" ] || { trap queue_child_exit EXIT; trap queue_pipe_exit PIPE; return 0; } # a landing a drain started: no lock to release, but its end is still said (#3153)
  l=$(cat "$lock_file" 2>/dev/null || true)
  lpid=${l%%	*}
  alive=no; [ -n "$lpid" ] && kill -0 "$lpid" 2>/dev/null && alive=yes
  why=$(queue_lock_reason "$l" "$(date +%s)" "$alive")
  if [ -z "$why" ] && [ -z "${GITHUB_ACTIONS:-}" ]; then
    # The Queue drain workflow on GitHub is a queue too: one REST call, and a
    # failed call (no network, rate limit) never blocks.
    if rr=$(gh api "repos/{owner}/{repo}/actions/workflows/queue-drain.yml/runs?per_page=5" --jq '.workflow_runs[] | select(.status == "in_progress" or .status == "queued") | [.id, .status, .created_at] | @tsv' 2>/dev/null); then
      IFS="	" read -r r_id r_st r_at <<EOF_RUN
$(printf '%s\n' "$rr" | head -n 1)
EOF_RUN
      rruns=""
      if [ -n "$r_id" ]; then rruns=$(printf '%s\t%s\t%s' "$r_id" "$r_st" "$(iso_epoch "$r_at")"); fi
      why=$(remote_drain_reason "$rruns" "$(date +%s)"); [ -z "$why" ] || remote_id=$r_id
      [ -n "$why" ] || { stuck=$(remote_drain_stuck "$rruns" "$(date +%s)"); [ -z "$stuck" ] || say "$stuck; going on without it."; }
    else
      echo "Could not check whether the Queue drain is running on GitHub; going on."
    fi
  fi
  if [ -n "$why" ]; then
    # A run on GitHub is quoted by its own current step; this machine's log is another run's.
    last=""; if [ -n "${remote_id:-}" ]; then last=$(gh api "repos/{owner}/{repo}/actions/runs/$remote_id/jobs" --jq '[.jobs[].steps[]? | select(.status == "in_progress") | .name][0] // empty' 2>/dev/null | tr -d '\r'); [ -z "$last" ] || last="step \"$last\""; else last=$(tail -n 1 "$flaky_dir/log" 2>/dev/null | cut -c1-160); fi
    st=""; [ -n "${remote_id:-}" ] || st=$(cat "$flaky_dir/drain.state" 2>/dev/null | head -n 1)
    [ -n "$st" ] && last="$st; ${last}"
    follow="tail -f .scratch/queue/log"; [ -z "${remote_id:-}" ] || follow="gh api repos/{owner}/{repo}/actions/runs/$remote_id/jobs, its own log on GitHub"
    remote_lock_owe; queue_busy_say "$why" "$last" "Follow it with $follow."
  fi
  # The lock every queue sees, on GitHub (queue/lock.sh), before this checkout's own.
  # How long that took is kept for Cost (spec 005, "Cost shows where a landing's
  # time went"): every pull request this pass lands shares the one number,
  # read by publish-state.sh and sent with each landing. Best-effort: never
  # read back here, so it cannot change what the queue does.
  tl_lock_begin=$(date +%s)
  remote_lock_take
  printf '%s\n' "$(( $(date +%s) - tl_lock_begin ))" > "$flaky_dir/lock-wait.seconds" 2>/dev/null || true
  queue_lock_claim || queue_lock_lost
  have_lock=yes; rm -f "$flaky_dir/landed.run" 2>/dev/null || true # what this run lands is named in its last line (#6912)
  printf '%s %s\n' "$(date '+%H:%M')" "lock taken by --$mode (pid $$)" >> "$log_file" 2>/dev/null || true
  QUEUE_LOCKED=1; export QUEUE_LOCKED
  trap queue_exit EXIT; trap queue_pipe_exit PIPE
}

iso_epoch() { # ISO 8601 -> epoch seconds, GNU or BSD date
  [ -n "$1" ] || { echo 0; return; }
  date -u -d "$1" +%s 2>/dev/null || date -u -j -f "%Y-%m-%dT%H:%M:%SZ" "$1" +%s 2>/dev/null || echo 0
}

# ci.yml has no push trigger (main gets no run from a landing's own push,
# whichever token made it), so a landing on $base always starts one itself
# here, or main would stay unproven until the hourly gate (#2973). A fresh
# batch branch is different: with no queue App and no QUEUE_TOKEN the drain
# works with the workflow's own token (QUEUE_OWN_TOKEN=yes), under which a
# pull request opened by that token starts no run by itself, but a
# dispatched run does (GitHub's documented exception), so the queue starts
# CI there itself too; with a real token, opening the pull request already
# starts it. The run is reported on that commit like any other, so the
# batch's required check counts it (scripts/ci/QUEUE.md, "With no queue App").
ci_dispatch() {
  if [ "$1" != "$base" ]; then
    [ "${QUEUE_OWN_TOKEN:-}" = yes ] && [ -z "${QUEUE_MERGE_TOKEN:-}" ] || return 0
  fi
  if gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/ci.yml/dispatches" -f ref="$1" >/dev/null 2>&1; then
    say "Started CI on $1."
    # Marked only for $base: a second place that would start main's own
    # check again for the same landing (main_gate_now) stands down instead
    # (#3117: two full checks a minute apart, for one commit, held every
    # green change behind a stale red-main issue for over an hour).
    [ "$1" != "$base" ] || { [ -z "${flaky_dir:-}" ] || { mkdir -p "$flaky_dir" 2>/dev/null || true; : > "$flaky_dir/main-dispatched" 2>/dev/null || true; }; }
  elif [ "$1" = "$base" ] && ! grep -v '^[[:space:]]*#' .github/workflows/ci.yml 2>/dev/null | grep -q workflow_dispatch && grep -q '^  push:' .github/workflows/ci.yml 2>/dev/null; then say "ci.yml has no workflow_dispatch trigger, so nothing was started on $1; its own push run checks it."
  else
    say "Could not start CI on $1; start it from the Actions page."
  fi
}

# main_wait_state HEAD: "pending" while HEAD's check truly runs, read from
# the rollup or the run list itself (#3073); "green"/"red" with a result;
# "" with no HEAD; "none" on a second look with still nothing, never
# waited on forever (#2973, #3073). Only the check workflow's own runs count,
# never the drain's or the drive's look in flight on the commit (#3305); the
# run waited on is kept by number in $flaky_dir/mainwait-run.
main_wait_state() {
  [ -n "${1:-}" ] || { echo ""; return 0; }
  mw_r=$(pr_rollup "$1")
  case "$mw_r" in green|red) echo "$mw_r"; return 0 ;; esac; if command -v batch_proves >/dev/null 2>&1 && batch_proves "$1"; then echo green; return 0; fi # the batch's own run proved this code (#3695, queue/old-batch.sh)
  mw_rows=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?head_sha=$1&per_page=10" --jq '.workflow_runs[] | [(.id | tostring), .status, (.conclusion // ""), (.run_number | tostring)] | @tsv' 2>/dev/null | tr -d '\r')
  mw_run=$(printf '%s\n' "$mw_rows" | awk -F'\t' '$2 != "" && $2 != "completed" { print ($4 != "" ? $4 : $1); exit }')
  if [ -n "$mw_run" ]; then [ -z "${flaky_dir:-}" ] || printf '%s\n' "$mw_run" > "$flaky_dir/mainwait-run" 2>/dev/null || true; echo pending; return 0; fi
  case $(printf '%s\n' "$mw_rows" | awk -F'\t' '$2 == "completed" { print $3; exit }') in success) echo green; return 0 ;; failure|timed_out) echo red; return 0 ;; esac
  if [ "$mw_r" = pending ] && [ -z "$mw_rows" ]; then echo pending; return 0; fi
  mw_mark=""; [ -z "${flaky_dir:-}" ] || mw_mark="$flaky_dir/mainwait-$1"
  if [ -n "$mw_mark" ]; then [ ! -f "$mw_mark" ] || { echo none; return 0; }; mkdir -p "$flaky_dir" 2>/dev/null || true; : > "$mw_mark" 2>/dev/null || true; fi
  ci_dispatch "$base"; say "Started main's own check on $1: it had none running yet."; echo pending
}

# A change that lands one at a time lands on its pull request checks, which do
# not run the tests; the batch's one full run is the tests' gate and a serial
# landing has none. Main's own full run is the net: started at once after the
# last serial landing (not waiting for the hourly gate and its quiet time), so
# a red main opens the red-main issue within one run instead of an hour and a
# half later. serial_landed_note marks a landing; main_gate_now starts the run
# once, and only when a landing was marked. With the workflow's own token, or
# when serial_one's own ci_dispatch already started one for this landing
# (marked in ci_dispatch itself, read and spent here), nothing more is
# started: two full checks for the same commit, a minute apart, once held
# every green change behind a stale red-main issue for over an hour (#3117).
serial_landed_note() { : > "$flaky_dir/serial-landed" 2>/dev/null || true; }
main_gate_now() {
  [ -f "$flaky_dir/serial-landed" ] || return 0
  rm -f "$flaky_dir/serial-landed" 2>/dev/null || true
  [ "${QUEUE_OWN_TOKEN:-}" = yes ] && [ -z "${QUEUE_MERGE_TOKEN:-}" ] && return 0
  if [ -f "$flaky_dir/main-dispatched" ]; then
    rm -f "$flaky_dir/main-dispatched" 2>/dev/null || true
    say "Main's own check for this landing was already started directly; nothing more started."
    return 0
  fi
  if gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/ci.yml/dispatches" -f ref="$base" >/dev/null 2>&1; then
    say "Started main's full run now: a change landed on its pull request checks alone, and a red main should be seen within one run."
  else
    say "Could not start main's full run after a change landed on its checks alone; the hourly gate will run it."
  fi
}

# The workflow's own token may not change workflow files. Said plainly when a
# refused merge names them: that change waits for a drain run on a machine.
workflow_wait_note() {
  [ "${QUEUE_OWN_TOKEN:-}" = yes ] || return 0
  grep -qi 'workflow' "$1" 2>/dev/null || return 0
  printf ' This change touches workflows, which the workflow'"'"'s own token cannot land; it waits for a drain run on your machine (sh scripts/ci/merge-queue.sh --drain).'
}

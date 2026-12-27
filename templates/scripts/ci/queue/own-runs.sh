#!/bin/sh
# No build machine works for a change that has landed or closed (#5215). Sourced by merge-queue.sh; functions only.
# The queue already stops a change's own run when it puts the change into a batch (queue/batch.sh). A run can be
# started again after that (queue/line-lease.sh gives each open change its checks back when the line goes off),
# and nothing reads it once the change is on the default branch. So a landing stops it, and so does every round of
# a drain that meets one.

# own_run_say LINE: into the queue's log, and never into what a caller captures.
own_run_say() { if command -v say >/dev/null 2>&1; then say "$1" >&2; else echo "$1" >&2; fi; }

# own_run_left ID: what stopping run ID now leaves unspent, in words, read before it is stopped. The minutes are an
# estimate from the run's own finished parts (those a minute or longer); with none finished, only the count is said.
own_run_left() {
  gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | [.status, (if .status == "completed" and .started_at and .completed_at then ((.completed_at | fromdateiso8601) - (.started_at | fromdateiso8601)) elif .status == "in_progress" and .started_at then (now - (.started_at | fromdateiso8601)) else 0 end | floor)] | @tsv' 2>/dev/null \
    | tr -d '\r' | awk -F'\t' '
      $1 == "completed" { if ($2 >= 60) { sum += $2; n++ }; next }
      NF { left++; gone[left] = $2 }
      END {
        if (!left) exit
        if (!n) { printf "%d part(s) not finished", left; exit }
        mean = sum / n
        for (i = 1; i <= left; i++) if (mean > gone[i]) rest += mean - gone[i]
        printf "%d part(s) not finished, about %d machine minute(s) not spent", left, int(rest / 60 + 0.5)
      }'
}

# own_run_stop ID WHY: stop run ID; one that ignores the cancel (a job already picked up) is force-cancelled.
own_run_stop() {
  ors_left=$(own_run_left "$1")
  gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$1/cancel" >/dev/null 2>&1 || true
  sleep "${OWN_RUN_WAIT:-5}"
  if [ "$(gh api "repos/{owner}/{repo}/actions/runs/$1" --jq .status 2>/dev/null | tr -d '\r')" != completed ]; then
    gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$1/force-cancel" >/dev/null 2>&1 || { own_run_say "  Could not stop run $1: $2"; return 0; }
  fi
  own_run_say "  Stopped run $1: $2${ors_left:+ ($ors_left)}."
}

# own_runs_dispatched: "id number" for each unfinished run the line started for one change on the default branch
# (ci.yml's run-name, "dispatched (part) for #N").
own_runs_dispatched() {
  gh api "repos/{owner}/{repo}/actions/runs?branch=${base:-main}&event=workflow_dispatch&per_page=100" --jq '.workflow_runs[] | select(.status != "completed") | [.id, .display_title] | @tsv' 2>/dev/null \
    | tr -d '\r' | sed -n 's/^\([0-9][0-9]*\)	dispatched (.*) for #\([0-9][0-9]*\)$/\1 \2/p'
}

# stop_landed_runs PR: after PR landed, every run of its own still waiting or in progress is stopped. The default
# branch's own runs and a fork's branch (its name may be anyone's) are never touched by name. Never fails.
stop_landed_runs() {
  slr_f=${flaky_dir:+$flaky_dir/own-branch-$1} # the look before the merge left it (batch_members_open, #6229): a branch keeps its name
  if [ -n "$slr_f" ] && [ -f "$slr_f" ]; then slr_branch=$(cat "$slr_f" 2>/dev/null) || slr_branch=""
  else slr_branch=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq 'select(.head.repo.full_name == .base.repo.full_name) | .head.ref' 2>/dev/null | tr -d '\r') || slr_branch=""; fi
  slr_ids=""
  case "$slr_branch" in
    ''|"${base:-main}") ;;
    *) slr_ids=$(gh api "repos/{owner}/{repo}/actions/runs?branch=$slr_branch&per_page=50" --jq '.workflow_runs[] | select(.status != "completed" and (.event == "pull_request" or .event == "workflow_dispatch")) | .id' 2>/dev/null | tr -d '\r') || slr_ids="" ;;
  esac
  for slr_id in $slr_ids $(own_runs_dispatched | awk -v n="$1" '$2 == n { print $1 }'); do
    own_run_stop "$slr_id" "#$1 has landed, so nothing reads its own run"
  done
}

# stop_ended_runs: each round of a drain: a run whose change merged or closed, or whose commit a newer one replaced
# (cancel-ended-runs.sh, which otherwise runs only between drains), and a line's run for a closed change. Never fails.
stop_ended_runs() {
  if [ -f "$here/cancel-ended-runs.sh" ]; then
    sh "$here/cancel-ended-runs.sh" 2>/dev/null | tr -d '\r' | grep '^Cancelled run' | while IFS= read -r ser_line; do own_run_say "  $ser_line"; done
  fi
  own_runs_dispatched | while read -r ser_id ser_pr; do
    [ "$(gh api "repos/{owner}/{repo}/pulls/$ser_pr" --jq .state 2>/dev/null </dev/null | tr -d '\r')" = closed ] || continue
    own_run_stop "$ser_id" "#$ser_pr is closed, so nothing reads this run" </dev/null
  done
  return 0
}

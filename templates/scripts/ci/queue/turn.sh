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
# one of KEEP (the batches, their members, the rushed changes, rush test heads, held and paused changes), nor a run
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
# batch's run names the batch; any other pause keeps the rush's words.
turn_paused_say() {
  tps_b=$(awk -F'\t' -v n="$1" '$1 == n { if ($6 == "batch") b = $5; else r = 1 } END { if (!r) print b }' "$flaky_dir/rush.paused" 2>/dev/null || true)
  if [ -n "$tps_b" ]; then printf 'Paused, waiting its turn while batch #%s runs its check; it starts again by itself once the batch lands or is closed' "$tps_b"; else printf '%s' "${RUSH_PAUSED_SAY:-Paused for a rush change}"; fi
  return 0
}

# turn_keep BATCH MEMBERS: every pull request never kept waiting: BATCH and MEMBERS, the rushed changes, and from one
# list of the open pull requests the batches, rush test heads, and held or paused changes. Ends non-zero when the
# list cannot be read, so a failed read stops nothing.
turn_keep() {
  tk_open=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select(((.body // "") | (contains("<!-- merge-queue:batch -->") or contains("<!-- merge-queue:rush -->") or startswith("One integration run for the pull requests below") or (gsub("\r"; "") | split("\n") | any(test("^\\s*queue:\\s*hold"; "i"))))) or ([.labels[].name | ascii_downcase] | any(. == "queue:hold" or . == "hold" or . == "queue:paused"))) | .number' 2>/dev/null) || return 1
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
  turn_release "$(awk -F'\t' -v b="$1" 'NF >= 6 && $6 == "batch" && $5 == b && !seen[$1]++ { print $1 }' "$flaky_dir/rush.paused" 2>/dev/null | tr '\n' ' ')"
  return 0
}

# turn_settle IN_RUN MEMBERS: the drain's settling of open batches, before it ends for a batch in its run
# (merge-queue.sh). IN_RUN are the batches still in their run, MEMBERS every open batch's members and itself. The
# pauses a dead run left are read back first (rush_paused_load); every change kept waiting for a batch no longer in
# its run starts again; then, for the first batch in its run, the rest are kept waiting.
turn_settle() {
  rush_paused_load
  if [ -s "$flaky_dir/rush.paused" ]; then turn_release "$(turn_release_rows "$(cat "$flaky_dir/rush.paused" 2>/dev/null || true)" "${1:-}" "${2:-}" | tr '\n' ' ')"; fi
  turn_hold "$(printf '%s\n' ${1:-} | awk 'NF { print; exit }')" "${2:-}"
  return 0
}

# turn_now: the queue's own batch, at its start and at each tick of its run: the batch from its record, its members
# (planned, merged or dropped) kept.
turn_now() {
  turn_on || return 0
  tn_pr=$(rush_batch_pr)
  [ -n "$tn_pr" ] || return 0
  turn_hold "$tn_pr" "$({ cat "$flaky_dir/batch.state" 2>/dev/null || true; } | awk -F'\t' '($1 == "member" || $1 == "dropped") && $2 != "" { printf "%s ", $2 }')"
  return 0
}

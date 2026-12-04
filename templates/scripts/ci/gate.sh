#!/bin/sh
# Main's full gate after a quiet hour (gate-lib.sh says why).
#   sh scripts/ci/gate.sh decide [EVENT]  in the scheduled run's "gate" job:
#       prints "run" or "skip: <why>"; GATE_QUIET_MINUTES is the quiet time
#   sh scripts/ci/gate.sh last            the last gate that ran its tests:
#       "head-sha<TAB>conclusion<TAB>created-epoch", or nothing
#   sh scripts/ci/gate.sh why             "nostart" when the last gate was red with no test job
#       started (GitHub did not start the jobs); nothing otherwise
#   sh scripts/ci/gate.sh early-red       the line for a gate that failed before its
#       tests started (nothing when none did); early-red-count: how many in a row
#   sh scripts/ci/gate.sh failing         the last gate's failing tests, when it
#       failed: "part: test" per line, at most five, read from the failed
#       jobs' annotations; nothing when it passed or named none
#   sh scripts/ci/gate.sh inflight        the other runs of main waiting or running,
#       one line each (main-cover-lib.sh says the columns) (#4002)
#   sh scripts/ci/gate.sh landings [SHA]  the landings since the last green full
#       run, up to SHA (default main), newest first, one title per line
# Only a landing's own run of main (workflow_dispatch, on main) can stand aside
# (see cover); any read that fails means the tests run.
# The last gated head is read from GitHub, never kept in a file: the
# newest completed runs of ci.yml on main (the hourly schedule, or a
# landing's own dispatched check, which a workflow_dispatch run always
# runs in full too, #2973), and of those the first whose tests job ran.
# Needs GH_TOKEN; REST only.
here=$(dirname "$0")
. "$here/gate-lib.sh"
cover_lib=no; [ ! -f "$here/main-cover-lib.sh" ] || { . "$here/main-cover-lib.sh"; cover_lib=yes; } # a project with this script and not the library: the tests run, no list
wf=${QUEUE_CI_WORKFLOW:-ci.yml}
to_epoch() { date -u -d "$1" +%s 2>/dev/null || date -u -j -f %Y-%m-%dT%H:%M:%SZ "$1" +%s 2>/dev/null; }
# runs_tsv [HEAD]: with HEAD, the scan ends at the first run on another head
# (the decision only asks whether HEAD was gated), so it costs one call a run
# on main's own head, never one for every run of the day. branch=main already
# excludes an ordinary pull request's own run (its branch is its head
# branch, not main); no event filter, so a landing's own dispatched check on
# main counts exactly as the hourly schedule does.
runs_tsv() {
  only=${1:-}
  gh api "repos/{owner}/{repo}/actions/workflows/$wf/runs?branch=main&status=completed&per_page=24" \
    --jq '.workflow_runs[] | [.id, .head_sha, (.conclusion // ""), .created_at] | @tsv' 2>/dev/null | tr -d '\r' \
    | while IFS="	" read -r id sha conc at; do
        [ -z "$only" ] || [ "$sha" = "$only" ] || break
        ran=$(gh api "repos/{owner}/{repo}/actions/runs/$id/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("tests")) | select(.conclusion != "skipped")] | if length > 0 then "yes" else "no" end' 2>/dev/null | tr -d '\r')
        printf '%s\t%s\t%s\t%s\t%s\n' "$sha" "$conc" "$(to_epoch "$at")" "${ran:-no}" "$id"
        if [ "$ran" = yes ]; then [ "$conc" = cancelled ] || break; fi
      done
}
# inflight: the other runs of main that wait or run, one line each: id, sha,
# status, created-epoch, event, gate (yes when its gate job is not skipped:
# a run for one pull request has it skipped), tests (yes when it has a tests job
# that is not skipped and has not finished). A run whose time or jobs could not
# be read is left out, so a failed read never adds a reason to stand aside.
inflight() {
  for st in queued waiting in_progress; do
    gh api "repos/{owner}/{repo}/actions/workflows/$wf/runs?branch=main&status=$st&per_page=20" --jq '.workflow_runs[] | [.id, .head_sha, .status, .created_at, .event] | @tsv' 2>/dev/null | tr -d '\r' \
      | while IFS="	" read -r id sha s at ev; do
          [ "$id" != "${GITHUB_RUN_ID:-}" ] || continue
          [ -n "$id" ] && [ -n "$at" ] || continue
          gt=$(gh api "repos/{owner}/{repo}/actions/runs/$id/jobs?per_page=100" --jq '[([.jobs[] | select(.name == "gate") | select(.conclusion != "skipped")] | length > 0), ([.jobs[] | select(.name | startswith("tests")) | select(.conclusion != "skipped") | select(.status != "completed")] | length > 0)] | map(if . then "yes" else "no" end) | @tsv' 2>/dev/null | tr -d '\r')
          [ -n "$gt" ] || continue
          printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$sha" "$s" "$(to_epoch "$at")" "$ev" "${gt%%	*}" "${gt#*	}"
        done
  done
}
# green_head: the head of the newest finished run of main, of any event, whose
# tests ran and passed. A run that stood aside, or an hourly run that skipped, is
# a success with its tests skipped, so each candidate's jobs are read, newest
# first, at most ten; unknown (nothing printed) after that.
green_head() {
  gh api "repos/{owner}/{repo}/actions/workflows/$wf/runs?branch=main&status=success&per_page=10" --jq '.workflow_runs[] | [.id, .head_sha] | @tsv' 2>/dev/null | tr -d '\r' \
    | while IFS="	" read -r id sha; do
        ran=$(gh api "repos/{owner}/{repo}/actions/runs/$id/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith("tests")) | select(.conclusion == "success")] | length' 2>/dev/null | tr -d '\r')
        if [ "${ran:-0}" -gt 0 ]; then echo "$sha"; break; fi
      done
}
# cover: a landing's own run of main (workflow_dispatch on main, no pull request
# number: the gate job does not run for one) stands aside only when BOTH a newer
# landing's run is in line AND tests of main are in line or running in another run
# (main-cover-lib.sh cover_decide). Prints "run" or "skip: ...". Unreadable own
# start time or run list: run.
cover() {
  [ "$cover_lib" = yes ] || { echo run; return; }
  c_at=$(gh api "repos/{owner}/{repo}/actions/runs/${GITHUB_RUN_ID:-0}" --jq .created_at 2>/dev/null | tr -d '\r')
  [ -n "$c_at" ] || { echo run; return; }
  cover_decide "${GITHUB_SHA:-}" "$(to_epoch "$c_at")" "$(inflight)"
}
case "$1" in
  inflight) inflight ;;
  landings)
    # Three reads when the newest finished run proved main (the runs, its jobs,
    # the commits); one more for each run before it that did not, at most nine.
    # The commits are read newest first (the compare read answers oldest first
    # and would drop the newest landings of a long range), cut at the green head.
    [ "$cover_lib" = yes ] || exit 0
    lg_from=$(green_head); lg_to=${2:-main}
    [ -n "$lg_from" ] || exit 0
    landing_subjects "$(gh api "repos/{owner}/{repo}/commits?sha=$lg_to&per_page=100" --jq '.[] | [.sha] + (.commit.message | split("\n") | [.[0], (.[2] // "")]) | @tsv' 2>/dev/null | tr -d '\r' | awk -F '\t' -v f="$lg_from" '$1 == f { exit } { print $2 "\t" $3 }')" ;;
  last) last_gated "$(runs_tsv)" ;;
  why) gate_last_why "$(runs_tsv)" ;;
  early-red) gate_early_red_line "$(runs_tsv)" ;;
  early-red-count) gate_early_red_count "$(runs_tsv)" ;;
  early-red-run) gate_early_red_run "$(runs_tsv)" ;;
  failing)
    runs=$(runs_tsv)
    [ "$(last_gated "$runs" | cut -f2)" = failure ] || exit 0
    run=$(last_gated_run "$runs")
    [ -n "$run" ] || exit 0
    lines=$(gh api "repos/{owner}/{repo}/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | select(.name | startswith("tests")) | select(.conclusion == "failure") | [.id, .name] | @tsv' 2>/dev/null | tr -d '\r' | while IFS="	" read -r jid jname; do
      gh api "repos/{owner}/{repo}/check-runs/$jid/annotations" --jq '.[] | select((.title // "") | test(" failed at ")) | .message' 2>/dev/null | awk -v n="$jname" '{ print n "	" $0 }'
    done)
    gate_failing_tests "$lines" 5 ;;
  decide)
    head=$(gh api "repos/{owner}/{repo}/commits/main" --jq '.sha + "\t" + .commit.committer.date' 2>/dev/null | tr -d '\r')
    # A landing's own run: a by-hand or queued dispatch on main itself (the gate
    # job does not run for a dispatch that names one pull request). Every other
    # run, a batch's branch or any other ref, the hourly schedule, decides as
    # it always did.
    landing=no
    [ "${2:-}" != workflow_dispatch ] || [ "${GITHUB_REF:-refs/heads/main}" != refs/heads/main ] || landing=yes
    if [ -z "$head" ]; then
      if [ "$landing" = yes ]; then echo run; else echo "skip: main cannot be read"; fi
      exit 0
    fi
    quiet=${GATE_QUIET_MINUTES:-60}
    # Not due on the quiet time alone: no run is read.
    early=$(gate_skip_early "${head%%	*}" "$(to_epoch "${head#*	}")" "$(date +%s)" "$quiet" "${2:-}")
    [ -z "$early" ] || { echo "$early"; exit 0; }
    gated=$(last_gated_ran "$(runs_tsv "${head%%	*}")")
    d=$(gate_decide "${head%%	*}" "$(printf '%s' "$gated" | cut -f1)" "$(to_epoch "${head#*	}")" "$(date +%s)" "$quiet" "${2:-}")
    if [ "$d" = run ] && [ "$landing" = yes ]; then d=$(cover); fi
    echo "$d" ;;
  *) echo "usage: gate.sh decide [EVENT] | last | early-red | early-red-count | failing | why | inflight | landings" >&2; exit 2 ;;
esac

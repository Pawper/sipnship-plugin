#!/bin/sh
# One rule, checked on every tick: no machine works for something that has ended (#3659). Every run of a pull request
# or of a dispatch on a branch (a batch's one full run, a rush's test head) that is waiting for a machine or already
# has one is traced to its reason: an open pull request for its branch, at the commit the run is for. A run with no
# such reason is cancelled and counted: its branch's pull request merged or closed (a batch closed as superseded or
# red, a landed change), or a newer commit replaced the one it is for. Main's runs are never touched here.
# REST only. The runs are listed first and the open pull requests after, and nothing younger than three minutes is
# judged: a second read made a moment later than the listing once raced a push that had just opened its pull request
# and cancelled that pull request's own run by mistake (#3581). With a hundred or more open pull requests the list
# may be cut short, so nothing is judged by it.
# Usage: sh scripts/ci/cancel-ended-runs.sh   (GH_TOKEN, GITHUB_REPOSITORY or gh's current repo)
# Sourced with ENDED_RUNS_LIB=1 it defines ended_run_reason only (the tests read it).

# ended_run_reason BRANCH SHA AGE_SECONDS OPEN_COUNT OPEN_LIST: why a run has ended, or nothing when it is still
# wanted. OPEN_LIST is one "branch sha" line for each open pull request.
ended_run_reason() {
  [ -n "$1" ] && [ "$1" != main ] || return 0
  [ "${3:-0}" -ge 180 ] 2>/dev/null || return 0
  [ "${4:-0}" -lt 100 ] 2>/dev/null || return 0
  printf '%s\n' "$5" | awk -v b="$1" -v s="$2" '$1 == b { found = 1; if ($2 == s) same = 1 }
    END { if (same) exit; print found ? "a newer commit replaced the one it was for" : "its branch has no open pull request" }'
}

if [ -z "${ENDED_RUNS_LIB:-}" ]; then
repo=${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)}
[ -n "$repo" ] || { echo "No repository named; nothing to cancel."; exit 0; }
rows=""
for st in queued in_progress; do
  part=$(gh api "repos/$repo/actions/runs?status=$st&per_page=100" --jq '.workflow_runs[] | select(.event == "pull_request" or .event == "workflow_dispatch") | "\(.id) \(.head_branch) \(.head_sha) \(.created_at | fromdateiso8601)"' 2>/dev/null) || { echo "Could not read the $st runs; nothing cancelled."; exit 0; }
  rows="$rows
$part"
done
open_list=$(gh api "repos/$repo/pulls?state=open&per_page=100" --jq '.[] | "\(.head.ref) \(.head.sha)"' 2>/dev/null) || { echo "Could not read the open pull requests; nothing cancelled."; exit 0; }
open_count=$(printf '%s\n' "$open_list" | grep -c .)
now=$(date +%s)
cancelled=0
# The loop reads from a file, not a pipe, so its count survives it.
tmp=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/ended-runs.$$")
printf '%s\n' "$rows" > "$tmp"
while read -r id branch sha created; do
  [ -n "$id" ] && [ -n "$branch" ] || continue
  why=$(ended_run_reason "$branch" "$sha" "$((now - ${created:-$now}))" "$open_count" "$open_list")
  [ -n "$why" ] || continue
  if gh api -X POST "repos/$repo/actions/runs/$id/cancel" >/dev/null 2>&1; then
    cancelled=$((cancelled + 1)); echo "Cancelled run $id on $branch: $why."
  fi
done < "$tmp"
rm -f "$tmp"
[ "$cancelled" -eq 0 ] || echo "$cancelled run(s) were working for something that had ended; cancelled."
exit 0
fi

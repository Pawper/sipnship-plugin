#!/bin/sh
# The check runs on a pull request's head, through REST: one line per
# check run, name and outcome, then, for a failed run, one plain line naming
# what broke (the rule and the file for a size failure), then the one-word
# rollup the merge queue reads (none, red, pending or green; never green before the required check reports). A check that
# failed and then cancelled its own run is recorded cancelled, but its own
# annotation names the failed step, so it counts as the failure it is.
# gh pr checks goes through GraphQL, whose secondary limit trips first; this
# spends two REST calls, and one more per failed or cancelled run.
# A reading still pending is kept for the same head for PR_CHECKS_HOLD seconds (180), so a quick repeat
# spends one call, not the whole reading (#3717). Green, red and none are read afresh, as is a new head.
#
# Usage: sh scripts/pr-checks.sh PR_NUMBER
# Exit 0 when green, 1 when red, 2 when pending or none.
set -e
here=$(dirname "$0")
. "$here/ci/batch-lib.sh"
. "$here/pr-lib.sh"
# This script's own GitHub calls are counted by name, "checks" (#3412): the hook that counts an agent's shell commands
# sees one command here, where this makes several calls. Never a gate: with no counter shipped beside it, nothing is wrapped.
if [ -f "$here/ci/queue/gh-count.sh" ]; then . "$here/ci/queue/gh-count.sh"; pc_cdir=$(mktemp -d "${TMPDIR:-/tmp}/pc-XXXXXX"); queue_count_gh_begin "$pc_cdir" checks; trap 'rm -rf "$pc_cdir"' EXIT; fi
pr=$1
[ -n "$pr" ] || { echo "Usage: sh scripts/pr-checks.sh PR_NUMBER" >&2; exit 2; }
sha=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq .head.sha)
# Kept only in a checkout, under its scratch folder: when it was read, then the words, the last being "pending".
kept=
[ ! -e "$here/../.git" ] || kept="$here/../.scratch/pr-checks/$pr-$sha"
if [ -n "$kept" ] && [ -f "$kept" ]; then
  at=$(head -n 1 "$kept"); case "$at" in ''|*[!0-9]*) at=0 ;; esac
  age=$(($(date +%s) - at))
  if [ "$age" -ge 0 ] && [ "$age" -lt "${PR_CHECKS_HOLD:-180}" ]; then
    sed '1d;$d' "$kept"
    echo "Read $age seconds ago and kept; read again in a few minutes."
    echo pending
    exit 2
  fi
fi
# Never the check-runs endpoint: a fine-grained token here can't hold the Checks permission (#1629). The
# Actions runs for the head commit give each job (its name, outcome and id), and commit statuses give
# anything that reports through the legacy status API.
# One read of this head's runs serves both their jobs and, for the line, when this change first asked.
head_runs=$(gh api "repos/{owner}/{repo}/actions/runs?head_sha=$sha&per_page=100" --jq '.workflow_runs[] | "\(.id)\t\(.created_at)"' 2>/dev/null | tr -d '\r') || head_runs=
runs=""
for run_id in $(printf '%s\n' "$head_runs" | cut -f1); do
  runs="$runs$(gh api "repos/{owner}/{repo}/actions/runs/$run_id/jobs?per_page=100" --jq '.jobs[] | "\(.name)\t\(.conclusion // .status)\t\(.id)"' 2>/dev/null | tr -d '\r')
"
done
runs="$runs$(gh api "repos/{owner}/{repo}/commits/$sha/statuses?per_page=100" --jq 'unique_by(.context) | .[] | "\(.context)\t\(if .state == "success" then "success" elif .state == "pending" then "in_progress" else "failure" end)\t0"' 2>/dev/null | tr -d '\r')"
runs=$(printf '%s\n' "$runs" | sed '/^$/d')
# While checks have not ended, say how many runs stand ahead and what the machines are doing, so every
# agent reads the same answer (#2559): waiting in line is not the same as not starting.
say_line() {
  # Only what is really ahead: a queued run of another change counts when it was asked for before this change's own first run (#5090); one asked for after it never stands ahead.
  l_own=$(printf '%s\n' "$head_runs" | cut -s -f2 | sort | sed -n '/./{p;q;}')
  l_q=$(gh api "repos/{owner}/{repo}/actions/runs?status=queued&per_page=100" --jq "[.workflow_runs[] | select(.head_sha != \"$sha\" and (\"$l_own\" == \"\" or .created_at < \"$l_own\"))] | length" 2>/dev/null) || l_q=0
  l_r=$(gh api "repos/{owner}/{repo}/actions/runs?status=in_progress&per_page=100" --jq "[.workflow_runs[] | select(.head_sha != \"$sha\")] | length" 2>/dev/null) || l_r=0
  l_m=$(build_runner_counts | cut -f1,2 | tr '\t' ' ') # build machines only: never the sign-off place
  [ -n "$l_m" ] || l_m="? 0"
  checks_line_say "${l_q:-0}" "${l_r:-0}" "${l_m% *}" "${l_m#* }"
  # A batch's checks line also says when SipNShip's line is off, and why (queue/line-off.sh).
  if [ -f "$here/ci/queue/line-off.sh" ]; then . "$here/ci/queue/line-off.sh"; line_off_batch_say "$here/ci" "$pr"; fi
}
if [ -z "$runs" ]; then echo "No check runs on #$pr yet ($sha)."; say_line; echo "none"; exit 2; fi
say_checks() {
why=""; seen=""
while IFS="$(printf '\t')" read -r name outcome id; do
  case "$outcome" in failure|cancelled) ;; *) seen="$seen$name	$outcome
"; continue ;; esac
  # Its own annotation names its step and lines. The annotation needs the checks endpoint; when the token
  # is refused, the failing step named in the run's jobs stands in and the line is left out.
  note=
  [ "$id" = 0 ] || note=$(gh api "repos/{owner}/{repo}/check-runs/$id/annotations" --jq '.[] | select((.title // "") | test(" failed at ")) | (.title | sub("^.* failed at "; "")) as $step | (.message | split("\n")) as $l | $step + "\t" + (($l | map(select(test("over the limit of"))) | first) // ($l | map(select(length > 0)) | first) // "")' 2>/dev/null | head -n 1) || note=
  if [ -n "$note" ]; then
    outcome=failure
    why="$why$(pr_red_say "$name" "$(printf '%s' "$note" | cut -f1)" "$(printf '%s' "$note" | cut -f2-)")
"
  fi
  if [ -z "$note" ] && [ "$outcome" = failure ] && [ "$id" != 0 ]; then
    step=$(gh api "repos/{owner}/{repo}/actions/jobs/$id" --jq '[.steps[]? | select(.conclusion == "failure")] | first | .name // empty' 2>/dev/null | tr -d '\r') || step=
    [ -z "$step" ] || why="$why$name: $step failed (this token can't read check-run annotations, so the line is left out)
"
  fi
  seen="$seen$name	$outcome
"
done <<EOF
$runs
EOF
printf '%s' "$seen" | awk -F'\t' 'NF { printf "  %-40s %s\n", $1, $2 }'
# The CI summary passing means a cancelled job of another workflow (the queue wake) is not the change's.
rollup=$(rest_rollup "$(printf '%s' "$seen" | awk -F'\t' -v sum="${QUEUE_SUMMARY_CHECK:-CI passed}" 'NF { l[++n] = $2; if ($1 == sum && $2 == "success") ok = 1 } END { for (i = 1; i <= n; i++) if (!(ok && l[i] == "cancelled")) print l[i] }')")
# Right after a push a head can carry only quick runs that already ended. Until the required check itself has reported,
# that is pending, as the queue reads it (required_check), never green.
rq_name=${QUEUE_SUMMARY_CHECK:-CI passed}
if [ "$rollup" = green ] && ! printf '%s' "$seen" | awk -F'\t' -v n="$rq_name" '$1 == n && ($2 == "success" || $2 == "neutral" || $2 == "skipped") { f = 1 } END { exit !f }'; then
  rollup=pending
  why="$why$rq_name has not reported on this commit yet, so it is not green.
"
fi
[ -z "$why" ] || printf '%s' "$why"
# A change whose checks were left to SipNShip's line (its own sign-off handed over): the line's word decides, read by the
# queue's own reading (queue/line-read.sh, #4560), never a second copy of its rule. Nothing for any other change, and
# nothing when the project has no line, so those read as they always did. At most one or two more reads.
if [ -f "$here/ci/queue/line-read.sh" ] && [ -f "$here/ci/queue/line-batch.sh" ]; then
  . "$here/ci/queue/line-batch.sh"; . "$here/ci/queue/line-read.sh"
  lr_seen=$(printf '%s' "$seen" | sed '/^$/d')
  lr_word=$(line_read "$lr_seen" "$sha")
  if [ -n "$lr_word" ]; then
    checks_decided_say "$lr_word" "$lr_seen"
    case "$lr_word" in green|red|pending) rollup=$lr_word ;; *) rollup=pending ;; esac
  fi
fi
case "$rollup" in pending) say_line ;; esac
echo "$rollup"
case "$rollup" in green) return 0 ;; red) return 1 ;; *) return 2 ;; esac
}
set +e; said=$(set -e; say_checks); rc=$?; set -e
printf '%s\n' "$said"
if [ -n "$kept" ] && [ "$(printf '%s\n' "$said" | tail -n 1)" = pending ]; then
  { mkdir -p "${kept%/*}" && { date +%s; printf '%s\n' "$said"; } > "$kept"; } 2>/dev/null || :
fi
exit "$rc"

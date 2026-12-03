#!/bin/sh
# Cancel queued pull-request runs whose branch has no open pull request any more (it merged or closed):
# such a run only holds a place in the line that a deploy or another change's checks could use (#3516).
# REST only. A run that already has a machine is never touched, and neither is a run on main.
# Reads each run's own pull_requests field, which GitHub attaches to the run object in the same listing
# call, rather than a second pulls?state=open&head=... query: a second query reads a moment later than
# the listing and can race a push that just opened the pull request, cancelling that pull request's own
# run by mistake (#3581). The field comes from the same snapshot as the run itself, so there is no race.
# Usage: sh scripts/ci/cancel-ended-runs.sh   (GH_TOKEN, GITHUB_REPOSITORY or gh's current repo)
repo=${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)}
[ -n "$repo" ] || { echo "No repository named; nothing to cancel."; exit 0; }
rows=$(gh api "repos/$repo/actions/runs?status=queued&event=pull_request&per_page=100" --jq '.workflow_runs[] | "\(.id) \(.head_branch) \(.pull_requests | length)"' 2>/dev/null) || { echo "Could not read the queued runs; nothing cancelled."; exit 0; }
printf '%s\n' "$rows" | while read -r id branch prs; do
  [ -n "$id" ] && [ -n "$branch" ] || continue
  [ "$branch" = main ] && continue
  [ "$prs" = 0 ] || continue
  if gh api -X POST "repos/$repo/actions/runs/$id/cancel" >/dev/null 2>&1; then echo "Cancelled queued run $id: branch $branch has no open pull request."; fi
done
exit 0

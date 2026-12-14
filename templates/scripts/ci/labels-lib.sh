#!/bin/sh
# Sourced: a pull request's live labels (#4491). Kept apart from gate-lib.sh, which is at its size limit.

# live_labels PR EVENT_LABELS
# A pull request's labels as they are now, comma separated. A run's event
# carries the labels the pull request had when the run started, and a re-run
# keeps them, so a "ci:full" added seconds after opening was never seen (#4491).
# This reads them from GitHub (REST, the job's own token) when it runs; when
# the read fails, or no pull request number is given, EVENT_LABELS stand.
# Never fails.
live_labels() {
  ll_pr=$1; ll_event=${2:-}
  [ -n "$ll_pr" ] || { printf '%s\n' "$ll_event"; return 0; }
  ll_repo=${GITHUB_REPOSITORY:-'{owner}/{repo}'}
  if ll_out=$(gh api "repos/$ll_repo/issues/$ll_pr/labels" --paginate --jq '.[].name' 2>/dev/null); then
    printf '%s\n' "$ll_out" | tr -d '\r' | grep -v '^$' | paste -sd, - || true
  else
    printf '%s\n' "$ll_event"
  fi
}

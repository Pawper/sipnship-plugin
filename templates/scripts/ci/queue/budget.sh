#!/bin/sh
# The drain's time budget. Sourced with scripts/ci/queue/rules-drain.sh by
# batch-lib.sh; functions only.

# drain_over_budget START NOW MINUTES
# "yes" when a drain begun at START (epoch) has run MINUTES or more at NOW,
# so its end does only what is quick: the held steps, the unsticking and
# the re-read of failures are left to the next drain, which is short.
drain_over_budget() {
  if [ $(( $2 - $1 )) -ge $(( $3 * 60 )) ]; then echo yes; else echo no; fi
}

# drain_tail_left START NOW MINUTES BEGIN: "yes" when this end leaves the held steps, the unsticking and the re-read to
# another drain: it is over its budget, or it landed something (main moved from BEGIN) and a drain already waits behind
# it, which cannot start until this one ends (#6172). A read that fails answers "no", so they are done as before.
# Never twice in a row: landings come close together, so the drain behind also lands and also has one behind it. The
# leaving is marked by the ref refs/queue/end-left, which GitHub makes only when it is not there; a drain that finds it
# takes it away and does the steps itself. A mark that cannot be written leaves nothing.
drain_tail_left() {
  [ "$(drain_over_budget "$1" "$2" "$3")" = no ] || { echo yes; return 0; }
  dtl_head=""; [ -z "${4:-}" ] || dtl_head=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1)
  [ -n "$dtl_head" ] && [ "$dtl_head" != "$4" ] || { echo no; return 0; }
  dtl_n=$(gh api "repos/{owner}/{repo}/actions/workflows/queue-drain.yml/runs?per_page=10" --jq '[.workflow_runs[] | select(.status == "queued" or .status == "pending" or .status == "waiting")] | length' 2>/dev/null | tr -d '\r')
  case "$dtl_n" in ''|*[!0-9]*|0) echo no; return 0 ;; esac
  if gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref=refs/queue/end-left -f sha="$dtl_head" >/dev/null 2>&1; then echo yes
  else gh_write api -X DELETE "repos/{owner}/{repo}/git/refs/queue/end-left" >/dev/null 2>&1 || true; echo no; fi
}

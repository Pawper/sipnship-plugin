#!/bin/sh
# What the queue answers a request, and the checks it starts for a change that never had them.
# Sourced by scripts/ci/queue/requests.sh; functions only.

# requests_answer ID KIND PR OUTCOME: record what the queue did, on the
# road the request came by. "next-after-batch", "own-batch",
# "after-drain", "not-green" and "checks-started" are steps, not the end.
# Each word: QUEUE.md (#4319).
requests_answer() {
  if [ "$4" = checks-started ]; then
    # Said even after a "not-green" of the same request, once.
    grep -qx "$1" "$flaky_dir/requests.started" 2>/dev/null && return 0
    printf '%s\n' "$1" >> "$flaky_dir/requests.started"
  elif [ "$4" = next-after-batch ] || [ "$4" = own-batch ] || [ "$4" = after-drain ] || [ "$4" = not-green ] || [ "$4" = deploying ]; then
    grep -qx "$1" "$flaky_dir/requests.after" 2>/dev/null && return 0
    printf '%s\n' "$1" >> "$flaky_dir/requests.after"
  else
    printf '%s\n' "$1" >> "$flaky_dir/requests.done"
  fi
  say "request: $2 #$3: $4"
  requests_road_set
  case "$req_road" in
    service) printf 'Authorization: Bearer %s\n' "$req_token" | curl -s -o /dev/null --max-time 5 -X POST -H @- -H 'content-type: application/json' --data "{\"outcome\":\"$4\"}" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$req_id/queue/requests/$1/outcome" 2>/dev/null || true ;;
    issue) [ -z "$req_issue" ] || queue_log_post queue "$req_issue" "$(request_answer_form "$2" "$3" "$4")" ;;
  esac
  return 0
}


# requests_never_ran PR SHA: for a head that waits for SipNShip's line with
# none of its parts started half an hour after it said so, starts its checks
# by dispatch of the CI workflow, once a head (a ref on GitHub marks it, for
# every later tick and drain). The same for a head whose "CI passed" has been
# pending longer than the checks' own time limit (180 minutes): a machine that
# died leaves it so for good, and it counts as no word at all. Succeeds when its checks are started, now or
# by an earlier ask; fails for any other head, or when they could not be.
requests_never_ran() {
  command -v line_unstarted_say >/dev/null 2>&1 || return 1
  nr_said=$(gh api "repos/{owner}/{repo}/commits/$2/statuses?per_page=100" --jq '[.[] | select(.context == "CI passed")][0] | select(. != null) | [.state, (.description // ""), .created_at] | @tsv' 2>/dev/null | tr -d '\r')
  nr_at=$(iso_epoch "${nr_said##*"$tab"}")
  [ "${nr_at:-0}" -gt 0 ] 2>/dev/null || return 1
  nr_age=$(( $(date +%s) - nr_at ))
  if [ "$(line_unstarted_say "$nr_said")" = yes ]; then
    nr_parts=$(gh api "repos/{owner}/{repo}/commits/$2/statuses?per_page=100" --jq '[.[] | select(.context | startswith("CI part: "))] | length' 2>/dev/null | tr -d '\r')
    [ "$nr_parts" = 0 ] && [ "$nr_age" -ge 1800 ] || return 1
  else
    case "$nr_said" in pending*) [ "$nr_age" -ge 10800 ] || return 1 ;; *) return 1 ;; esac
  fi
  nr_ref=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/checks-$2" --jq '.[0].ref // empty' 2>/dev/null | tr -d '\r')
  [ -z "$nr_ref" ] || return 0
  gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/dispatches" -f ref="$base" -f "inputs[pr]=$1" -f "inputs[parts]=needed" -f "inputs[head]=$2" >/dev/null 2>&1 || return 1
  gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/checks-$2" -f sha="$2" >/dev/null 2>&1 || true
  say "#$1 never had its checks run while it waited for SipNShip's line, so they are started now."
  return 0
}

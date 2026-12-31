#!/bin/sh
# The queue's look tries the faster place by itself (spec 047, "How it moves", step 1). Where the queue runs on
# Windows and a machine carrying only the mark "linux-landing" is online and idle, with no passing rehearsal there
# from the last day, it starts the queue's own rehearsal on it: main only, nothing landed, nothing pushed. Nothing is moved:
# QUEUE_RUNS_ON is read, never written. Run by queue-drain.yml on a look that found no drain owed. Never fatal.
#
# Two marks on GitHub remember, as the queue's lock does (refs, which the workflow's own token may write):
#   refs/queue/place-tried-SECONDS  when a rehearsal was last started, so there is at most one a day
#   refs/queue/place-passed         a rehearsal passed there within the last day
# A pass is good for one day. SipNShip moves the queue's run soon after a pass, so a queue still on Windows a day
# later has gone back, or was never moved: the old pass is taken away and the place is rehearsed again, so a later
# try never rests on it (spec 047, step 4).
#
# Usage: sh scripts/ci/queue/place-try.sh   (GH_TOKEN, GH_REPO, REF, QUEUE_RUNS_ON, GITHUB_SHA, GITHUB_RUN_ID;
# QUEUE_MERGE_TOKEN or ADMIN_TOKEN reads the runner list where the workflow's own token may not)
mark=linux-landing
case "${QUEUE_RUNS_ON:-}" in ''|*windows*) ;; *) exit 0 ;; esac
repo=${GH_REPO:?GH_REPO}
wf="repos/$repo/actions/workflows/${QUEUE_DRAIN_WORKFLOW_FILE:-queue-drain.yml}"
now=$(date -u +%s)

refs=$(gh api "repos/$repo/git/matching-refs/queue/place-" --jq '.[].ref' 2>/dev/null) || exit 0
refs=$(printf '%s\n' "$refs" | tr -d '\r')
passed=""
! printf '%s\n' "$refs" | grep -qx refs/queue/place-passed || passed=yes
tried=$(printf '%s\n' "$refs" | sed -n 's#^refs/queue/place-tried-\([0-9][0-9]*\)$#\1#p' | sort -n | tail -n 1)

if [ -n "$tried" ] && [ $(( now - tried )) -lt 86400 ]; then
  [ -z "$passed" ] || exit 0
  since=$(date -u -d "@$tried" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || exit 0
  for id in $(gh api "$wf/runs?event=workflow_dispatch&created=%3E%3D$since&per_page=100" \
    --jq '.workflow_runs[] | select(.display_title == "Queue rehearsal" and .conclusion == "success") | .id' 2>/dev/null | tr -d '\r' | grep -x '[0-9][0-9]*'); do
    gh api "repos/$repo/actions/runs/$id/jobs" --jq '.jobs[] | select(.conclusion == "success") | .labels[]' 2>/dev/null | tr -d '\r' | grep -qx "$mark" || continue
    gh api -X POST "repos/$repo/git/refs" -f ref=refs/queue/place-passed -f sha="${GITHUB_SHA:?}" >/dev/null 2>&1 || exit 0
    echo "The rehearsal on the faster side of this computer passed. Changes still land where they did."
    exit 0
  done
  exit 0 # Failed, still running or never started: one a day, no more.
fi
if [ -n "$passed" ]; then
  # A pass with no time of its own was not made here and is left alone. An old one goes before anything else is
  # asked, so it is gone even while the place is busy or off.
  [ -n "$tried" ] || exit 0
  gh api -X DELETE "repos/$repo/git/refs/queue/place-passed" >/dev/null 2>&1 || exit 0
fi

GH_TOKEN="${ADMIN_TOKEN:-${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}}" gh api "repos/$repo/actions/runners?per_page=100" \
  --jq '.runners[] | [.status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null | tr -d '\r' \
  | awk -F'\t' -v m=",$mark," '$1 == "online" && $2 == "false" && index("," $3 ",", m) { f = 1 } END { exit !f }' || exit 0

# Never while another run of the queue is going or waiting, a rehearsal among them.
others=$(gh api "$wf/runs?per_page=20" --jq '.workflow_runs[] | select(.status != "completed") | .id' 2>/dev/null) || exit 0
printf '%s\n' "$others" | tr -d '\r' | grep -x '[0-9][0-9]*' | grep -qvx "${GITHUB_RUN_ID:-0}" && exit 0

# The time is marked first: a start that cannot be remembered is not made, or it would be made at every look.
gh api -X POST "repos/$repo/git/refs" -f ref="refs/queue/place-tried-$now" -f sha="${GITHUB_SHA:?}" >/dev/null 2>&1 || exit 0
[ -z "$tried" ] || gh api -X DELETE "repos/$repo/git/refs/queue/place-tried-$tried" >/dev/null 2>&1 || true
if gh api -X POST "$wf/dispatches" -f ref="${REF:-main}" -f "inputs[rehearse]=main" -f "inputs[runs_on]=$mark" >/dev/null 2>&1; then
  echo "A rehearsal was started on the faster side of this computer. It lands nothing."
else
  echo "A rehearsal on the faster side of this computer could not be started; it is tried again tomorrow."
fi
exit 0

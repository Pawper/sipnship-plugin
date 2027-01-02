#!/bin/sh
# Starts a drain when something made a change ready without a check finishing: a pause or a hold taken
# off, an approval, or any pull request activity that finds a green, unheld change no drain has read
# (#4436). Run by the Queue wake workflow's "notice" job, on the project's own runners, so a drain is
# never left to GitHub's schedule alone, which drops runs freely.
#
#   now     a pause, a hold or an approval just changed: start a drain if a change is green and unheld
#   notice  any other pull request activity: start one only when a green, unheld change has waited
#           QUEUE_WAKE_STUCK_MINUTES (default 5) with no drain running, queued or just finished
#
# Cost: one REST call when a drain is already queued (a burst of events starts one drain, since the
# workflow's group runs wakes one at a time and each sees the one before's drain queued; the drain's own
# group keeps one running and one pending), and two more per open change when it must look. A wake with
# nothing ready ends in seconds and starts nothing. Never fatal.
#
# First, a drain left waiting QUEUE_LANDING_STUCK_MINUTES (default 5) for the landing place (a runner carrying only the
# mark "landing" or "linux-landing", which is then off or gone) is asked for again on any machine (Windows, where the
# queue had been moved to "linux-landing") and its waiting run stopped, so the queue is never queued for good for a place nothing offers.
#
#   unstick  GitHub's timer (queue-wake.yml): the waiting-for-the-place check above and nothing else, for a run left
#            waiting with no finished check or change activity to hear (spec 047)
#
# Usage: sh scripts/ci/queue/wake.sh now|notice|unstick   (GH_TOKEN, GH_REPO, REF)
here=$(cd "$(dirname "$0")" && pwd)
mode=${1:-notice}
repo=${GH_REPO:?GH_REPO}
wf=${QUEUE_DRAIN_WORKFLOW_FILE:-queue-drain.yml}

runs=$(gh api "repos/$repo/actions/workflows/$wf/runs?per_page=10" --jq '.workflow_runs[] | select(.display_title != "Queue rehearsal") | [.status, .updated_at] | @tsv' 2>/dev/null | tr -d '\r')
queued=$(printf '%s\n' "$runs" | awk -F'\t' '$1 == "queued" || $1 == "waiting" || $1 == "pending" { n++ } END { print n + 0 }')
if [ "$queued" -gt 0 ] || [ "$mode" = unstick ]; then
  for id in $(gh api "repos/$repo/actions/workflows/$wf/runs?status=queued&per_page=5" --jq '.workflow_runs[].id' 2>/dev/null | tr -d '\r' | grep -x '[0-9][0-9]*'); do
    since=$(gh api "repos/$repo/actions/runs/$id/jobs" --jq '.jobs[] | select(.status == "queued") | [.created_at, (.labels | join(","))] | @tsv' 2>/dev/null | tr -d '\r' | awk -F'\t' '$2 == "landing" || $2 == "linux-landing" { print $1; exit }')
    [ -n "$since" ] || continue
    at=$(date -u -d "$since" +%s 2>/dev/null) || continue
    [ $(( $(date -u +%s) - at )) -ge $(( ${QUEUE_LANDING_STUCK_MINUTES:-5} * 60 )) ] || continue
    # Asked for first, so it takes the one waiting place in the drain's group before the stuck run lets go.
    if gh api -X POST "repos/$repo/actions/workflows/$wf/dispatches" -f ref="${REF:-main}" -f "inputs[anywhere]=true" >/dev/null 2>&1; then
      gh api -X POST "repos/$repo/actions/runs/$id/cancel" >/dev/null 2>&1 || true
      echo "The landing place did not take a waiting drain; it was started again on any machine."
      exit 0
    fi
  done
  [ "$mode" != unstick ] || { echo "No drain has waited too long for the faster place."; exit 0; }
  echo "A drain is already waiting to start; it will read this change too."
  exit 0
fi

if [ "$mode" = notice ]; then
  running=$(printf '%s\n' "$runs" | awk -F'\t' '$1 == "in_progress" { n++ } END { print n + 0 }')
  if [ "$running" -gt 0 ]; then echo "A drain is running; it reads the board each round."; exit 0; fi
  last=$(printf '%s\n' "$runs" | awk -F'\t' '$1 == "completed" { print $2; exit }')
  if [ -n "$last" ]; then
    age=$(( $(date -u +%s) - $(date -u -d "$last" +%s 2>/dev/null || echo 0) ))
    if [ "$age" -lt $(( ${QUEUE_WAKE_GAP_MINUTES:-5} * 60 )) ]; then echo "A drain finished $((age / 60)) minute(s) ago; nothing to add."; exit 0; fi
  fi
  limit=${QUEUE_WAKE_STUCK_MINUTES:-5}
else
  limit=-1
fi

waiting=$(GREEN_STUCK_MINUTES=$limit sh "$here/../green-stuck-audit.sh" 2>/dev/null | grep -c . || true)
if [ "${waiting:-0}" -eq 0 ]; then
  echo "No green, unheld change is waiting; no drain started."
  exit 0
fi
echo "$waiting change(s) are green and unheld with no drain reading them; starting one."
if gh api -X POST "repos/$repo/actions/workflows/$wf/dispatches" -f ref="${REF:-main}" >/dev/null 2>&1; then
  echo "A drain was started."
else
  echo "A drain could not be started (the call was refused)."
fi
exit 0

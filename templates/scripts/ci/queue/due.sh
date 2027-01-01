#!/bin/sh
# Is a drain owed? Run by queue-drain.yml on its frequent schedule, after the
# checkout; reads a few facts with REST, asks drain_due_reason, and says so in
# the step's output (skip=yes when none is owed). Any other kind of run is
# never skipped here. Never fatal: a fact that cannot be read leaves a drain
# owed only when another fact says so.
#
# Usage: sh scripts/ci/queue/due.sh   (GH_TOKEN, GH_REPO, GITHUB_EVENT_NAME,
# DUE_FREQUENT=yes, GITHUB_RUN_ID, GITHUB_OUTPUT)
here=$(cd "$(dirname "$0")" && pwd)
. "$here/rules-due.sh"
. "$here/rules-batch.sh"
. "$here/rules-deploy.sh"
. "$here/../git-bounded-lib.sh"
out=${GITHUB_OUTPUT:-/dev/null}
if [ "${DUE_FREQUENT:-}" != yes ]; then exit 0; fi

now=$(date +%s)
wf="repos/$GH_REPO/actions/workflows/queue-drain.yml/runs"
runs=$(gh api "$wf?per_page=20" --jq '.workflow_runs[] | select(.display_title != "Queue rehearsal") | [.id, .status, (.conclusion // ""), .updated_at] | @tsv' 2>/dev/null | tr -d '\r')
active=$(printf '%s\n' "$runs" | awk -F'\t' -v me="${GITHUB_RUN_ID:-0}" '$1 != me && ($2 == "queued" || $2 == "in_progress" || $2 == "waiting" || $2 == "pending") { n++ } END { print n + 0 }')
last=$(printf '%s\n' "$runs" | awk -F'\t' -v me="${GITHUB_RUN_ID:-0}" '$1 != me && $2 == "completed" { print $3 "\t" $4; exit }')
last_c=$(printf '%s' "$last" | cut -f1)
last_at=$(printf '%s' "$last" | cut -f2)
last_age=0
[ -z "$last_at" ] || last_age=$(( now - $(date -u -d "$last_at" +%s 2>/dev/null || echo "$now") ))

lock=no
gh api "repos/$GH_REPO/git/ref/queue/lock" >/dev/null 2>&1 && lock=yes

body=$(gh api "repos/$GH_REPO/issues?state=open&per_page=100" --jq '[.[] | select(.title == "Merge queue")][0].body // ""' 2>/dev/null | tr -d '\r')
mode=$(printf '%s' "$body" | grep -o '"mode":"[a-z]*"' | head -n 1 | sed 's/.*:"\(.*\)"/\1/')
stamp=$(printf '%s' "$body" | grep -o '"updatedAt":"[^"]*"' | head -n 1 | sed 's/.*:"\(.*\)"/\1/')
since=0
[ -z "$stamp" ] || since=$(( now - $(date -u -d "$stamp" +%s 2>/dev/null || echo "$now") ))

# Green and unheld per change, from each one's own check runs, so a state that is rewritten often cannot hide it.
audit=$(GREEN_SAY_LEFT=yes GREEN_STUCK_MINUTES="${QUEUE_DUE_STUCK_MINUTES:-10}" sh "$here/../green-stuck-audit.sh" 2>/dev/null | tr -d '\r')
stuck=$(printf '%s\n' "$audit" | grep -c '^#' || true)
left=$(printf '%s\n' "$audit" | sed -n 's/^left //p' | awk '{ printf "%s%s", (NR > 1 ? ", " : ""), $0 }')

# A batch whose sign-off check has finished: its run ended, and the drain that asked for it is gone (queue/wake-batch.sh).
bdone=0
for b in $(gh api "repos/$GH_REPO/pulls?state=open&per_page=100" --jq "$QUEUE_BATCH_JQ"'.[] | select(is_batch) | .head.sha' 2>/dev/null | tr -d '\r'); do
  s=$(gh api "repos/$GH_REPO/commits/$b/check-runs?per_page=100" --jq "[.check_runs[] | select(.name == \"${QUEUE_SUMMARY_CHECK:-CI passed}\" and .status == \"completed\")] | length" 2>/dev/null | tr -cd '0-9')
  [ "${s:-0}" -eq 0 ] || bdone=$((bdone + 1))
done

facts=$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' "$lock" "$active" "$last_c" "$last_age" "$mode" "$(drain_due_hold "$body")" "$(drain_due_green "$body")" "$since" "$now" "${stuck:-0}" "$bdone")
why=$(drain_due_reason "$facts")
# Checks paused for a rushed change are started again by a drain: one is owed while a pause is remembered (queue/rush-levels.sh).
if [ -z "$why" ] && [ "$lock" = no ] && [ "$(gh api "repos/$GH_REPO/git/matching-refs/queue/paused-" --jq 'length' 2>/dev/null | tr -dc '0-9')" -gt 0 ] 2>/dev/null; then why="checks paused for a rushed change or a batch wait to be started again"; fi
# A queue turned away whose follow-up never came (the one at work was cut off, or let go just before the ask was left).
if [ -z "$why" ] && [ "$lock" = no ] && gh api "repos/$GH_REPO/git/ref/queue/owed" >/dev/null 2>&1; then why="a queue run was turned away and none has followed it"; fi
# main's version with no release tag is tagged as a drain starts (queue/owed.sh). Owed only while the commit that
# last touched the version file is new, so a tag GitHub keeps refusing never takes a machine for ever.
if [ -z "$why" ] && [ "$lock" = no ]; then
  due_file=${QUEUE_RELEASE_TAG_FILE:-plugin/package.json}; due_prefix=${QUEUE_RELEASE_TAG_PREFIX:-plugin-v}
  due_at=$(gitb log -1 --format=%ct -- "$due_file" 2>/dev/null || true)
  if [ -n "$due_at" ] && [ $(( now - due_at )) -lt $(( ${QUEUE_DUE_WINDOW_MINUTES:-120} * 60 )) ] \
     && [ "$(release_tag_wanted "$(cat .github/workflows/*.yml 2>/dev/null)" "$due_prefix")" = yes ] \
     && due_tags=$(gh api "repos/$GH_REPO/git/matching-refs/tags/$due_prefix" --jq '.[].ref' 2>/dev/null); then
    due_tag=$(release_tag_owed "$(package_version "$(cat "$due_file" 2>/dev/null)")" "$(printf '%s\n' "$due_tags" | sed 's#^refs/tags/##')" "$due_prefix")
    [ -z "$due_tag" ] || why="main's version has no release tag yet ($due_tag)"
  fi
fi
# A landing that is not live owes a drain: the retry runs at a drain's end, so on a quiet night a failed or cancelled deploy would otherwise wait for the next one started for another reason.
if [ -z "$why" ] && [ "$lock" = no ] && [ -f .claude/deploy.json ] && grep -q '"runner"\|"vercel"' .claude/deploy.json 2>/dev/null; then
  due_head=$(gh api "repos/$GH_REPO/git/ref/heads/main" --jq .object.sha 2>/dev/null | tr -d '\r')
  due_live=$(gh api "repos/$GH_REPO/git/ref/deploy/production" --jq .object.sha 2>/dev/null | tr -d '\r')
  if [ -n "$due_head" ] && [ -n "$due_live" ] && [ "$due_head" != "$due_live" ] && git cat-file -e "$due_live^{commit}" 2>/dev/null \
     && [ "$(sh "$here/deploy-gate.sh" --ships "$due_live" "$due_head" 2>/dev/null)" != skip ] \
     && [ "$(gh api "repos/$GH_REPO/actions/workflows/deploy.yml/runs?head_sha=$due_head&per_page=20" --jq '[.workflow_runs[] | select(.status == "queued" or .status == "in_progress" or .status == "waiting" or .status == "pending")] | length' 2>/dev/null | tr -dc '0-9')" = 0 ]; then
    why="main's newest landing that ships is not live and no Deploy run is going for it"
  fi
fi
if [ -n "$why" ]; then
  echo "A drain is owed: $why."
else
  echo "No drain is owed: $(drain_due_none "$active" "$mode" "${stuck:-0}" "$left"); ending here."
  echo "skip=yes" >> "$out"
fi
exit 0

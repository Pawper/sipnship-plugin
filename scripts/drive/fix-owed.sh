#!/bin/sh
# Read the red changes nobody is on, for the wake to ask a fix agent for before it
# plans (specs/023-drive-on-work, "A stall is named"). Read-only, no model: one line
# a pull request, "fix-agent N", or nothing. A pull request is owed one when its
# newest commit's checks ended red, it is not held for the builder, its last push is
# about five minutes old, no "Fix agent asked" comment is newer than that push, and
# nobody reads as still on it (#3084): its issue or itself carries no live claim
# (claim-lib.sh's claim_or_push_live, the same claim the round's own dispatch reads),
# and its last push is not under twenty minutes old whatever a claim says. A building
# agent's own worktree is never sent a second, colliding agent for the same change.
# Ready issues that wait on a change (the last round's own hold lines, no call) shorten its wait and let it go while its other
# checks still run (red-wait-lib.sh, #2445). REST only: one list of the open pull requests, then per pull request its checks,
# and, only for a red one, its head commit's time and its comments.
# A green one the queue will not land is owed one too (refused-lib.sh, #3064): only for a green head are its comments
# read, for the queue's own note on that commit; one line "fix-refused N: WORDS" (the agent's brief) or, once two agents
# could not get it landed, "refused-ask N: WORDS". A step only a person can take, or an issue that already waits on the
# builder, sends nobody (one more call, only then, for each closed issue's labels).
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/fix-owed.sh"
here=$(dirname "$0")
. "$here/../../hooks/scripts/lib.sh"
. "$here/../../hooks/scripts/board-checks-lib.sh"
. "$here/round-lib.sh"
. "$here/plan-green-lib.sh"
. "$here/wake-lib.sh"
. "$here/fix-side-lib.sh"
. "$here/red-wait-lib.sh"
. "$here/refused-lib.sh"
. "$here/claim-lib.sh"

command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 || exit 0
rows=""; refused=""
# One query for every read of a change's comments here (the newest 100, newest first), so a look reads them once, not once a question (#3181).
cq="per_page=100&sort=created&direction=desc"
tab=$(printf '\t')
list=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [(.number | tostring), .head.sha, ([.labels[].name] | join(",")), ((.body // "") | [splits("\r?\n")] | map(select(test("^Queue: hold"; "i"))) | first // ""), ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(","))] | join("\u001f")' 2>/dev/null | tr -d '\r')
round_text=$(cat .scratch/drive/round.txt 2>/dev/null)
us=$(printf '\037')  # not whitespace, so an empty hold field keeps its place and the Closes numbers are not shifted into it
while IFS="$us" read -r n sha labels hold closes; do
  [ -n "$n" ] && [ -n "$sha" ] || continue
  [ "$(held_by "$labels" "$hold")" = yes ] && continue
  waiters=0; [ -z "$closes" ] || waiters=$(red_waiters "$round_text" "$closes")
  checks=$(head_check_lines "$sha")
  # Green, and the queue may have said it will not land it: its own note on this head commit is read, never a log.
  if [ "$(settled_green "$checks")" = yes ]; then
    notes=$(gh api "repos/{owner}/{repo}/issues/$n/comments?per_page=100" --jq '.[] | "\(.created_at | fromdateiso8601)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null | tr -d '\r')
    ref=$(refused_of "$notes" "$sha"); [ -n "$ref" ] || continue
    kind=$(printf '%s' "$ref" | cut -f1); [ "$(refused_builders "$kind")" = no ] || continue
    asks=$(refused_asks "$notes" "$(printf '%s' "$ref" | cut -f2)")
    waits=no
    for c in $(printf '%s' "$closes" | tr ',' ' '); do
      gh api "repos/{owner}/{repo}/issues/$c" --jq '[.labels[].name] | join(",")' 2>/dev/null | tr ',' '\n' | tr -d '\r' | grep -qx 'state:waiting-on-owner' && waits=yes
    done
    refused="${refused}$(refused_owed "$n" "$kind" "$(printf '%s' "$asks" | cut -f1)" "$(printf '%s' "$asks" | cut -f2)" "$waits" "$(printf '%s' "$ref" | cut -f3)")
"
    continue
  fi
  # Settled red, or, with ready work waiting on it, one check failed while others still run.
  [ "$(settled_red "$checks")" = yes ] || { [ "$waiters" -gt 0 ] && [ "$(any_failed "$checks")" = yes ]; } || continue
  # A fix already waits on a side branch (fix-side-lib.sh): fix-side.sh frees it, and asks again only if that fails (#2260).
  if gh api "repos/{owner}/{repo}/git/matching-refs/heads/$(fix_side_branch "$n")" --jq '.[].ref' 2>/dev/null | grep -q .; then
    [ "$(fix_side_failed "$(gh api "repos/{owner}/{repo}/issues/$n/comments?$cq" --jq '.[].body' 2>/dev/null)")" = yes ] || continue
  fi
  pushed=$(gh api "repos/{owner}/{repo}/commits/$sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
  # A fix agent is not sent to a change somebody is on (#3084): the same
  # claim the round's own dispatch reads (claim-lib.sh, idle-lib.sh's own
  # TTL), checked on the pull request and on each issue it closes, or a
  # push under twenty minutes old whatever a claim says. Two agents once
  # worked the same worktree at once because this quick look read neither.
  now_ts=$(date +%s)
  live=$(claim_or_push_live "" "$now_ts" "${CLAIM_TTL:-14400}" "$pushed")
  if [ "$live" != yes ]; then
    for c in "$n" $(printf '%s' "$closes" | tr ',' ' '); do
      [ -n "$c" ] || continue
      cc=$(gh api "repos/{owner}/{repo}/issues/$c/comments?$cq" --jq '[.[] | select(.body | test("^Claim(: | released: )"))] | reverse | .[] | [.id, (.created_at | fromdateiso8601), (.body | split("\n")[0]), ((.body | capture("(?m)^Run: (?<r>[0-9]+)$")?.r) // "")] | @tsv' 2>/dev/null)
      [ -n "$cc" ] || continue
      ended=""
      for r in $(claim_run_ids "$cc"); do
        [ "$(gh api "repos/{owner}/{repo}/actions/runs/$r" --jq .status 2>/dev/null)" != completed ] || ended="$ended
$r"
      done
      [ "$(claim_or_push_live "$cc" "$now_ts" "${CLAIM_TTL:-14400}" "$pushed" "$ended")" != yes ] || { live=yes; break; }
    done
  fi
  [ "$live" != yes ] || continue
  asked=$(gh api "repos/{owner}/{repo}/issues/$n/comments?$cq" --jq '[.[] | select(.body | startswith("Fix agent asked")) | (.created_at | fromdateiso8601)] | max // empty' 2>/dev/null | tr -d '\r')
  rows="${rows}${n}${tab}yes${tab}no${tab}${pushed}${tab}${asked}${tab}${waiters}
"
done <<EOF_FIX
$list
EOF_FIX
wake_fix_owed "$(date +%s)" "$rows"
printf '%s' "$refused" | sed '/^$/d'
exit 0

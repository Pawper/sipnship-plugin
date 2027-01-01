#!/bin/sh
# Read the open red-main issue nobody is on, for the wake to ask a fix agent
# for before it plans, the same way fix-owed.sh does for a red pull request
# (#3122: "A red-main issue nobody is on should be seen fast, by the drive
# and the Queue tab"). Read-only, no model: prints "fix-main N" when an open
# ci-red issue carries no live claim (claim-lib.sh's claim_or_push_live, the
# same claim a fix agent's own claim leaves, and the same grace a red pull
# request gets before fix-owed.sh asks for it: MINUTES, default 5, counted
# from the issue's own opened time rather than a push) and no comment from an
# agent since. The claims the service keeps without a comment count as claims, and
# when the comments or those claims cannot be read nothing is printed. A red-main issue a fix agent (or a person) is already on,
# newly opened within the grace, or already claimed, is left for the plan's
# own look: nothing is printed.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/fix-main-owed.sh" [MINUTES]
here=$(dirname "$0")
. "$here/claim-lib.sh"; . "$here/taken-lib.sh"
. "$here/../../hooks/scripts/lib.sh"
. "$here/../../hooks/scripts/board-checks-lib.sh"
. "$here/plan-green-lib.sh"
. "$here/open-change-lib.sh"
command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 || exit 0
issue=$(gh api "repos/{owner}/{repo}/issues?labels=ci-red&state=open&per_page=1" --jq '.[0] // empty | [(.number | tostring), (.created_at | fromdateiso8601 | tostring)] | @tsv' 2>/dev/null | tr -d '\r')
[ -n "$issue" ] || exit 0
n=$(printf '%s' "$issue" | cut -f1)
opened=$(printf '%s' "$issue" | cut -f2)
# A note that misread a green main is closed here, and asks for no agent.
[ ! -f scripts/ci/gate.sh ] || ! sh scripts/ci/gate.sh close-misread </dev/null 2>/dev/null | grep -qx "closed #$n" || exit 0
# A claim the service keeps with no comment is somebody on it too (#4930), and claims that cannot be read are never
# "nobody holds it": nothing is owed then, and the next look reads them again.
comments=$(gh api "repos/{owner}/{repo}/issues/$n/comments?per_page=100" --jq '.[] | select((.body | test("^(Taken by |No longer taken)") | not) or '"$TAKEN_NOTE_JQ"') | [(.id | tostring), (.created_at | fromdateiso8601 | tostring), '"$TAKEN_FIRST_JQ"', ((.body | capture("(?m)^Run: (?<r>[0-9]+)$")?.r) // "")] | @tsv' 2>/dev/null) || exit 0
held=$(claim_held_lines "$n") || exit 0
comments=$(printf '%s\n%s\n' "$comments" "$held" | tr -d '\r' | sed '/^$/d')
ended=""
for r in $(claim_run_ids "$comments"); do
  [ "$(gh api --cache 60s "repos/{owner}/{repo}/actions/runs/$r" --jq .status 2>/dev/null)" != completed ] || ended="$ended
$r"
done
# A plain "Taken by" note that stands holds it too, as the claim step reads it (#5202, #5914).
[ -z "$(taken_standing "$comments" "$(date +%s)" "${TAKEN_TTL:-86400}" "$n")" ] || exit 0
live=$(claim_or_push_live "$comments" "$(date +%s)" "${CLAIM_TTL:-14400}" "$opened" "$ended" "${1:-5}")
[ "$live" != yes ] || exit 0
# A change that closes the issue is the fix (#5600): a second one is never asked for. While its checks run, wait or have
# passed, say so; once they end red, fix-owed.sh asks for an agent on that change.
change=$(red_fix_change "$(open_changes)" "$n")
if [ -n "$change" ]; then
  checks=$(head_check_lines "$(printf '%s' "$change" | cut -f2)"); case "$checks" in *"	cancelled"*) checks=$(check_lines_steps "$checks") ;; esac
  kind=waiting
  if [ "$(settled_red "$checks")" = yes ]; then
    [ "$(printf '%s' "$change" | cut -f5)" = yes ] || exit 0
    kind=held
  fi
  main_fix_words "$kind" "$(printf '%s' "$change" | cut -f6)" "$(printf '%s' "$change" | cut -f1)"
  exit 0
fi
echo "fix-main $n"

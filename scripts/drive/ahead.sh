#!/bin/sh
# The changes a landing would leave behind main (specs/009-queue-requests, "The line for runners", rule 7). The
# service names them in one line on the drive issue, "Queue ahead: #L SHA before #N #M"; this prints one line for
# each still worth an agent, "bring-ahead N: WORDS" (the agent's brief), or nothing. Read-only, no model, REST only.
# A change is left out when it closed, is a draft, is held, paused or blocked, closes an issue that waits on the builder
# (or one that cannot be read), comes from a fork, closes a red-main
# issue (or those cannot be read), already holds the
# commit, its push would be refused over what only the landing's body explains (screens without their mocks, a
# literal or a screen pair, a deleted file; ahead-lib.sh, ahead_refused), an agent was already sent for that commit ("Fix agent asked" naming it), or the
# claim an agent sent to it would make is refused (claim.sh, on each issue it closes, else on the change itself). The whole landing is left out
# when it is held (a hold, pause or blocked label, a "Queue: hold" line, or an issue it closes that waits on the builder,
# or one that cannot be read: its commits would travel with every change brought up to it), when it closed or merged
# (the queue's own update step brings the changes level with main then), moved to a new head, a check on that head failed since, or it conflicts with main
# (or GitHub has not yet said it does not). Only a line from a bot
# (the service's App) is read, and only for the hour after it was written.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/ahead.sh"
here=$(dirname "$0")
. "$here/drive-lib.sh"
. "$here/auto-lib.sh"
. "$here/round-lib.sh"
. "$here/comment-lib.sh"
. "$here/ahead-lib.sh"
. "$here/open-change-lib.sh"

command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 || exit 0
drive_line=$(drive_issue_line)
auto=$(auto_drive_state "$drive_line")
case "$auto" in none|failed) exit 0 ;; esac
issue=${auto#* }
count=$(printf '%s\n' "$drive_line" | head -n 1 | cut -f3)
rows=""
for page in $(comment_pages "$count"); do
  rows="${rows}$(gh api "repos/{owner}/{repo}/issues/$issue/comments?per_page=100&page=$page" --jq '.[] | select(.user.type == "Bot") | [(.created_at | fromdateiso8601), (.body | split("\n")[0] | gsub("[\t\r]"; " "))] | @tsv' 2>/dev/null | tr -d '\r')
"
done
last=""; ok=no; reds_read=no
# The checks before a push this project runs that a line in the body answers.
checks=""
[ ! -f scripts/ci/mocks.txt ] || checks="$checks mock"
[ ! -f design/tokens.json ] || checks="$checks design"
[ ! -f scripts/ci/delete-check.sh ] || checks="$checks delete"
ahead_pairs "$rows" "$(date -u +%s)" | while read -r pr sha n; do
  if [ "$pr $sha" != "$last" ]; then
    last="$pr $sha"
    landing=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '[.state, (.merged_at != null | tostring), .head.sha, (.mergeable | tostring), ([.labels[].name] | join(",")), ((.body // "") | test("(^|\n)[ \t]*Queue:[ \t]*hold"; "i") | tostring), ([(.body // "") | scan("(?i)(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?):? #([0-9]+)") | .[0]] | join(" ")), ((.body // "") | test("(^|\n)[ \t]*[Mm]ock:[ \t]*unchanged,[ \t]*[^ \t\r\n]") | tostring), ((.body // "") | test("(^|\n)[ \t]*[Dd]esign:[ \t]*[^ \t\r\n]") | tostring), ((.body // "") | test("(^|\n)[ \t]*parity:"; "i") | tostring), ((.body // "") | test("(^|\n)Deletes: *[^ \r\n]") | tostring)] | @tsv' 2>/dev/null | tr -d '\r')
    failed=$(gh api "repos/{owner}/{repo}/commits/$sha/status" --jq '[.statuses[] | select(.state == "failure" or .state == "error")] | length' 2>/dev/null | tr -d '\r')
    ok=$(ahead_landing_ok "$landing" "$sha" "$failed")
    [ "$ok" != yes ] || [ "$(ahead_landing_held "$landing")" = no ] || ok=no
    if [ "$ok" = yes ]; then
      for i in $(printf '%s' "$landing" | cut -f7); do
        marks=$(gh api "repos/{owner}/{repo}/issues/$i" --jq '[.labels[]?.name] | join(",")' 2>/dev/null) && [ "$(ahead_waits "$marks")" = no ] || { ok=no; break; }
      done
    fi
  fi
  [ "$ok" = yes ] || continue
  change=$(gh api "repos/{owner}/{repo}/pulls/$n" --jq '[.state, (.draft | tostring), ((.head.repo.full_name == .base.repo.full_name) | tostring), .head.sha, ([.labels[].name] | join(",")), ([(.body // "") | scan("(?i)(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?):? #([0-9]+)") | .[0]] | join(",")), ([(.body // "") | scan("(?i)(?:^|\n)[ \t]*part of #([0-9]+):[ \t]*[^ \t\r\n]") | .[0]] | join(",")), ((.body // "") | test("(^|\n)[ \t]*[Mm]ock:[ \t]*unchanged,[ \t]*[^ \t\r\n]") | tostring), ((.body // "") | test("(^|\n)[ \t]*[Dd]esign:[ \t]*[^ \t\r\n]") | tostring), ((.body // "") | test("(^|\n)[ \t]*parity:"; "i") | tostring), ((.body // "") | test("(^|\n)Deletes: *[^ \r\n]") | tostring)] | @tsv' 2>/dev/null | tr -d '\r')
  # The issues an agent sent here claims: those the change closes and those it says "Part of" (claim.sh holds both, #6088).
  carried=$(printf '%s' "$change" | awk -F'\t' 'BEGIN { OFS = "\t" } { if ($6 != "" && $7 != "") $6 = $6 "," $7; else if ($7 != "") $6 = $7; print }')
  head=$(ahead_change_head "$change")
  [ -n "$head" ] || continue
  # Nor one whose push would be refused over what only the landing's body explains (#6373, #6387).
  [ "$(ahead_refused "$landing" "$change" "$checks")" = no ] || continue
  # A change held through a waiting issue cannot land, so a push to it would spend a run for nothing (#5901).
  waits=no
  for i in $(printf '%s' "$change" | cut -f6 | tr ',' ' '); do
    marks=$(gh api "repos/{owner}/{repo}/issues/$i" --jq '[.labels[]?.name] | join(",")' 2>/dev/null) && [ "$(ahead_waits "$marks")" = no ] || { waits=yes; break; }
  done
  [ "$waits" = no ] || continue
  held=$(gh api "repos/{owner}/{repo}/compare/$sha...$head?per_page=1" --jq .status 2>/dev/null | tr -d '\r')
  case "$held" in behind|diverged) ;; *) continue ;; esac
  notes=$(gh api "repos/{owner}/{repo}/issues/$n/comments?per_page=100" --jq '.[] | .body | split("\n")[0]' 2>/dev/null | tr -d '\r')
  [ "$(ahead_asked "$notes" "$sha")" = no ] || continue
  # A fix for a red main is never brought up (#5606): it would then wait on the other change, which waits on main.
  if [ "$reds_read" = no ]; then reds=$(red_main_issues) && reds_read=yes; fi
  [ "$reds_read" = yes ] && [ "$(closes_red "$(ahead_claim_issues "$carried" "$n")" "$reds")" = no ] || continue
  # Only a change the agent could claim is named, so none is sent to be turned away and no note says one was.
  taken=no
  for i in $(ahead_claim_issues "$carried" "$n"); do
    sh "$here/claim.sh" "$i" check "" fix "$n" </dev/null >/dev/null 2>&1 || { taken=yes; break; }
  done
  [ "$taken" = no ] || continue
  ahead_line "$n" "$pr" "$sha"
done
exit 0

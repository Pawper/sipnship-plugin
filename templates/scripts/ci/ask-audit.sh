#!/bin/sh
# For the nightly audit: every open issue waiting on the owner with no ask, or
# an ask the builder cannot answer as written (no choices, not exactly one
# recommended, a choice cut off, our working words), one line each, "#N: what to fix."
# The same rule the state-label hook holds inside a session, for an agent
# without hooks or a state set from GitHub's own page. The ask is the newest
# comment that carries one, posted since the issue was set to waiting on the
# owner or up to ten minutes before, as the dashboard reads it. REST only, a
# few calls per waiting issue; prints nothing when all is well or GitHub
# cannot be asked. Needs GH_REPO, unless issue numbers are given.
#   sh ask-audit.sh                    every waiting issue, one fix line each
#   sh ask-audit.sh --verdicts N...    these issues only, "N<TAB>WORD" each
#                                      (ask_check's word), for the drive's plan
#   sh ask-audit.sh --voice            every waiting issue and held pull request whose ask or hold
#                                      note went out under a person's own sign-in, not SipNShip's
#                                      (#4246): one line each, "#N: ..."
here=$(dirname "$0")
. "$here/ask-lib.sh"
words=no; voice=no
# --held N: the ask left on a held pull request, read as a waiting issue's is (#4287). Prints one fix line when the
# newest comment that asks something is badly shaped (choices with none or several recommended, a put-off, our working
# words); nothing when it is well shaped, when no comment asks, or when GitHub cannot be asked. The pull request's check
# runs it (exit 1 with the fix on a fault), so an agent without hooks is told on the pull request what to put right.
if [ "${1:-}" = --held ]; then
  [ -n "${2:-}" ] || exit 0
  held_repo=${GH_REPO:-'{owner}/{repo}'}
  held_out=$(gh api "repos/$held_repo/issues/$2/comments?per_page=100" \
    --jq 'reverse | .[] | .body, "'"$ASK_NEXT"'"' 2>/dev/null) || exit 0
  held_word=$(printf '%s\n' "$held_out" | ask_check)
  # No ask, a bare question, or an ask about another issue is no shape fault on a hold: only choices badly given are.
  case "$held_word" in none|one|instructions|question|other|twice) exit 0 ;; esac
  held_fix=$(ask_fix "$held_word")
  [ -z "$held_fix" ] || { printf "The ask on this held pull request cannot be read as written: %s.\n" "$held_fix"; exit 1; }
  exit 0
fi
[ "${1:-}" = --verdicts ] && { words=yes; shift; }
[ "${1:-}" = --voice ] && { voice=yes; shift; }
repo=${GH_REPO:-}
[ -n "$repo" ] || [ $# -eq 0 ] || repo='{owner}/{repo}'
[ -n "$repo" ] || exit 0
if [ "$voice" = yes ]; then
  # An agent's ask or hold note belongs to SipNShip (#4246); one posted by a person's own account (a Bot is the
  # app) is named, so the builder knows their sign-in spoke for an agent and the fallback gets found.
  cand=$(gh api "repos/$repo/issues?state=open&per_page=100" --paginate \
    --jq '.[] | select([.labels[].name | ascii_downcase | test("^state: ?waiting-on-owner$|^queue:hold$")] | any) | .number' 2>/dev/null) || exit 0
  for n in $cand; do
    who=$(gh api "repos/$repo/issues/$n/comments?per_page=100" \
      --jq '[.[] | select(.body | test("Recommended\\.|sipnship-design-held"))] | last // empty | select(.user.type != "Bot") | .user.login' 2>/dev/null) || continue
    [ -z "$who" ] || printf '#%s: its ask or hold note was posted with the sign-in of %s, not as SipNShip.\n' "$n" "$who"
  done
  exit 0
fi
waiting='ascii_downcase | test("^state: ?waiting-on-owner$")'
if [ $# -gt 0 ]; then nums=$*
else
  nums=$(gh api "repos/$repo/issues?state=open&per_page=100" --paginate \
    --jq ".[] | select(.pull_request | not) | select([.labels[].name | $waiting] | any) | .number" 2>/dev/null) || exit 0
fi
one_issue() {
  n=$1
  set_at=$(gh api "repos/$repo/issues/$n/events?per_page=100" \
    --jq "[.[] | select(.event == \"labeled\" and (.label.name | $waiting))] | last | .created_at // empty" 2>/dev/null) || set_at=""
  keep='true'
  [ -z "$set_at" ] || keep="(.created_at | fromdateiso8601) >= ((\"$set_at\" | fromdateiso8601) - 600)"
  out=$(gh api "repos/$repo/issues/$n/comments?per_page=100" \
    --jq "[.[] | select($keep)] | reverse | .[] | .body, \"$ASK_NEXT\"" 2>/dev/null) || return 0
  word=$(printf '%s\n' "$out" | ask_check)
  if [ "$words" = yes ]; then printf '%s\t%s\n' "$n" "$word"; return 0; fi
  fix=$(ask_fix "$word")
  # Left waiting with nothing asked, the app says "your agent is putting it right" and its sweep sets it back to Ready
  # within minutes; one still waiting after an hour was not put right, so the line says so.
  if [ "$word" = none ] && [ -n "$set_at" ]; then
    old=$(gh api "repos/$repo/issues/$n/events?per_page=100" \
      --jq "[.[] | select(.event == \"labeled\" and (.label.name | $waiting))] | last | .created_at | fromdateiso8601 | (now - .) > 3600" 2>/dev/null) || old=""
    [ "$old" != true ] || fix="it has been waiting on the owner with nothing asked for more than an hour, and the row says your agent is putting it right; set it back to Ready or leave the ask. $fix"
  fi
  [ -z "$fix" ] || printf '#%s: %s.\n' "$n" "$fix"
}
# The plan's verdicts are read four issues at a time: two calls an issue, one after the other, took 15 s for nine
# waiting issues (#6049). Each prints its one line whole, and the reader takes them by number, in any order.
running=0
for n in $nums; do
  if [ "$words" != yes ]; then one_issue "$n"; continue; fi
  one_issue "$n" &
  running=$((running + 1))
  [ "$running" -lt 4 ] || { wait; running=0; }
done
wait
exit 0

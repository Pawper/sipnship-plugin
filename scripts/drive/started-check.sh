#!/bin/sh
# After a look ends: which of the goals it said it started are really working (#3404).
# wake-check.sh leaves the approved dispatch goals' issues in .scratch/drive/started-goals.txt, one a line.
# An issue counts as started only when a claim is still held on it, a worktree for its branch
# (issue-N or issue-N-...) exists, and its agent has shown a sign in the last quarter hour (#5486): the claim
# and release notes on the issue, a push of its branch, or a change in its worktree, read by agent_on_it
# (fix-side-lib.sh). A claim and a worktree stay behind when the agent has ended, so they alone say nothing.
# An agent started moments ago counts: its claim and its worktree are new. No process id is read.
# An agent that finished counts too (#6825), though it has released its claim: since the look began (the time the
# goals file was written, or STARTED_SINCE) a branch of the issue's was committed to or pushed, or the issue is
# now closed or waiting on the builder. One that left with none of these is still named as not live.
# Reads only: the claim, the issue and its comments over REST, and the local worktrees and branches.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/started-check.sh"
# Prints "live N", "done N" or "not live N: why" for each issue, then
# "started-check: LIVE of TOTAL", where LIVE counts the live and the done; nothing when no goals were left, so a look of requests only is untouched.
here=$(dirname "$0")
file=${STARTED_GOALS:-.scratch/drive/started-goals.txt}
[ -s "$file" ] || exit 0
. "$here/comments-page-lib.sh"; . "$here/fix-side-lib.sh"; . "$here/claim-lib.sh"; . "$here/taken-lib.sh"
type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-120}" git "$@"; else git "$@"; fi; }
mins=${STARTED_MINUTES:-15}
now=${STARTED_NOW:-$(date +%s)}
# "PATH<TAB>BRANCH" for each worktree with a branch out.
trees=$(gitb worktree list --porcelain 2>/dev/null | tr -d '\r' | awk 'index($0, "worktree ") == 1 { p = substr($0, 10) } index($0, "branch refs/heads/") == 1 { print p "\t" substr($0, 19) }')
if stat -c %Y . >/dev/null 2>&1; then st_flag=-c; st_fmt=%Y; else st_flag=-f; st_fmt=%m; fi
# tree_heard PATH: when work last changed in the worktree, epoch seconds: the newest of its HEAD reflog (made
# with the worktree, moved by each commit) and the files its status lists. Nothing when it cannot be read.
tree_heard() {
  th_gd=$(gitb -C "$1" rev-parse --absolute-git-dir 2>/dev/null | tr -d '\r')
  [ -n "$th_gd" ] || return 0
  { printf '%s\n' "$th_gd/logs/HEAD"
    gitb --no-optional-locks -C "$1" -c core.quotePath=false status --porcelain --untracked-files=all 2>/dev/null | tr -d '\r' | head -n 200 | cut -c4- | sed 's/.* -> //; s/^"//; s/"$//' | TH_DIR=$1 awk '{ print ENVIRON["TH_DIR"] "/" $0 }'
  } | tr '\n' '\0' | xargs -0 stat "$st_flag" "$st_fmt" 2>/dev/null | grep '^[0-9][0-9]*$' | sort -n | tail -n 1
}
since=${STARTED_SINCE:-$(stat "$st_flag" "$st_fmt" "$file" 2>/dev/null)}
# did_work N: the reflogs of the issue's branches, local and pushed, then the issue itself. A branch only made, or
# moved by a fetch, is no work.
did_work() {
  for ref in $(gitb for-each-ref --format='%(refname)' "refs/heads/issue-$1" "refs/heads/issue-$1-*" "refs/heads/fix-$1" "refs/remotes/origin/issue-$1" "refs/remotes/origin/issue-$1-*" "refs/remotes/origin/fix-$1" 2>/dev/null | tr -d '\r'); do
    gitb log -g --date=unix --format='%gd%x09%gs' "$ref" 2>/dev/null
  done | awk -F'\t' -v since="$since" 'since ~ /^[0-9]+$/ && $2 ~ /^(commit|update by push)/ && match($1, /@[{][0-9]+[}]/) && substr($1, RSTART + 2, RLENGTH - 3) + 0 >= since + 0 { found = 1 } END { exit !found }' && return 0
  [ "$(gh api "repos/{owner}/{repo}/issues/$1" --jq 'if .state == "closed" or any(.labels[].name | ascii_downcase; test("^state: ?waiting[- ]on[- ]owner$")) then "done" else "" end' 2>/dev/null | tr -d '\r')" = done ]
}
# at_work N: whether its agent is heard from now; when not, `why` says what was found instead.
at_work() {
  n=$1
  claim=$(sh "${STARTED_CLAIM:-$here/claim.sh}" "$n" check 2>/dev/null | head -n 1)
  case "$claim" in
    free*|'') why="no claim is held on it"; return 1 ;;
  esac
  mine=$(printf '%s\n' "$trees" | awk -F'\t' -v n="$n" '$2 == "issue-" n || index($2, "issue-" n "-") == 1 || $2 == "fix-" n')
  [ -n "$mine" ] || { why="no worktree for it"; return 1; }
  notes=$(gh api "repos/{owner}/{repo}/issues/$n/comments?$(comments_page $n)" --jq 'reverse | .[] | "\(.created_at | fromdateiso8601)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null | tr -d '\r')
  signs=$(agent_signs "$(printf '%s\n%s\n' "$notes" "$(claim_held_lines "$n" | cut -f2,3)")")
  left=$(printf '%s' "$signs" | cut -f1)
  heard=$( { printf '%s\n' "$signs" | cut -f2
    printf '%s\n' "$mine" | while IFS="$(printf '\t')" read -r path branch; do
      tree_heard "$path"
      gitb log -1 --format=%ct "refs/remotes/origin/$branch" --not refs/remotes/origin/main 2>/dev/null  # its last push of its own
    done; } | grep '^[0-9][0-9]*$' | sort -n | tail -n 1)
  [ "$(agent_on_it "$left" "$heard" "$now" "$mins")" != yes ] || return 0
  if [ -n "$left" ] && [ -n "$heard" ] && [ "$left" -ge "$heard" ]; then
    why="its agent has left"
  else
    why="nothing has been heard from its agent for $mins minutes"
  fi
  return 1
}
live=0; total=0
for i in $(tr -s ' \r\n' '\n\n\n' < "$file" | grep '^[0-9][0-9]*$'); do
  total=$((total + 1))
  if at_work "$i"; then live=$((live + 1)); echo "live $i"
  elif did_work "$i"; then live=$((live + 1)); echo "done $i"
  else echo "not live $i: $why"; fi
done
echo "started-check: $live of $total"

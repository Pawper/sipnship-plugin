#!/bin/sh
# After a look ends: which of the goals it said it started are really working (#3404).
# wake-check.sh leaves the approved dispatch goals' issues in .scratch/drive/started-goals.txt, one a line.
# An issue counts as started only when a claim is still held on it and a worktree for its branch
# (issue-N or issue-N-...) exists, so an agent that ended with the look is never reported as started.
# Reads only: the claim over REST (claim.sh check) and the local worktree list.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/started-check.sh"
# Prints "live N" or "not live N: why" for each issue, then
# "started-check: LIVE of TOTAL"; nothing when no goals were left, so a look of requests only is untouched.
here=$(dirname "$0")
file=${STARTED_GOALS:-.scratch/drive/started-goals.txt}
[ -s "$file" ] || exit 0
trees=$(git worktree list --porcelain 2>/dev/null | tr -d '\r' | sed -n 's#^branch refs/heads/##p')
live=0; total=0
for n in $(tr -s ' \r\n' '\n\n\n' < "$file" | grep '^[0-9][0-9]*$'); do
  total=$((total + 1))
  claim=$(sh "${STARTED_CLAIM:-$here/claim.sh}" "$n" check 2>/dev/null | head -n 1)
  case "$claim" in
    free*|'') echo "not live $n: no claim is held on it"; continue ;;
  esac
  if printf '%s\n' "$trees" | grep -Eq "^(issue-$n|issue-$n-.*|fix-$n)$"; then
    live=$((live + 1)); echo "live $n"
  else
    echo "not live $n: no worktree for it"
  fi
done
echo "started-check: $live of $total"

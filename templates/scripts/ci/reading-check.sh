#!/bin/sh
# Fail a pull request whose latest reading of its head commit sent it back (specs/009-queue-requests, "A change is
# read by another agent before it lands"). The drive leaves one mark on the change,
# `<!-- sipnship-reading head=SHA state=reading|sound|sent-back findings=N -->`; the queue holds a change still being
# read, so only "sent back" fails here. A mark of an earlier head says nothing, and a read that fails holds nothing.
# Usage: sh scripts/ci/reading-check.sh PR (no number, as before a push, checks nothing)
here=$(dirname "$0")
. "$here/rules-lib.sh"
rule_skip change-read && exit 0
pr=${1:-}
[ -n "$pr" ] || { echo "No pull request yet, so there is no reading to check."; exit 0; }
head=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq .head.sha 2>/dev/null | tr -d '\r') ||
  { echo "The reading could not be read, so nothing was held."; exit 0; }
bodies=$(gh api --paginate "repos/{owner}/{repo}/issues/$pr/comments?per_page=100" --jq '.[].body' 2>/dev/null) ||
  { echo "The reading could not be read, so nothing was held."; exit 0; }
state=$(printf '%s\n' "$bodies" | tr -d '\r' | awk -v head="$head" '
  /<!-- sipnship-reading / && index($0, "head=" head " ") { s = $0; sub(/.*state=/, "", s); sub(/ .*/, "", s); last = s }
  END { print last }')
case "$state" in
  sent-back)
    echo "Another agent read this change and sent it back with something to fix. Fix what its comment says and push; the change is read again." >&2
    exit 1 ;;
  reading) echo "Another agent is still reading this change; the queue waits for it." ;;
  sound) echo "Another agent read this change and sent nothing back." ;;
  *) echo "No reading of this commit yet." ;;
esac

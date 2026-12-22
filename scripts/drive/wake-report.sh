#!/bin/sh
# Reports which word started each round on the drive issue, and roughly
# how long it ran, from the sipnship-started-by and sipnship-proposal
# markers publish-round.sh writes on every comment it posts (#2984,
# #2957), and each start a connected plugin wake heard and did not take,
# with why, from the sipnship-wake-passed marker wake-passed.sh leaves
# (#3013). The pure parsing lives in wake-report-lib.sh (wake_report_rows,
# wake_report_lines), tested against a fixture by tests/run.sh, not the
# live issue; this script only reads the drive issue over REST and prints
# what the lib returns.
#
# Usage, from the project root:
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/wake-report.sh" [--issue N] [--since DAYS]
#
# --issue names the drive issue when more than one is open, or when none
# carries the label right now; without it, the one open issue labeled
# drive is used. --since DAYS drops any event older than that many days
# (decimals allowed, e.g. 0.25 for six hours); without it, every comment
# the newest two pages hold is read (comment_pages, round-lib.sh -- the
# same ~200-comment window every other drive/ script reads this issue
# through, not the issue's whole history).
# Everything here is REST. Needs gh signed in.
here=$(dirname "$0")
. "$here/round-lib.sh"
. "$here/wake-report-lib.sh"

issue=""; since=""
while [ $# -gt 0 ]; do
  case "$1" in
    --issue) shift; issue=$1 ;;
    --since) shift; since=$1 ;;
    -*) echo "wake-report: unknown option $1" >&2; exit 2 ;;
    *) echo "wake-report: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done

if [ -z "$issue" ]; then
  issue=$(gh api "repos/{owner}/{repo}/issues?labels=drive&state=open&per_page=1" --jq '.[0].number // empty' 2>/dev/null) || { . "$here/gh-limit-lib.sh"; echo "wake-report: $(drive_lookup_why)." >&2; exit 1; }
  issue=$(printf '%s' "$issue" | tr -d '\r')
fi
[ -n "$issue" ] || { echo "wake-report: no open issue is labeled drive; pass --issue N." >&2; exit 1; }

count=$(gh api "repos/{owner}/{repo}/issues/$issue" --jq '.comments' 2>/dev/null | tr -d '\r')
rows=""
for page in $(comment_pages "$count"); do
  rows="${rows}$(gh api "repos/{owner}/{repo}/issues/$issue/comments?per_page=100&page=$page" --jq '.[] | .created_at + "\t" + .user.login + "\t" + (.body | gsub("\t"; " ") | gsub("\r"; "") | gsub("\n"; "\\n"))' 2>/dev/null)
"
done

since_epoch=0
case "$since" in
  ''|*[!0-9.]*) ;;
  *) since_epoch=$(( $(date -u +%s) - $(awk -v d="$since" 'BEGIN { printf "%d", d * 86400 }') )) ;;
esac
now_epoch=$(date -u +%s)

echo "Drive issue #$issue, $(date -u +%Y-%m-%dT%H:%M:%SZ):"
wake_report_lines "$(wake_report_rows "$rows")" "$since_epoch" "$now_epoch"

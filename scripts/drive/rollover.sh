#!/bin/sh
# Roll a standing issue (the drive's, the merge queue's or the audit's) over
# to a fresh one before GitHub's 2,500-comment cap (#3107, #3103; see
# rollover-lib.sh for the threshold and what carries across). Nothing is
# deleted: the old issue's body gains one line pointing to where the project
# continues, it loses its labels, and it is closed. The new issue opens with
# the same labels (and the same title, for one found by title) and carries
# the latest round and every request still waiting on a reply, as fresh
# comments. Every reader finds it the way it already found the old one (by
# that label or title), so nothing anywhere keeps the old number.
#
# Usage, from the project root:
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/rollover.sh" --label drive
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/rollover.sh" --label audit
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/rollover.sh" --title "Merge queue"
# --label NAME finds the open issue carrying that label, which the new issue
# keeps among its others; --title TEXT finds it by an exact title instead
# (the merge queue's issue carries no label of its own).
# Prints one line: "not due: N comments on #OLD" and changes nothing when
# the issue has not reached ROLLOVER_THRESHOLD; "rolled over: #OLD -> #NEW"
# once it has moved; "none: ..." when no such issue is open; "error: ..."
# when GitHub refused a step. The old issue's close is the last write, so a
# refusal before it leaves both issues open rather than losing one; a
# refusal of the close itself still leaves the new issue carrying
# everything, so a reader never sees both issues as "the" drive issue by its
# own search (the old one has already lost its labels by then).
# Needs gh, signed in, and node for the new issue's JSON body (its labels
# are built as a real array, never a shell word list).
here=$(dirname "$0")
. "$here/rollover-lib.sh"
. "$here/round-lib.sh"
. "$here/app-post-lib.sh"  # the new issue and what it carries are posted by the app (#3324)

label=""; title=""
while [ $# -gt 0 ]; do
  case "$1" in
    --label) shift; label=$1 ;;
    --title) shift; title=$1 ;;
    *) echo "rollover: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
if [ -z "$label" ] && [ -z "$title" ]; then
  echo "Usage: rollover.sh --label NAME | --title TEXT" >&2
  exit 2
fi

if [ -n "$title" ]; then
  found=$(gh api "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq --arg t "$title" '.[] | select(.title == $t) | [(.number|tostring), ([.labels[].name]|join(",")), (.comments|tostring), .title] | @tsv' 2>/dev/null | tr -d '\r' | head -n 1)
else
  found=$(gh api "repos/{owner}/{repo}/issues?labels=$label&state=open&per_page=1" --jq '.[0] // empty | [(.number|tostring), ([.labels[].name]|join(",")), (.comments|tostring), .title] | @tsv' 2>/dev/null | tr -d '\r')
fi
[ -n "$found" ] || { echo "none: no open issue found"; exit 0; }
old=$(printf '%s' "$found" | cut -f1)
oldlabels=$(printf '%s' "$found" | cut -f2)
count=$(printf '%s' "$found" | cut -f3)
oldtitle=$(printf '%s' "$found" | cut -f4)

due=$(rollover_due "$count")
if [ "$due" != yes ]; then echo "not due: $count comments on #$old"; exit 0; fi

tmp="${TMPDIR:-/tmp}/rollover.$$"
rollover_new_body "$old" > "$tmp.body"
new=$(app_post_rollover_open "$oldtitle" "$(cat "$tmp.body")" "$oldlabels")
if [ -z "$new" ]; then
  node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({title:process.argv[1],body:fs.readFileSync(process.argv[2],"utf8"),labels:process.argv[3]?process.argv[3].split(",").filter(Boolean):[]}))' "$oldtitle" "$tmp.body" "$oldlabels" > "$tmp.create.json"
  new=$(gh api -X POST "repos/{owner}/{repo}/issues" --input "$tmp.create.json" --jq .number 2>"$tmp.err")
  rm -f "$tmp.create.json"
fi
case "$new" in '' | *[!0-9]*) echo "error: GitHub refused the new issue ($(head -n 1 "$tmp.err" 2>/dev/null))"; rm -f "$tmp.body" "$tmp.err"; exit 1 ;; esac
rm -f "$tmp.body" "$tmp.err"

# Every label of the old issue stays on the new one, Auto Drive's `drive:auto` included (#4172): whichever way the new issue was opened, add them again, which changes nothing for one already there.
if [ -n "$oldlabels" ]; then
  node -e 'process.stdout.write(JSON.stringify({labels:process.argv[1].split(",").filter(Boolean)}))' "$oldlabels" | gh api -X POST "repos/{owner}/{repo}/issues/$new/labels" --input - >/dev/null 2>"$tmp.err" || echo "rollover: could not copy the labels ($oldlabels) onto #$new" >&2
  rm -f "$tmp.err"
fi

# Carry the latest round and any request still waiting on a reply across, as fresh comments on the new issue.
rows=""
for page in $(comment_pages "$count"); do
  rows="${rows}$(gh api "repos/{owner}/{repo}/issues/$old/comments?per_page=100&page=$page" --jq '.[] | "\(.id)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null)
"
done
carry_comments "$rows" | while IFS= read -r line; do
  [ -n "$line" ] || continue
  app_post_rollover_comment "$new" "$line" >/dev/null 2>&1 || gh api -X POST "repos/{owner}/{repo}/issues/$new/comments" -f "body=$line" >/dev/null 2>>"$tmp.err"
done

rollover_old_body "$(gh api "repos/{owner}/{repo}/issues/$old" --jq .body 2>/dev/null)" "$new" > "$tmp.oldbody"
if ! gh api -X PATCH "repos/{owner}/{repo}/issues/$old" -F "body=@$tmp.oldbody" >/dev/null 2>>"$tmp.err"; then
  echo "error: #$old gained a successor (#$new) but GitHub refused to update its body ($(tail -n 1 "$tmp.err" 2>/dev/null)); it still carries its labels, so a reader may still find it instead" >&2
  rm -f "$tmp.oldbody" "$tmp.err"
  exit 1
fi
rm -f "$tmp.oldbody"
gh api -X PUT "repos/{owner}/{repo}/issues/$old/labels" --input - >/dev/null 2>>"$tmp.err" <<'EOF_EMPTY'
{"labels":[]}
EOF_EMPTY
if ! gh api -X PATCH "repos/{owner}/{repo}/issues/$old" -f state=closed >/dev/null 2>>"$tmp.err"; then
  echo "error: #$old lost its labels and gained a successor (#$new) but GitHub refused to close it ($(tail -n 1 "$tmp.err" 2>/dev/null)); close it by hand so nothing still searches for it there" >&2
  rm -f "$tmp.err"
  exit 1
fi
rm -f "$tmp.err"
echo "rolled over: #$old -> #$new"

#!/bin/sh
# The round's last step (specs/023-drive-on-work, #2128): settle each issue the round took that its landed pull
# request left open in Ready, in the same run that sees the pull requests merged, so no round looks finished with a
# loose end. An issue with a "Left:" note gets what is left filed as its own issue and is closed with a link to it; one
# with no note gets a "Settled:" comment saying it was not built this round and is Ready for the next. Prints, one a
# line on stdout, the issues it could not settle (each also said plainly on stderr); the round is not over while any is.
#
# A "Settled:" note names its round in a hidden mark, so it is found inside the issue's one status note, which the
# service edits in place and whose own time is older than the round (#5285, #5754). A note with no mark, written by an
# older copy of this script, is read by its time.
#
# Usage, from the project root: sh settle-round.sh COMMENTS_FILE OPEN_PULLS_FILE
# COMMENTS_FILE is the drive issue's comments (started_units' shape), OPEN_PULLS_FILE every open pull request's number.
here=$(dirname "$0")
. "$here/round-state-lib.sh"
. "$here/settle-lib.sh"
. "$here/left-lib.sh"
# What this look closed, and the issue filed for what was left of it, one "OLD<TAB>NEW" a line (NEW empty when nothing was
# left): the approval swaps them in its dispatches, so a round never starts an issue this step closed (#6295).
moved=.scratch/drive/settle-moved.txt; mkdir -p .scratch/drive 2>/dev/null; : > "$moved" 2>/dev/null
command -v gh >/dev/null 2>&1 || exit 0
comments=$(cat "${1:-/dev/null}" 2>/dev/null); all_open=$(cat "${2:-/dev/null}" 2>/dev/null)
started_iso=$(printf '%s\n' "$comments" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"started"' | tail -n 1 | cut -f1)
[ -n "$started_iso" ] || exit 0
landed=$(started_units "$comments" | awk -F'\t' -v open="$all_open" 'BEGIN { n = split(open, a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") op[a[i]] = 1 } $1 != "" && !($1 in op) { print $2 }' | tr ' ' '\n' | sed '/^$/d' | sort -un)
[ -n "$landed" ] || exit 0
# What one look found final is kept for the next (#6262): an issue that is closed, or already carries this round's note, is
# never asked about again while the round is the same, so a look that ran out of time here does not start over.
scratch=.scratch/drive; mkdir -p "$scratch" 2>/dev/null
kept="$scratch/settle-final.txt"
[ "$(head -n 1 "$kept" 2>/dev/null | tr -d '\r')" = "$started_iso" ] || printf '%s\n' "$started_iso" > "$kept" 2>/dev/null
# Every issue still to be asked about is read in ONE call (#6785): three calls an issue ran the approval past its limit on a
# round that had just landed. One line each, "N<TAB>open|closed<TAB>STATE or -<TAB>noted yes|no<TAB>times reopened since".
# An issue that read did not answer, or all of them when it fails, is asked about on its own, as before.
ask=$(for n in $landed; do grep -qx "$n" "$kept" 2>/dev/null || echo "$n"; done)
reads=""; q=""
for n in $ask; do q="$q i$n: issueOrPullRequest(number: $n) { ... on Issue { number state labels(first: 50) { nodes { name } } comments(last: 100) { nodes { body createdAt } } timelineItems(last: 20, itemTypes: [REOPENED_EVENT]) { nodes { ... on ReopenedEvent { createdAt } } } } }"; done
[ -z "$q" ] || reads=$(gh api graphql -F owner='{owner}' -F name='{repo}' -f query="query(\$owner:String!,\$name:String!){repository(owner:\$owner,name:\$name){$q}}" \
  --jq ".data.repository | to_entries[] | .value | select(. != null and .number != null) | [(.number | tostring), (.state | ascii_downcase), ([.labels.nodes[].name | ascii_downcase | select(startswith(\"state:\"))] | first // \"\" | sub(\"^state: ?\"; \"\") | if . == \"\" then \"-\" else . end), (if ([.comments.nodes[] | select((.body | contains(\"<!-- sipnship-settled $started_iso -->\")) or (.createdAt >= \"$started_iso\" and (.body | test(\"(^|\\n)Settled:\"))))] | length) > 0 then \"yes\" else \"no\" end), ([.timelineItems.nodes[] | select(.createdAt >= \"$started_iso\")] | length | tostring)] | @tsv" 2>/dev/null | tr -d '\r')
facts=""
tab=$(printf '\t')
for n in $ask; do
  line=$(printf '%s\n' "$reads" | grep "^$n$tab")
  if [ -n "$line" ]; then
    set -- $line
    [ "$2" = open ] || { echo "$n" >> "$kept"; continue; }
    state=$3; [ "$state" != - ] || state=""; reopened=$5
    [ "$4" != yes ] || { echo "$n" >> "$kept"; reopened=1; }
    facts="${facts}${n}${tab}${state}${tab}$([ "$reopened" -gt 0 ] && echo yes || echo no)
"
    continue
  fi
  row=$(gh api "repos/{owner}/{repo}/issues/$n" --jq 'select(.state == "open") | [.number, ([.labels[].name | ascii_downcase | select(startswith("state:"))] | first // "" | sub("^state: ?"; ""))] | @tsv' 2>/dev/null | tr -d '\r')
  [ -n "$row" ] || { echo "$n" >> "$kept"; continue; }
  noted=$(gh api "repos/{owner}/{repo}/issues/$n/comments?per_page=100" --jq "[.[] | select((.body | contains(\"<!-- sipnship-settled $started_iso -->\")) or (.created_at >= \"$started_iso\" and (.body | test(\"(^|\\n)Settled:\"))))] | length" 2>/dev/null | tr -d '\r')
  # An issue a person reopened since the round began is theirs: a "Left:" note from before it, or the landed change that once named
  # it, is no reason to close it again (#4884). One whose events cannot be read is left alone too, never closed on a guess.
  if [ "${noted:-0}" -gt 0 ]; then echo "$n" >> "$kept"; reopened=0; else
  reopened=$(gh api "repos/{owner}/{repo}/issues/$n/events?per_page=100" --jq "[.[] | select(.event == \"reopened\" and .created_at >= \"$started_iso\")] | length" 2>/dev/null | tr -d '\r') || reopened=1; fi
  case "$reopened" in ''|*[!0-9]*) reopened=1 ;; esac
  facts="${facts}${row}	$([ "${noted:-0}" -gt 0 ] || [ "$reopened" -gt 0 ] && echo yes || echo no)
"
done
todo=$(settle_candidates "$comments" "$all_open" "$facts")
for n in $todo; do
  title=$(gh api "repos/{owner}/{repo}/issues/$n" --jq .title 2>/dev/null | tr -d '\r')
  said=$(left_comments_say "$(gh api "repos/{owner}/{repo}/issues/$n/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | gsub("\n"; "\\n")' 2>/dev/null)")
  case "$(left_is_nothing "$said"):$said" in
    yes:*)  # its own note says nothing is left: closed, never filed again as what is left (#5332)
      printf 'Settled: its last note says nothing is left to build, so it is closed.\n<!-- sipnship-settled %s -->\n' "$started_iso" > "$scratch/settle-$n-note.md"
      sh "$here/comment.sh" "$n" "$scratch/settle-$n-note.md" >/dev/null 2>&1 && gh api -X PATCH "repos/{owner}/{repo}/issues/$n" -f state=closed -f state_reason=completed >/dev/null 2>&1 \
        && { printf '%s\t\n' "$n" >> "$moved"; echo "settle: #$n closed, nothing is left to build" >&2; } || { echo "settle: could not close #$n" >&2; echo "$n"; }
      ;;
    no:left*)
      left=${said#left	}; left=${left%%	*}
      # The original's own Touches line leads the new issue, so the next plan can place it without a look (#6603).
      touches=$(gh api "repos/{owner}/{repo}/issues/$n" --jq .body 2>/dev/null | tr -d '\r' | grep -m 1 '^[[:space:]]*Touches:' | sed 's/^[[:space:]]*//')
      [ -z "$touches" ] || touches="$touches

"
      printf '%s%s\n\nLeft from #%s, whose change landed and did not build this.\n' "$touches" "$left" "$n" > "$scratch/settle-$n.md"
      # This note rarely carries the parent's files in a shape the gate reads as Touches (left_comments_say's
      # "areas" are names, not paths); filing it without one still leaves the plan able to hold it and say why
      # (#3196), the same as before this gate existed, rather than failing the settle step outright.
      filed=$(ISSUE_OPEN_KEY="left-from-$n" ISSUE_OPEN_TOUCHES_LATER=1 sh scripts/issue-open.sh "$(left_title "$title" "left	$left")" "$scratch/settle-$n.md" state:ready 2>&1) || { echo "settle: could not file what is left of #$n: $filed" >&2; echo "$n"; continue; }
      newn=$(printf '%s' "$filed" | sed -n 's/^Filed issue #\([0-9][0-9]*\).*/\1/p' | head -n 1)
      printf 'Settled: what is left is filed as its own issue (#%s), and this one is closed.\n<!-- sipnship-settled %s -->\n' "${newn:-new}" "$started_iso" > "$scratch/settle-$n-note.md"
      sh "$here/comment.sh" "$n" "$scratch/settle-$n-note.md" >/dev/null 2>&1 && gh api -X PATCH "repos/{owner}/{repo}/issues/$n" -f state=closed >/dev/null 2>&1 \
        && { printf '%s\t%s\n' "$n" "$newn" >> "$moved"; echo "settle: #$n closed, what is left is $filed" >&2; } || { echo "settle: could not close #$n after filing $filed" >&2; echo "$n"; }
      ;;
    *)
      printf 'Settled: this round did not build it, and it is Ready for the next one. Nothing more is needed from this round.\n<!-- sipnship-settled %s -->\n' "$started_iso" > "$scratch/settle-$n-note.md"
      sh "$here/comment.sh" "$n" "$scratch/settle-$n-note.md" >/dev/null 2>&1 && echo "settle: #$n was not built this round; it stays Ready" >&2 || { echo "settle: could not settle #$n" >&2; echo "$n"; }
      ;;
  esac
done
exit 0

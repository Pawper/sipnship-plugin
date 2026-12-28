section 'an approved change is not put back to waiting by a look that began before the approval'
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/auto-lib.sh"
. "$root/scripts/drive/round-lib.sh"
. "$root/scripts/drive/answers-lib.sh"
. "$root/scripts/drive/stale-lib.sh"
. "$root/scripts/drive/answers-lib.sh"; . "$root/scripts/drive/stale-hold-lib.sh"
. "$root/templates/scripts/ci/ask-lib.sh"; . "$root/templates/scripts/ci/held-ask-lib.sh"
ap_url=https://github.com/maya/rooftop-garden/pull/1201
# One comment a line, oldest first, a line end inside one written as "\n": the form the look reads them in.
ap_question() { held_ask "$1" 'Frost alerts for the rooftop beds' "$ap_url" | awk 'BEGIN { ORS = "\\n" } { print }'; echo; }
ap_say() { printf 'Maya answered on the dashboard: %s\\nBuilder answer: #1106 choice %s by maya\n' "$1" "$2"; }

# A stood-in gh: the issue, its comments and the pull request are files in $AP_DIR, a missing file is a read that fails,
# every call is logged, and a write keeps its body.
ap_dir=$(mktemp -d); mkdir -p "$ap_dir/bin"
cat > "$ap_dir/bin/gh" <<'GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/calls"
case "$*" in
  *"-X PUT"*) { printf 'PUT %s\n' "$*"; cat; echo; } >> "$AP_DIR/log" ;;
  *"-X POST"*) printf 'POST %s\n' "$*" >> "$AP_DIR/log" ;;
  *"/comments"*) [ -f "$AP_DIR/comments" ] || exit 1; cat "$AP_DIR/comments" ;;
  *"/pulls/"*) [ -f "$AP_DIR/pull" ] || exit 1; cat "$AP_DIR/pull" ;;
  *"/issues/"*) [ -f "$AP_DIR/issue" ] || exit 1; cat "$AP_DIR/issue" ;;
esac
GH
chmod +x "$ap_dir/bin/gh"
ap_reset() { rm -f "$ap_dir/calls" "$ap_dir/log" "$ap_dir/comments" "$ap_dir/pull" "$ap_dir/issue"; : > "$ap_dir/calls"; : > "$ap_dir/log"; printf 'open\nstate:in-progress\ntask\nrooftop\n' > "$ap_dir/issue"; printf 'Frost alerts for the rooftop beds\t%s\topen\tyes\n' "$ap_url" > "$ap_dir/pull"; }
ap_facts=$(printf 'issue\t1106\tReview drawer\tstate:in-progress,task\tx\tbody\nissue\t1107\tWatering follows the season\tstate:waiting-on-owner,task\tx\tbody\n')
ap_line=$(printf 'stale\t1106\twaiting\t1201\tReview drawer')
ap_run() { (PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; here="$root/scripts/drive"; "$@" 2>&1); }
ap_puts() { grep -c '^PUT' "$ap_dir/log"; }

# Still held, asked and not answered: set as before, with the labels the issue has now (one added since the look read it is kept).
ap_reset; ap_question 1201 > "$ap_dir/comments"
ap_out=$(ap_run stale_apply "$ap_line" "$ap_facts")
eq "still held and unanswered: the State is set, once" "1 stale: #1106 already carries the question about #1201, so only its State is set." "$(ap_puts) $ap_out"
eq "the labels written are the issue's labels at that moment, so one added in between is kept" '{"labels":["task","rooftop","state:waiting-on-owner"]}' "$(grep -A1 '^PUT' "$ap_dir/log" | tail -n 1)"

# The hold came off between the look's read and its write.
ap_reset; ap_question 1201 > "$ap_dir/comments"; printf 'Frost alerts for the rooftop beds\t%s\topen\tno\n' "$ap_url" > "$ap_dir/pull"
ap_out=$(ap_run stale_apply "$ap_line" "$ap_facts")
eq "the hold taken off between the read and the write leaves the State alone" "0 stale: pull request #1201 is no longer held, so #1106 is left as it is." "$(ap_puts) $ap_out"
ap_reset; ap_question 1201 > "$ap_dir/comments"; printf 'Frost alerts for the rooftop beds\t%s\tclosed\tyes\n' "$ap_url" > "$ap_dir/pull"
ap_run stale_apply "$ap_line" "$ap_facts" >/dev/null
eq "a pull request that is no longer open is not a reason to wait" "0" "$(ap_puts)"

# The question was answered between them.
ap_reset; { ap_question 1201; ap_say 'Yes, let it land.' 1; } > "$ap_dir/comments"
ap_out=$(ap_run stale_apply "$ap_line" "$ap_facts")
eq "a question approved between the read and the write leaves the State alone, though the hold is still on" "0 stale: the question on #1106 about #1201 was approved, so #1106 is left as it is." "$(ap_puts) $ap_out"
ap_reset; { ap_question 1201; ap_say 'Please change the wording.' 2; } > "$ap_dir/comments"
ap_run stale_apply "$ap_line" "$ap_facts" >/dev/null
eq "an answer asking for changes is not an approval" "1" "$(ap_puts)"
ap_reset; { ap_question 1201; ap_say 'Yes.' 1; ap_say 'Wait, change it.' 2; } > "$ap_dir/comments"
ap_run stale_apply "$ap_line" "$ap_facts" >/dev/null
eq "the newest answer after the question decides" "1" "$(ap_puts)"
ap_reset; { ap_question 1201; ap_say 'Yes, let it land.' 1; ap_question 1201; } > "$ap_dir/comments"
ap_run stale_apply "$ap_line" "$ap_facts" >/dev/null
eq "a change held again after an approval, with a newer question, still goes to waiting" "1" "$(ap_puts)"
ap_reset; { ap_question 1199; ap_say 'Yes.' 1; ap_question 1201; } > "$ap_dir/comments"
ap_run stale_apply "$ap_line" "$ap_facts" >/dev/null
eq "an approval of another change's question does not count" "1" "$(ap_puts)"

# No question yet: the question is posted, then the State set from the fresh issue.
ap_reset; mkdir -p "$ap_dir/app"; : > "$ap_dir/comments"
ap_run stale_apply "$ap_line" "$ap_facts" >/dev/null
eq "unanswered with no question yet: the question is posted and the State set" "1 1" "$(grep -c '^POST' "$ap_dir/log") $(ap_puts)"

# A read that fails writes nothing, and says so.
ap_reset; ap_question 1201 > "$ap_dir/comments"; rm -f "$ap_dir/pull"
ap_out=$(ap_run stale_apply "$ap_line" "$ap_facts")
eq "a pull request that cannot be read writes nothing and says so" "0 stale: could not read pull request #1201 just now; #1106 is left In progress, and the next look tries again." "$(ap_puts) $ap_out"
ap_reset; rm -f "$ap_dir/comments"
ap_out=$(ap_run stale_apply "$ap_line" "$ap_facts")
eq "comments that cannot be read write nothing and say so" "0 stale: could not read the comments of #1106 just now, so nothing is written for it this time; the next look tries again." "$(ap_puts) $ap_out"
ap_reset; ap_question 1201 > "$ap_dir/comments"; rm -f "$ap_dir/issue"
ap_out=$(ap_run stale_apply "$ap_line" "$ap_facts")
eq "an issue that cannot be read writes nothing and says so" "0 stale: #1106 already carries the question about #1201, so only its State is set.
stale: could not read #1106 just now, so nothing is written for it this time; the next look tries again." "$(ap_puts) $ap_out"
ap_reset; ap_question 1201 > "$ap_dir/comments"; printf 'open\nstate:ready\ntask\n' > "$ap_dir/issue"
ap_run stale_apply "$ap_line" "$ap_facts" >/dev/null
eq "an issue someone has moved since is left as they put it" "0" "$(ap_puts)"
ap_reset; ap_question 1201 > "$ap_dir/comments"
ap_run stale_apply "$(printf 'stale\t1106\tready\t\tReview drawer')" "$ap_facts" >/dev/null
eq "setting an issue right to Ready is written from the issue as it is now too" '{"labels":["task","rooftop","state:ready"]}' "$(grep -A1 '^PUT' "$ap_dir/log" | tail -n 1)"
ap_reset; ap_question 1201 > "$ap_dir/comments"; ap_run stale_apply "$ap_line" "$ap_facts" > /dev/null
eq "a held issue that already carries its question costs the comments, the pull request, a second look at when the question was posted, and the issue read, then its one write (#6629)" "comments pulls comments issues PUT" "$(awk '/\/comments/ { printf "comments " } /\/pulls\// { printf "pulls " } /-X PUT/ { printf "PUT" } /\/issues\/1106 / { printf "issues " }' "$ap_dir/calls" | sed 's/issues PUT/issues PUT/')"

# The safety net: waiting although approved, and its change not held.
ap_pulls=$(printf '1201\tno\t1107\n')
ap_s=$(printf 'issue\t1107\tWatering follows the season\tstate:waiting-on-owner,task\tx\tbody\n')
ap_reset; { ap_question 1201; ap_say 'Yes, let it land.' 1; } | sed 's/#1106/#1107/' > "$ap_dir/comments"; printf 'Watering follows the season\t%s\topen\tno\n' "$ap_url" > "$ap_dir/pull"
eq "an issue that waits although its question was approved and its change is not held is said" "stale	1107	approved	1201	Watering follows the season" "$(PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; stale_approved_lines "$ap_s" "$ap_pulls")"
eq "it costs two reads for that issue, both REST" "2" "$(grep -c . "$ap_dir/calls")"
eq "and is said in plain words, with no number as its label" "stale: #1107 \"Watering follows the season\" waited on you, but you approved it and its pull request #1201 is no longer held; it is put right, so it can land." "$(stale_say "$(printf 'stale\t1107\tapproved\t1201\tWatering follows the season')")"
ap_run stale_apply "$(printf 'stale\t1107\tapproved\t1201\tWatering follows the season')" "$ap_s" > /dev/null
: > "$ap_dir/log"; printf 'open\nstate:waiting-on-owner\ntask\nrooftop\n' > "$ap_dir/issue"
ap_run stale_apply "$(printf 'stale\t1107\tapproved\t1201\tWatering follows the season')" "$ap_s" > /dev/null
eq "it is put right to Ready, keeping every other label" '{"labels":["task","rooftop","state:ready"]}' "$(grep -A1 '^PUT' "$ap_dir/log" | tail -n 1)"
: > "$ap_dir/log"; printf 'open\nstate:in-progress\ntask\n' > "$ap_dir/issue"
ap_run stale_apply "$(printf 'stale\t1107\tapproved\t1201\tWatering follows the season')" "$ap_s" > /dev/null
eq "an issue no longer waiting is not written" "0" "$(ap_puts)"
eq "the plan's facts and snapshot read it as Ready" "state:ready,task|ready" "$(stale_facts "$ap_s" "$(printf 'stale\t1107\tapproved\t1201\tW')" | cut -f4 | head -n 1)|$(stale_snapshot "$(printf 'issue\t1107\tW\twaiting-on-owner\tno\n')" "$(printf 'stale\t1107\tapproved\t1201\tW')" | cut -f4)"
ap_reset; { ap_question 1201; ap_say 'Please change it.' 2; } | sed 's/#1106/#1107/' > "$ap_dir/comments"; printf 'Watering follows the season\t%s\topen\tno\n' "$ap_url" > "$ap_dir/pull"
eq "an answer asking for changes is not put right" "" "$(PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; stale_approved_lines "$ap_s" "$ap_pulls")"
ap_reset; { ap_question 1201; ap_say 'Yes.' 1; ap_question 1201; } | sed 's/#1106/#1107/' > "$ap_dir/comments"; printf 'Watering follows the season\t%s\topen\tno\n' "$ap_url" > "$ap_dir/pull"
eq "a newer question after the approval is not put right" "" "$(PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; stale_approved_lines "$ap_s" "$ap_pulls")"
ap_reset; printf 'Which bed gets the frost cloth first?\\n1. Beds by the wall. Recommended, so it is done first.\\n2. Beds by the path.\n%s\n' 'Maya answered on the dashboard: Beds by the wall.\nBuilder answer: #1107 choice 1 by maya' > "$ap_dir/comments"; printf 'Watering follows the season\t%s\topen\tno\n' "$ap_url" > "$ap_dir/pull"
eq "an issue that waits for any other reason is never put right" "" "$(PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; stale_approved_lines "$ap_s" "$ap_pulls")"
ap_reset; { ap_question 1201; ap_say 'Yes.' 1; } | sed 's/#1106/#1107/' > "$ap_dir/comments"; printf 'Watering follows the season\t%s\topen\tyes\n' "$ap_url" > "$ap_dir/pull"
eq "one whose change is held again at the fresh read is left" "" "$(PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; stale_approved_lines "$ap_s" "$ap_pulls")"
ap_reset; rm -f "$ap_dir/comments"
eq "a comments read that fails says nothing" "" "$(PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; stale_approved_lines "$ap_s" "$ap_pulls")"
ap_reset
eq "no call at all for an issue whose change is still held, or that is not waiting" "0" "$(PATH="$ap_dir/bin:$PATH" AP_DIR="$ap_dir"; export PATH AP_DIR; stale_approved_lines "$ap_facts" "$(printf '1201\tyes\t1107\n')" >/dev/null; grep -c . "$ap_dir/calls")"
eq "plan.sh puts the approved issues right in the same look" "1 1" "$(grep -c 'stale_approved_lines "\$facts" "\$pull_links"' "$root/scripts/drive/plan.sh") $(grep -c 'answers-lib.sh' "$root/scripts/drive/plan.sh")"
rm -rf "$ap_dir"

section 'an approved start is held when its issue has left Ready since the round was published (drive, #6899)'
# Maya's rooftop-garden app: the round was published with all of these Ready. "Soil sensors" (41) was then set to
# waiting on Maya, "Frost page" (43) was closed; "Watering page" (42) is still Ready.
us_d=$(mktemp -d); mkdir -p "$us_d/bin" "$us_d/proj"
cat > "$us_d/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *graphql*labels*) printf '41\tOPEN\tstate:waiting-on-owner\n42\tOPEN\tstate:ready\n43\tCLOSED\t\n' ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t1\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) cat "$US_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$us_d/bin/gh"
printf '2026-12-06T23:00:00Z\tsipnship[bot]\tProposed next round.\\n\\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[41],"areas":["beds"],"listed":true},{"issues":[42],"areas":["paths"],"listed":true},{"issues":[43],"areas":["frost"],"listed":true}],"held":[]} -->\n' > "$us_d/comments"
us_out=$( cd "$us_d/proj" && US_DIR="$us_d" WORKTREE_ACCESS_CHECK= COMMANDS_ACCESS_CHECK=off PATH="$us_d/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null )
eq "the issue now waiting on Maya is held, saying why" "1" "$(printf '%s\n' "$us_out" | grep -cx 'held: issue #41 is not started: it is now waiting on you')"
eq "the closed issue is held, saying why" "1" "$(printf '%s\n' "$us_out" | grep -cx 'held: issue #43 is not started: it has been closed')"
eq "neither is started" "0" "$(printf '%s\n' "$us_out" | grep -cE '^dispatch 4[13]')"
eq "the issue still Ready starts" "1" "$(printf '%s\n' "$us_out" | grep -c '^dispatch 42')"
. "$root/scripts/drive/unready-lib.sh"
eq "blocked, parked and paused take no start" "it is now blocked|it is now parked|it is now paused" "$(unready_why OPEN 'state: blocked')|$(unready_why OPEN 'state:parked')|$(unready_why open 'state:ready,queue:paused')"
eq "an issue set to waiting on you takes no start, whichever waiting label the board gave it (#6963)" "it is now waiting on you|it is now waiting on you" "$(unready_why open 'state:waiting-on-you')|$(unready_why OPEN 'State: Waiting on you,state:ready')"
eq "ready, in progress and unlabelled ones do" "||" "$(unready_why open state:ready)|$(unready_why open state:in-progress)|$(unready_why open '')"
# The one call fails: each issue is read on its own, and one that cannot be read is not held.
cat > "$us_d/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  *graphql*) exit 1 ;;
  *issues/41*) printf 'open\tstate:parked\n' ;;
  *) exit 1 ;;
esac
FAKE
eq "a bundle keeps the issues that still take a start" "held: issue #41 is not started: it is now parked
dispatch 42: Watering page" "$(PATH="$us_d/bin:$PATH" unready_left_out 'dispatch 41 42: Watering page' 2>/dev/null)"
# What the look already read is not asked for again (#7366): the first line and the comment count come with that call.
cat > "$us_d/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  *graphql*) printf '42\tOPEN\tstate:ready\t12\tTouches: src/water/timer.ts\n44\tOPEN\tstate:ready\t95\t\n' ;;
  *) echo "$*" >> "$US_DIR/asked" ;;
esac
FAKE
. "$root/scripts/drive/approval-time-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/fit-lib.sh"; . "$root/scripts/drive/round-said-lib.sh"
us_kept=$( cd "$us_d/proj" && mkdir -p .scratch/drive && export US_DIR="$us_d" PATH="$us_d/bin:$PATH" && UNIT_LINES=.scratch/drive/issue-lines.tsv \
  && unready_left_out 'dispatch 42 44' >/dev/null && ap_counts && printf '%s|%s|%s' "$(unit_files 42)" "$(unit_files '42 44')" "$COMMENT_COUNTS" )
eq "a unit's files come from the first line already read, and a count near a page's end is not kept" "src/water/timer.ts||42	12" "$us_kept"
eq "neither issue was asked for again" "0" "$(cat "$us_d/asked" 2>/dev/null | wc -l | tr -d ' ')"
. "$root/scripts/drive/short-looks-lib.sh"; rm -f "$us_d/proj/.scratch/drive/approval-held.txt"
( cd "$us_d/proj" && unstarted_why_keep "the start check ran out of time before it could send an agent; the next look tries again" )
eq "a round note says the start check ran out of time, never that no reason was recorded" "the start check ran out of time before it could send an agent; the next look tries again" \
  "$( cd "$us_d/proj" && US_DIR="$us_d" PATH="$us_d/bin:$PATH" start_why 42 "$root/scripts/drive" )"
# A CI runner's checkout removes .scratch/ before the next look writes the note: the reason is kept outside it too.
mkdir -p "$us_d/run" && git -C "$us_d/run" init -q && git -C "$us_d/run" remote add origin https://github.com/maya/rooftop-garden.git
us_home=$SIPNSHIP_HOME; export SIPNSHIP_HOME="$us_d/home"
( cd "$us_d/run" && unstarted_why_keep "the last look was stopped | before it finished" && rm -rf .scratch )
eq "a fresh checkout still says why the last look sent nobody" "the last look was stopped / before it finished" "$(cd "$us_d/run" && unstarted_why_read)"
eq "a reason dropped is said no more" "" "$(cd "$us_d/run" && unstarted_why_keep "" && unstarted_why_read)"
export SIPNSHIP_HOME=$us_home
rm -rf "$us_d"

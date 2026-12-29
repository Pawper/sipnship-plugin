section 'an approval reads the round in one go, finishes past its limit once read, and a cut publish is made (drive, #6785)'
# Maya's rooftop-garden app. A round of issues #7, #8 and #9 landed as change #61; #214 is proposed next.
ar_d=$(mktemp -d); mkdir -p "$ar_d/bin" "$ar_d/proj"
cat > "$ar_d/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" | tr '\n' ' ' >> "$AR_DIR/log"; echo >> "$AR_DIR/log"
case "$*" in
  "auth status") exit 0 ;;
  *graphql*timelineItems*) : > "$AR_DIR/late"; printf '7\topen\tready\tno\t0\n8\tclosed\t-\tno\t0\n9\topen\tready\tyes\t0\n' ;;
  *graphql*comments*) printf '41\t\n41\tNothing was built here: nothing left to build.\n42\t\n42\tLooks good to me.\n' ;;
  *issues/7/comments*gsub*) echo "Left: nothing | areas: none" ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t2\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) cat "$AR_DIR/comments" ;;
esac
exit 0
FAKE
# The clock: a thousand seconds pass while the round is settled.
printf '#!/bin/sh\nif [ "$*" = +%%s ] && [ -f "$AR_DIR/late" ]; then echo $(( $(%s +%%s) + 1000 )); else exec %s "$@"; fi\n' "$(command -v date)" "$(command -v date)" > "$ar_d/bin/date"
chmod +x "$ar_d/bin/gh" "$ar_d/bin/date"
printf '2026-12-06T22:00:00Z\tsipnship[bot]\t<!-- sipnship-proposal {"status":"started","units":[{"issues":[7,8,9],"areas":["beds"],"pr":61}],"held":[]} -->\n' > "$ar_d/comments"
printf '2026-12-06T23:00:00Z\tsipnship[bot]\tProposed next round.\\n\\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[214],"areas":["paths"],"listed":true}],"held":[]} -->\n' >> "$ar_d/comments"
ar_out=$( cd "$ar_d/proj" && AR_DIR="$ar_d" WORKTREE_ACCESS_CHECK= COMMANDS_ACCESS_CHECK=off PATH="$ar_d/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null )
eq "past its limit with the round read, the approved unit still starts" "1" "$(printf '%s\n' "$ar_out" | grep -c '^dispatch 214')"
eq "the round's issues are read in one call, none one by one unless it needs writing" "1 0 0" "$(grep -c 'graphql.*timelineItems' "$ar_d/log") $(grep -c 'issues/[89][^0-9]' "$ar_d/log") $(grep -c 'issues/7/events' "$ar_d/log")"
eq "a closed or already noted issue is kept for the next look" "8 9" "$(sed 1d "$ar_d/proj/.scratch/drive/settle-final.txt" | tr '\n' ' ' | sed 's/ $//')"
eq "an unnoted issue the read says is open is still settled" "1" "$(grep -c 'PATCH.*issues/7 .*state=closed' "$ar_d/log")"
eq "before the reading is done the limit still ends the check, naming the step" "nothing: 1" "$( cd "$ar_d/proj" && . "$root/scripts/drive/approval-time-lib.sh" && ap_t0=0 && ap_stage 'running work read' | awk '{ print $1, gsub(/"running work read"/, "") }' )"
# The notes of the issues to start are read in one call.
rm -f "$ar_d/log" "$ar_d/late"
ar_left=$( cd "$ar_d/proj" && AR_DIR="$ar_d" PATH="$ar_d/bin:$PATH" sh -c '. "$0/scripts/drive/left-lib.sh"; . "$0/scripts/drive/bundle-lib.sh"; . "$0/scripts/drive/guess-lib.sh"; . "$0/scripts/drive/open-change-lib.sh"; approval_left_out "$1"' "$root" "dispatch 41
dispatch 42" 2>/dev/null )
eq "two issues' notes are read together and the finished one is held" "1 0 1 1" "$(grep -c 'graphql' "$ar_d/log") $(grep -c 'issues/4[12]/comments' "$ar_d/log") $(printf '%s\n' "$ar_left" | grep -c '^held: issue #41') $(printf '%s\n' "$ar_left" | grep -c '^dispatch 42')"
# A publish cut for time is made again, and the plan says what the publisher said.
printf 'echo "Published to issue 99"\n' > "$ar_d/pub.sh"
printf 'proposal for Friday\nnot published: the publish did not finish in 43 seconds the look had left, so this round was not published\n' > "$ar_d/plan.txt"
( cd "$ar_d/proj" && . "$root/scripts/drive/look-steps-lib.sh" && WAKE_PUBLISH="$ar_d/pub.sh" plan_publish_again "$ar_d/plan.txt" "$root/scripts/drive" )
eq "a publish cut for time is made in the same look" "published: Published to issue 99" "$(sed -n 2p "$ar_d/plan.txt")"
rm -rf "$ar_d"

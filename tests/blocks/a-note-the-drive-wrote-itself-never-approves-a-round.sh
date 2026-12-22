section 'a note the drive wrote itself never approves a round'
# Maya's rooftop-garden project, Auto Drive off. The drive issue is #99; the app's account is "sipnship[bot]", the person is "maya".
# The proposal and every note below are stand-ins: nothing here reads or writes a real drive issue.
an_dir=$(mktemp -d); mkdir -p "$an_dir/bin"
cat > "$an_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive\t6\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) cat "$AN_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$an_dir/bin/gh"
# Comment AT BY BODY, the body with its line breaks written as \n the way the reader gets them.
an_c() { printf '%s\t%s\t%s\n' "$1" "$2" "$3"; }
an_prop() { an_c 2026-12-06T23:00:00Z 'sipnship[bot]' 'Proposal for Sunday\n1. dispatch 214 Watering schedule skips the first bed\n2. dispatch 223 Seed packets\nstop: proposal ready for approval'; }
an_run() { { an_prop; cat; } > "$an_dir/comments"; ( cd "$an_dir" && AN_DIR="$an_dir" PRESS_MINUTES=999999999 PATH="$an_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1 ); }
an_none="nothing: the latest proposal on issue 99 has no reply yet"
an_both="dispatch 214 Watering schedule skips the first bed
dispatch 223 Seed packets"

eq "the repeat note with a count of 1 approves no goal" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' '<!-- sipnship-wake-repeat {"key":"a1","count":1} -->\nThe same round was proposed 1 time with nothing started.' | an_run)"
eq "a claim approves no goal" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' 'Claim: 214-1796\nThe agent is on issue 1.' | an_run)"
eq "a claim's release approves no goal" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' 'Claim released: 214-1796\nThe agent is done with this issue.\n\n<sub>Written by the drive, posted by SipNShip.</sub>' | an_run)"
eq "a summary with the app's closing line approves no goal, whatever it says first" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' 'This tick looked at 2 goals and started 1.\n\n<sub>Written by an agent, posted by SipNShip.</sub>' | an_run)"
eq "a Done this tick line approves no goal" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' 'Done this tick: 2 goals read, 1 started.' | an_run)"
eq "a note posted with the builder's own sign-in, because the service could not be reached, approves no goal" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' 'An earlier note was posted with your own sign-in, because the service could not be reached.\nIt said 2 goals.' | an_run)"
eq "a proposal the app published again approves no goal" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' '<!-- sipnship-proposal {"status":"proposed","issues":[214]} -->\nProposal 2' | an_run)"
eq "the record that a press was heard and not taken approves no goal" "$an_none" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' '<!-- sipnship-wake-passed {"at":1} -->' | an_run)"
eq "prose that holds a number approves nothing, a person's or not" "nothing: maya replied \"I think 2 sounds fine\" and approved no goal" "$(an_c 2026-12-06T23:03:00Z maya 'I think 2 sounds fine' | an_run)"

eq "a person's all approves the proposal" "$an_both
approved by maya" "$(an_c 2026-12-06T23:03:00Z maya 'all' | an_run)"
eq "a person's list of numbers approves those goals" "dispatch 223 Seed packets
approved by maya" "$(an_c 2026-12-06T23:03:00Z maya '2' | an_run)"
eq "a person's all but approves the rest" "dispatch 214 Watering schedule skips the first bed
approved by maya" "$(an_c 2026-12-06T23:03:00Z maya 'All but 2' | an_run)"
eq "a person who quotes the repeat note with their own yes on top approves, once" "$an_both
approved by maya" "$(an_c 2026-12-06T23:03:00Z maya 'all\n\n> <!-- sipnship-wake-repeat {"key":"a1","count":0} -->\n> The same round was proposed 0 times.' | an_run)"
eq "a person who quotes a note with a number in it and says none approves nothing" "nothing: maya replied \"none\" and approved no goal" "$(an_c 2026-12-06T23:03:00Z maya 'none\n\n> Done this tick: 1 goal read.' | an_run)"
eq "a note the app posts after a person's reply never replaces it" "dispatch 223 Seed packets
approved by maya" "$({ an_c 2026-12-06T23:03:00Z maya '2'; an_c 2026-12-06T23:05:00Z 'sipnship[bot]' '<!-- sipnship-wake-repeat {"key":"a1","count":1} -->'; } | an_run)"
eq "a reply is used once: a newer proposal waits for its own reply" "$an_none" "$({ an_c 2026-12-06T23:03:00Z maya 'all'; an_c 2026-12-06T23:10:00Z 'sipnship[bot]' 'Proposal for Monday\n1. dispatch 301 Trellis\nstop: proposal ready for approval'; } | an_run)"
eq "Start this round pressed in the app still approves the proposal whole" "$an_both
approved by maya, with Start this round" "$(an_c 2026-12-06T23:03:00Z 'sipnship[bot]' 'Queue request: start-round by maya' | an_run)"

# A person writes naturally: a short lead-in and ending around one of the forms still approve (the pipe splits the reply from what it approves).
an_seed="dispatch 223 Seed packets
approved by maya"
an_first="dispatch 214 Watering schedule skips the first bed
approved by maya"
an_all="$an_both
approved by maya"
an_reply() { an_c 2026-12-06T23:03:00Z maya "$1" | an_run; }
for an_case in 'yes, 1 and 2|all' 'approve 1, 2|all' 'approved 1 2|all' 'ok all|all' 'okay, all|all' '1 and 2 please|all' 'start 2|seed' 'go ahead with 2|seed' 'go: 1|first' '#1 #2|all' '1, 2 thanks.|all' 'Yes all!|all' 'ok all but 2|first' 'yes, all but 1 please|seed' 'start all thank you|all'; do
  an_text=${an_case%|*}; an_want=${an_case##*|}
  case "$an_want" in all) an_exp=$an_all ;; seed) an_exp=$an_seed ;; first) an_exp=$an_first ;; esac
  eq "the reply \"$an_text\" approves what it names" "$an_exp" "$(an_reply "$an_text")"
done
for an_text in 'yes' 'approve' 'go ahead' 'ok' 'sounds good' 'all good' 'I think 2 sounds fine but what about the cost?' 'what about 1 and 2?' 'start 2 when the tomatoes are in'; do
  eq "the reply \"$an_text\" approves nothing" "nothing: maya replied \"$an_text\" and approved no goal" "$(an_reply "$an_text")"
done
eq "ok none is none" "nothing: maya replied \"ok none\" and approved no goal" "$(an_reply 'ok none')"

# What a person sees when a reply started nothing: one plain note on the drive issue, once for that reply, and never for none or a reply that worked.
an_posts="$an_dir/posts"
cat > "$an_dir/post.sh" <<'POST'
#!/bin/sh
printf '%s\t%s\n' "$1" "$(printf '%s' "$2" | sed -n 1p)" >> "$AN_DIR/posts"
printf '%s\n' "$2" | sed 1d > "$AN_DIR/post-text"
POST
# an_answer REPLY [existing comments from the app]: runs the approval, then the answer, as the wake does, in the stand-in folder.
an_answer() {
  : > "$an_posts"
  { an_c 2026-12-06T23:03:00Z maya "$1"; [ -z "${2:-}" ] || an_c 2026-12-06T23:04:00Z 'sipnship[bot]' "$2"; } | { an_prop; cat; } > "$an_dir/comments"
  ( cd "$an_dir" && AN_DIR="$an_dir" PATH="$an_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" > out.txt 2>&1; AN_DIR="$an_dir" REPLY_ANSWER_POST="sh $an_dir/post.sh" sh "$root/scripts/drive/reply-answer.sh" "$(cat out.txt)" )
  cat "$an_posts"
}
eq "a reply that is prose gets one plain note back, marked with its own time" "99	<!-- sipnship-reply-answered {\"at\":\"2026-12-06T23:03:00Z\"} -->" "$(an_answer 'sounds good')"
eq "the note says nothing was started and how to reply" "Nothing was started from your reply, because it did not say which goals to start. Reply to the proposal with \`all\`, \`none\`, the numbers of the goals you want such as \`1, 3\`, or \`all but 2\` (the numbers are the ones in the proposal), or press Start this round in the app." "$(cat "$an_dir/post-text")"
eq "a reply that named a goal that is not in the proposal is answered too" "99	<!-- sipnship-reply-answered {\"at\":\"2026-12-06T23:03:00Z\"} -->" "$(an_answer '9')"
eq "the same reply is answered once: with the note already there, nothing more is posted" "" "$(an_answer 'sounds good' '<!-- sipnship-reply-answered {"at":"2026-12-06T23:03:00Z"} -->\nNothing was started from your reply.')"
eq "a reply of none is not answered" "" "$(an_answer 'none')"
eq "a reply of ok none is not answered" "" "$(an_answer 'ok none')"
eq "a reply that approved goals is not answered" "" "$(an_answer 'yes, 1 and 2')"
eq "the wake runs the answer after the approval, on the drive issue" "1" "$(grep -c 'reply-answer.sh' "$root/scripts/drive/wake-check.sh")"
# #5034: a look that finds no open drive issue says so plainly and approves nothing from an older proposal.
. "$root/scripts/drive/auto-lib.sh"
dc_plan=$(printf 'sized: 4 units\n%s\nnot published: no open issue is labeled drive\n' "$(auto_line none)")
eq "a plan with no open drive issue says the drive issue is closed and nothing is started" "nothing: the drive issue is closed (no open issue is labeled drive), so no round could be published and no goal from an older proposal is started; reopen the drive issue, or file one labeled drive, and the next look goes on" "$(drive_closed_say "$dc_plan")"
eq "a failed lookup is not read as a closed drive issue" "" "$(drive_closed_say "$(auto_line failed)")"
eq "an open drive issue is not either" "" "$(drive_closed_say "$(auto_line 'on 99')")"
eq "the wake replaces the approval with that line, so no dispatch from a stale proposal starts" "1" "$(grep -c '\[ -z "\$wc_closed" \] || out=\$wc_closed' "$root/scripts/drive/wake-check.sh")"

section 'drive reads Auto Drive'
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/auto-lib.sh"
eq "the drive issue with drive:auto is on" "on 99" "$(auto_drive_state "$(printf '99\tdrive,drive:auto')")"
eq "the drive issue without it is off" "off 99" "$(auto_drive_state "$(printf '99\tdrive,state:ready')")"
eq "a label that only starts the same is not it" "off 99" "$(auto_drive_state "$(printf '99\tdrive,drive:automatic')")"
eq "no drive issue is none" "none" "$(auto_drive_state "")"
eq "the plan says what on means" "auto drive: on (issue 99); approval is standing, so pursue the proposal once the current round has landed" "$(auto_line 'on 99')"
eq "the plan says what off means" "auto drive: off (issue 99); post the proposal on the drive issue and wait for a reply" "$(auto_line 'off 99')"
# #3128: if two issues ever carry the drive label at once, the service itself keeps the older
# (one drive issue at a time); this reads the same one it does, oldest first, never whichever
# happened to be labeled last.
eq "the drive issue is read oldest first, so a script never picks a newer accidental extra over the one the service keeps" "1 1" "$(printf '%s' "$AUTO_DRIVE_QUERY" | grep -c 'sort=created') $(printf '%s' "$AUTO_DRIVE_QUERY" | grep -c 'direction=asc')"
ad_dir=$(mktemp -d)
mkdir -p "$ad_dir/bin"
# The fake gh: the drive issue (#99) with the labels AD_LABELS names, one
# proposal from the drive, a reply when AD_REPLY is set; every call logged.
cat > "$ad_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$AD_DIR/log"
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\t%s\n' "$AD_LABELS" ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*)
    printf '2026-10-31T07:40:00Z\tmaya-drive\tProposal for Friday\\n1. dispatch 214 Watering schedule skips the first bed\\n2. dispatch 223 Seed packets\\nstop: proposal ready for approval\n'
    [ -n "$AD_REPLY" ] && printf '2026-10-31T08:00:00Z\tmaya\t%s\n' "$AD_REPLY" ;;
esac
exit 0
FAKE
chmod +x "$ad_dir/bin/gh"
# Every run here is from the case's own folder, with the sample project's own
# area list, so what this project's list holds never changes an answer.
ad_areas() { mkdir -p "$1/.claude"; printf 'schedule src/schedule/\nqueue src/queue/\nseeds src/seeds/\ncompost src/compost/\n' > "$1/.claude/areas.txt"; }
ad_areas "$ad_dir"
ad_run() { : > "$ad_dir/log"; (cd "$ad_dir" && AD_DIR="$ad_dir" AD_LABELS="$1" AD_REPLY="$2" PRESS_MINUTES=999999999 PATH="$ad_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1); }
eq "label on: the proposal is approved whole with no reply, by Auto Drive" "dispatch 214 Watering schedule skips the first bed
dispatch 223 Seed packets
approved by Auto Drive" "$(ad_run 'drive,drive:auto' '')"
eq "label on reads the label with the one call that finds the drive issue" "1" "$(grep -c 'labels=drive' "$ad_dir/log")"
eq "label off and no reply: it waits, as before" "nothing: the latest proposal on issue 99 has no reply yet" "$(ad_run 'drive' '')"
eq "label off and a reply: the reply's picks" "dispatch 223 Seed packets
approved by maya" "$(ad_run 'drive' '2')"
eq "the skill names Auto Drive's label" "yes" "$(grep -q 'drive:auto' "$root/skills/project-drive/SKILL.md" && echo yes)"
eq "Start this round approves the whole proposal at once, Auto Drive off" "dispatch 214 Watering schedule skips the first bed
dispatch 223 Seed packets
approved by maya, with Start this round" "$(ad_run 'drive' 'Queue request: start-round by maya')"
# A drive issue whose rounds are published only for the dashboard (a
# coordinator acting as the drive): the comments come from a file.
sr_dir=$(mktemp -d)
mkdir -p "$sr_dir/bin"
cat > "$sr_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t3\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *labels=state:in-progress*) echo 214 ;;
  *matching-refs/heads/issue-*) echo refs/heads/issue-214-seed-packets ;;
  *issues/99/comments*) cat "$SR_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$sr_dir/bin/gh"
# The presses below are dated; how long a press stays good is its own block's case, so they never age here.
ad_areas "$sr_dir"
sr_run() { printf '%s' "$1" > "$sr_dir/comments"; (cd "$sr_dir" && SR_DIR="$sr_dir" PRESS_MINUTES=999999999 PATH="$sr_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1); }
sr_started='2026-11-04T01:30:00Z	maya-drive	Round started: 1 agent at work.\n\n- #214\n\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[214],"areas":["schedule"]}],"held":[]} -->
'
sr_proposed='2026-11-04T01:50:00Z	maya-drive	Proposed next round: 2 agents.\n\n- #226\n- #223, #240: both change the seed list\n\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[226],"areas":["queue"]},{"issues":[223,240],"whyTogether":"both change the seed list","areas":["seeds"]}],"held":[]} -->
'
sr_ask='2026-11-04T02:05:00Z	sipnship[bot]	Queue request: start-round by maya
'
eq "Start this round starts a round published only for the dashboard, even while one runs" "dispatch 226
dispatch 223 240
approved by maya, with Start this round" "$(sr_run "$sr_started$sr_proposed$sr_ask")"
sr_passed='2026-11-04T02:05:30Z	maya	Maya'"'"'s laptop, connected to this project, heard a press and did not start the round: it was left to the project'"'"'s own wake, which was already on it.\n\n<!-- sipnship-wake-passed {"by":"wake","why":"runner-wake-busy","machine":"Maya'"'"'s laptop"} -->
'
eq "a plugin wake's record that it left a press to the runner wake is no reply, so the press still starts the round (#3017)" "dispatch 226
dispatch 223 240
approved by maya, with Start this round" "$(sr_run "$sr_started$sr_proposed$sr_ask$sr_passed")"
sr_started_q=$(printf '%s' "$sr_started" | sed 's/"areas":\["schedule"\]/"areas":["queue"]/')
sr_started_s=$(printf '%s' "$sr_started" | sed 's/"areas":\["schedule"\]/"areas":["seeds"]/')
eq "a proposed unit that shares an area with no running unit joins the running round at once; one that shares the running unit's area waits for it alone (#2122)" "dispatch 223 240
held: 1 dispatch goal(s) wait for the running round (#214) to land
held: dispatch #226 waits for #214, since both are in the queue area
approved by Auto Drive" "$(sr_run "$sr_started_q
$sr_proposed")"
eq "both proposed units start in the running round when neither shares its area" "dispatch 226
dispatch 223 240
approved by Auto Drive" "$(sr_run "$sr_started$sr_proposed")"
eq "units that share the running unit's area both wait for it" "nothing: 2 dispatch goal(s) wait for the running round (#214) to land
nothing: dispatch #226 waits for #214, since both are in the queue area
nothing: dispatch #223, #240 waits for #214, since both are in the queue area" "$(sr_run "$sr_started_q
$(printf '%s' "$sr_proposed" | sed 's/"areas":\["seeds"\]/"areas":["queue"]/')")"
sr_go='2026-11-04T02:06:26Z	maya-drive	Round started: 2 agents at work.\n\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[226],"areas":["queue"]},{"issues":[223,240],"areas":["seeds"]}],"held":[]} -->
'
eq "once that round is published as started, the request does not start it again" "nothing: no proposal on issue 99 yet" "$(sr_run "$sr_started$sr_proposed$sr_ask$sr_go")"
sr_text='2026-11-04T01:40:00Z	maya-drive	Proposal for Tuesday\n1. merge 51\n2. dispatch 226 Land now and Land next\n3. dispatch 223 240 Seed list\nstop: proposal ready for approval
'
eq "a published round that repeats the numbered proposal keeps that proposal's numbers" "dispatch 223 240 Seed list
approved by maya" "$(printf '%s' "$sr_text$sr_proposed" > "$sr_dir/comments"; printf '2026-11-04T02:00:00Z\tmaya\t3\n' >> "$sr_dir/comments"; sed -i 's/drive,drive:auto/drive/' "$sr_dir/bin/gh"; cd "$sr_dir" && SR_DIR="$sr_dir" PATH="$sr_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1)"
# A press is about the work, not the proposal's comment (#2928): with Auto Drive off, the look the press wakes proposes the same work again, numbered and published, and still starts it.
sr_again_num='2026-11-04T02:06:00Z	maya-drive	Proposal for Tuesday\n1. dispatch 226: Land now and Land next\n2. dispatch 223 240: Seed list\nstop: proposal ready for approval
'
sr_again=$(printf '%s' "$sr_proposed" | sed 's/T01:50:00Z/T02:07:00Z/')
eq "the look a press wakes proposes the same work again and starts it in that look" "dispatch 226: Land now and Land next
dispatch 223 240: Seed list
approved by maya, with Start this round" "$(sr_run "$sr_proposed$sr_ask$sr_again_num$sr_again
")"
eq "a newer proposal holding none of the pressed work starts none of it, and says what was left out" "nothing: not started, because they were not in the round you pressed Start on (#251); press Start again to start them
nothing: left out of the round you pressed Start on (#226, #223, #240), which closed, were taken, are done or are no longer ready" "$(sr_run "$sr_proposed$sr_ask$(printf '%s' "$sr_again" | sed 's/\[{"issues":\[226\],"areas":\["queue"\]},{"issues":\[223,240\],"whyTogether":"both change the seed list","areas":\["seeds"\]}\]/[{"issues":[251],"areas":["compost"]}]/')
")"
eq "a plain reply does not carry over to a newer proposal" "nothing: the latest proposal on issue 99 has no reply yet" "$(sr_run "$sr_proposed$(printf '2026-11-04T02:05:00Z\tmaya\tall')
$sr_again_num")"
# Under Auto Drive the published next round restates the numbered proposal's dispatches (its lines name the issue with a colon); the drain stays approved.
sed -i 's/\(99.t\)drive\(.t3\)/\1drive,drive:auto\2/' "$sr_dir/bin/gh"
sr_drain='2026-11-04T03:00:00Z	maya-drive	Proposal for Tuesday\n\n1. drain 231: the running round'"'"'s change is green\n2. dispatch 226: Land now and Land next\n3. dispatch 223 240: Seed list\nstop: proposal ready for approval
'
sr_drain_go='2026-11-04T03:00:30Z	maya-drive	Round started: 1 agent at work.\n\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[214],"areas":["schedule"]}],"held":[]} -->
'
eq "Auto Drive keeps the numbered proposal's drain when the published round only restates its dispatches" "drain 231: the running round's change is green
nothing" "$(sr_run "$sr_drain$sr_drain_go$sr_proposed" | sed -n '1p;$p' | sed 's/^nothing: .*/nothing/;s/^approved by .*/nothing/')"
# The round published after the numbered proposal names other dispatches (bundled differently): the drain and the fix still go ahead, the dispatches wait.
sr_two='2026-11-04T03:00:00Z	maya-drive	Proposal for Tuesday\n\n1. drain 231: the running round'"'"'s change is green\n2. fix-pr 232: its check is red\n3. dispatch 226: Land now\n4. dispatch 223: Seed list\nstop: proposal ready for approval
'
sr_two_round='2026-11-04T03:00:20Z	maya-drive	Proposed next round: 1 agent.\n\n- #226, #223, #241\n\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[226,223,241],"whyTogether":"one list","areas":["seeds"]}],"held":[]} -->
'
eq "a numbered proposal keeps its drain and fix when a round with other dispatches is published after it" "drain 231: the running round's change is green
fix-pr 232: its check is red
held: 1 dispatch goal(s) wait for the running round (#214) to land
held: dispatch #226, #223, #241 waits for #214, since both are in the seeds area
approved by Auto Drive" "$(sr_run "$sr_started_s
$sr_two$sr_two_round")"
eq "the same, with no round running, adds the round's dispatches to the drain and the fix" "drain 231: the running round's change is green
fix-pr 232: its check is red
dispatch 226 223 241
approved by Auto Drive" "$(sed -i 's/echo 214/true/' "$sr_dir/bin/gh"; sr_run "$sr_two$sr_two_round")"
sed -i 's/\*labels=state:in-progress\*) true/*labels=state:in-progress*) echo 214/' "$sr_dir/bin/gh"

eq "Auto Drive on with a round running: the dispatches wait" "nothing: 1 dispatch goal(s) wait for the running round (#214) to land" "$(cat > "$ad_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t2\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *labels=state:in-progress*) echo 214 ;;
  *matching-refs/heads/issue-*) echo refs/heads/issue-214-seed-packets ;;
  *issues/99/comments*)
    printf '2026-10-31T07:30:00Z\tmaya-drive\tRound started.\\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[214],"areas":[]}],"held":[]} -->\n'
    printf '2026-10-31T07:40:00Z\tmaya-drive\tProposal for Friday\\n1. dispatch 223 Seed packets\\nstop: proposal ready for approval\n' ;;
esac
exit 0
FAKE
ad_run 'unused' '')"
eq "the same started round published again after a proposal naming its issue spends no proposal" "dispatch 214 Seed packets
approved by Auto Drive" "$(cat > "$ad_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t3\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *labels=state:in-progress*) ;;
  *issues/99/comments*)
    printf '2026-10-31T07:30:00Z\tmaya-drive\tRound started.\\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[214],"areas":[]}],"held":[]} -->\n'
    printf '2026-10-31T07:40:00Z\tmaya-drive\tProposal for Friday\\n1. dispatch 214 Seed packets\\nstop: proposal ready for approval\n'
    printf '2026-10-31T07:50:00Z\tmaya-drive\tRound started.\\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[214],"areas":[],"pr":531}],"held":[]} -->\n' ;;
esac
exit 0
FAKE
ad_run 'unused' '')"
# #3312: a reply that named at least one goal, but every one of them was already recorded done in an
# earlier look, says that plainly: the stall line names the check that held it, not only the reply. A
# fixture of its own, since the shared $ad_dir/bin/gh above has since been rewritten by later tests.
dn_dir=$(mktemp -d); mkdir -p "$dn_dir/.scratch/drive" "$dn_dir/bin"
cat > "$dn_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*)
    printf '2026-10-31T07:40:00Z\tmaya-drive\tProposal for Friday\\n1. dispatch 214 Watering schedule skips the first bed\\n2. dispatch 223 Seed packets\\nstop: proposal ready for approval\n' ;;
esac
exit 0
FAKE
chmod +x "$dn_dir/bin/gh"
ad_areas "$dn_dir"
dn_run() { PATH="$dn_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1; }
printf 'dispatch 214 Watering schedule skips the first bed\ndispatch 223 Seed packets\n' > "$dn_dir/.scratch/drive/done.tsv"
eq "every goal the reply named was already recorded done: the check that held it is named, not only the reply" "nothing: Auto Drive replied \"all\" and approved no goal; held: every goal it named was already recorded done in an earlier look, so none is derived again" "$(cd "$dn_dir" && dn_run)"
rm -f "$dn_dir/.scratch/drive/done.tsv"
eq "with nothing recorded done the same proposal is approved as usual" "dispatch 214 Watering schedule skips the first bed
dispatch 223 Seed packets
approved by Auto Drive" "$(cd "$dn_dir" && dn_run)"

# #5162: with Auto Drive on, the dispatches are exactly the units of the latest published proposed round, never an older proposal's.
sr_old='2026-11-04T01:20:00Z	maya-drive	Proposed next round: 1 agent.\n\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[214,223,226,240],"areas":["seeds"]}],"held":[]} -->
'
sr_new='2026-11-04T01:50:00Z	maya-drive	Proposed next round: 2 agents.\n\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[301],"areas":["queue"]},{"issues":[302,303],"areas":["schedule"]}],"held":[{"issues":[214],"why":"Waits for the seed list"}]} -->
'
sr_none='2026-11-04T01:50:00Z	maya-drive	Proposed next round: nothing to start.\n\n<!-- sipnship-proposal {"status":"proposed","units":[],"held":[{"issues":[214],"why":"Waits for the seed list"}]} -->
'
eq "a newer published round replaces the older one's dispatches whole" "dispatch 301
dispatch 302 303
approved by Auto Drive" "$(sr_run "$sr_old$sr_new")"
eq "a newer published round with every unit held leaves no older dispatch approved" "nothing: every ready issue is waiting on something (1 held), so there is no goal to start" "$(sr_run "$sr_old$sr_none")"

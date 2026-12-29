section 'the drive leaves done work alone and approves every goal'
. "$root/scripts/drive/left-lib.sh"
. "$root/scripts/drive/plan-holds-lib.sh"
. "$root/scripts/drive/auto-lib.sh"
. "$root/scripts/drive/areas-lib.sh"
. "$root/scripts/drive/area-plan-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"
. "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/fit-lib.sh"
. "$root/scripts/drive/clash-lib.sh"
ld_t=$(printf '\t')
# A note saying nothing is left (#5332).
eq "a note saying nothing is left is read so" "yes no no" "$(left_is_nothing "$(left_comments_say 'Left: nothing | areas: none')") $(left_is_nothing "$(left_comments_say 'Left: nothing but the watering table | areas: water')") $(left_is_nothing "$(left_comments_say 'Watering is done.')")"
ld_facts="issue${ld_t}7${ld_t}Timer${ld_t}state:ready${ld_t}x
issue${ld_t}8${ld_t}Beds${ld_t}state:ready${ld_t}x"
ld_why="Its last note says nothing is left to build, so nothing is started; close it, or write a note saying what is left"
eq "an issue whose newest note says nothing is left is held with that reason; a later piece frees it" "hold${ld_t}7${ld_t}Timer${ld_t}$ld_why" "$(sighting_holds "$ld_facts" "7${ld_t}done${ld_t}
8${ld_t}done${ld_t}
8${ld_t}more${ld_t}")"
# The plan's other goals under Auto Drive (#5469).
ld_dir=$(mktemp -d); mkdir -p "$ld_dir/bin" "$ld_dir/work/.claude"
printf 'water src/water/\nbeds src/beds/\n' > "$ld_dir/work/.claude/areas.txt"
(cd "$ld_dir/work" && plan_goals_keep "$(printf 'fix-main 12%sThe beds test is red\nmerge-main 41%sBeds\ndrain 42 43\ndispatch 7%sTimer\nhold 8%sBeds%sLater\nnote: a line\nstop: proposal ready' "$ld_t" "$ld_t" "$ld_t" "$ld_t" "$ld_t")")
eq "the plan keeps the goals that are not starts" "fix-main 12${ld_t}The beds test is red
merge-main 41${ld_t}Beds
drain 42 43" "$(cat "$ld_dir/work/.scratch/drive/plan-goals.txt")"
cat > "$ld_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\t%s\t2\n' "$(cat "$LD_DIR/labels")" ;;
  "api user --jq .login") echo maya-drive ;;
  *labels=state:in-progress*) echo 3 ;;
  *matching-refs/heads/issue-*) echo refs/heads/issue-3-timer ;;
  *issues/99/comments*) cat "$LD_DIR/comments" ;;
  *"issues/7 "*) cat "$LD_DIR/title" ;;
esac
exit 0
FAKE
chmod +x "$ld_dir/bin/gh"
ld_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
ld_round() { # STATUS ISSUE AREA
  printf '%s\tmaya-drive\t<!-- sipnship-proposal {"status":"%s","units":[{"issues":[%s],"areas":["%s"]}],"held":[]} -->\n' "$ld_now" "$1" "$2" "$3"
}
ld_run() { (cd "$ld_dir/work" && LD_DIR="$ld_dir" WORKTREE_ACCESS_CHECK=off COMMANDS_ACCESS_CHECK=off PATH="$ld_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null); }
echo drive,drive:auto > "$ld_dir/labels"; echo 'Timer drifts' > "$ld_dir/title"
ld_round proposed 7 beds > "$ld_dir/comments"
eq "a drive issue whose only proposal is a published round: the plan's other goals are approved with the start" "fix-main 12${ld_t}The beds test is red
merge-main 41${ld_t}Beds
drain 42 43
dispatch 7
approved by Auto Drive" "$(ld_run)"
: > "$ld_dir/comments"; echo x >> "$ld_dir/comments"
eq "with no round at all they are still approved" "1" "$(ld_run | grep -c '^merge-main 41')"
ld_round proposed 7 beds > "$ld_dir/comments"; echo drive > "$ld_dir/labels"
eq "with Auto Drive off they wait for a reply" "nothing: the latest proposal on issue 99 has no reply yet" "$(ld_run)"
# A check past its own limit ends with the step it was in and the seconds, never silently (#5840).
echo drive,drive:auto > "$ld_dir/labels"; ld_round proposed 7 beds > "$ld_dir/comments"
eq "an approval past its limit says which step ran out and how long it had taken" "1" "$( (export APPROVAL_SECONDS=0; ld_run) | grep -c '^nothing: the approval check ran out of time after [0-9]*s, in the step "comments read" (its limit is 0s); the proposal stays approved')"
eq "and one inside its limit is as before, each step timed on stderr" "1 1" "$(ld_run | grep -c '^dispatch 7') $( (cd "$ld_dir/work" && LD_DIR="$ld_dir" WORKTREE_ACCESS_CHECK=off COMMANDS_ACCESS_CHECK=off APPROVAL_SHOW=1 PATH="$ld_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1 >/dev/null) | grep -c '^approval: step goals read, ')"
echo drive > "$ld_dir/labels"
# An approved unit an earlier look proposed is carried into a newer look's proposal, unless that one holds it back and says so (#5840).
printf 'water src/water/\nbeds src/beds/\n' > "$ld_dir/work/.claude/areas.txt"
echo drive,drive:auto > "$ld_dir/labels"
{ ld_round proposed 7 water; ld_round proposed 8 beds; } > "$ld_dir/comments"
eq "a newer look that drops a unit without a reason still weighs the unit an earlier look proposed (here held, its files unknown)" "1 1" "$(ld_run | grep -c '^held: 1 dispatch goal') $(ld_run | grep -c '^dispatch 8')"
{ ld_round proposed 7 water; printf '%s\tmaya-drive\t<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[8],"areas":["beds"]}],"held":[{"issues":[7],"why":"waits for the water pump"}]} -->\n' "$ld_now"; } > "$ld_dir/comments"
eq "and one the newer look holds back with a stated reason is not carried" "0 1" "$(ld_run | grep -c '^held: 1 dispatch goal') $(ld_run | grep -c '^dispatch 8')"
{ ld_round proposed 7 water; ld_round started 7 water; ld_round proposed 8 beds; } > "$ld_dir/comments"
eq "and one a started round took is not carried" "0" "$(ld_run | grep -c '^dispatch 7')"
echo drive > "$ld_dir/labels"
# A start the builder pressed, and a goal that went first, are held where publishing would refuse them (#5443).
rm -f "$ld_dir/work/.scratch/drive/plan-goals.txt"
{ ld_round started 3 water; ld_round proposed 7 water; printf '%s\tsipnship[bot]\tQueue request: start-round by maya\n' "$ld_now"; } > "$ld_dir/comments"
eq "a pressed start publishing would refuse is held before anything is claimed" "1" "$(ld_run | grep -c '^nothing: dispatch #7 would be refused when the round is published')"
echo 'The timer test is red on main' > "$ld_dir/title"
eq "a pressed fix for main goes ahead, as publishing accepts it" "dispatch 7
approved by maya, with Start this round" "$(ld_run)"
ld_first="dispatch 7${ld_t}Timer${ld_t}First: it unblocks your reviews"
echo 'Timer drifts' > "$ld_dir/title"
ld_fit() { (PATH="$ld_dir/bin:$PATH"; LD_DIR=$ld_dir; export LD_DIR; here="$root/scripts/drive"; approve_fit "$ld_first" "water src/water/" "" "7${ld_t}water${ld_t}" "" "3${ld_t}water" ""); }
eq "a goal that went first is held where publishing would refuse it" "1" "$(ld_fit | grep -c '^held: dispatch #7 would be refused')"
# Publishing itself accepts a fix for main beside the running unit.
ld_publish() { printf 'status: proposed\nunit: 7 | areas: water\n' > "$ld_dir/work/round.txt"; ld_round started 3 water > "$ld_dir/comments"; (cd "$ld_dir/work" && LD_DIR="$ld_dir" PATH="$ld_dir/bin:$PATH" sh "$root/scripts/drive/publish-round.sh" --issue 99 --dry-run round.txt 2>&1); }
eq "publishing refuses a feature in a running unit's area" "1" "$(ld_publish | grep -c '^The round was not published')"
echo 'The timer test is red on main' > "$ld_dir/title"
eq "and accepts a fix for a failure on main there" "1" "$(ld_publish | grep -c '^Proposed next round: 1 agent')"
# Main is fetched once a look (#5378).
. "$root/scripts/drive/release-lib.sh"
eq "a ref already fetched is used as it is" "origin/main" "$(RELEASE_REF=origin/main release_ref)"
rm -rf "$ld_dir"
# A round that ends on such a note closes the issue, and files nothing as left.
ls_dir=$(mktemp -d); mkdir -p "$ls_dir/bin" "$ls_dir/proj"
printf '#!/bin/sh\necho "$*" >> "$LS_LOG"\ncase "$*" in\n  *issues/7/events*) echo 0 ;;\n  *issues/7/comments*Settled:*) echo 0 ;;\n  *issues/7/comments*gsub*) echo "Left: nothing | areas: none" ;;\n  *"issues/7 "*select*) printf "7\\tready\\n" ;;\nesac\nexit 0\n' > "$ls_dir/bin/gh"; chmod +x "$ls_dir/bin/gh"
printf '2026-11-21T08:00:00Z\tmaya-drive\t<!-- sipnship-proposal {"status":"started","units":[{"issues":[7],"areas":[],"pr":61}],"held":[]} -->\n' > "$ls_dir/comments"; : > "$ls_dir/open"
(cd "$ls_dir/proj" && LS_LOG="$ls_dir/log" PATH="$ls_dir/bin:$PATH" sh "$root/scripts/drive/settle-round.sh" "$ls_dir/comments" "$ls_dir/open" > "$ls_dir/out" 2>&1)
eq "settling a round closes an issue whose note says nothing is left" "1" "$(grep -c 'PATCH.*issues/7 .*state=closed' "$ls_dir/log")"
# An issue found closed is remembered for the round, so the next look does not ask about it again (#6262).
printf '#!/bin/sh\necho "$*" >> "$LS_LOG"\nexit 0\n' > "$ls_dir/bin/gh"; rm -f "$ls_dir/log"
(cd "$ls_dir/proj" && LS_LOG="$ls_dir/log" PATH="$ls_dir/bin:$PATH" sh "$root/scripts/drive/settle-round.sh" "$ls_dir/comments" "$ls_dir/open" >/dev/null 2>&1)
(cd "$ls_dir/proj" && LS_LOG="$ls_dir/log" PATH="$ls_dir/bin:$PATH" sh "$root/scripts/drive/settle-round.sh" "$ls_dir/comments" "$ls_dir/open" >/dev/null 2>&1)
eq "a closed issue is asked about once in a round" "1" "$(grep -c 'issues/7' "$ls_dir/log")"
rm -rf "$ls_dir"

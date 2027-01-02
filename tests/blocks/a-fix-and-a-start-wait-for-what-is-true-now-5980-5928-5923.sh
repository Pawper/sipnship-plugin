section 'a fix and a start wait for what is true now (drive, #5980, #5928, #5923)'
. "$root/scripts/drive/round-state-lib.sh"
. "$root/scripts/drive/fix-head-lib.sh"
. "$root/scripts/drive/running-files-lib.sh"
. "$root/scripts/drive/short-looks-lib.sh"
ww=$(printf '\t')
ww_old=1111111aaaaaaa; ww_new=2222222bbbbbbb
ww_dir=$(mktemp -d); mkdir -p "$ww_dir/bin" "$ww_dir/work/.claude"
# The head of change 40 and its checks are read from files, so a push can land between two reads.
cat > "$ww_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *pulls/40\ *) cat "$WW_DIR/head" ;;
  *check-runs*) cat "$WW_DIR/checks" ;;
  *commits/*/status*) cat "$WW_DIR/status" ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t2\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *labels=state:in-progress*) echo 3 ;;
  *matching-refs*) echo refs/heads/issue-3 ;;
  *compare/main...issue-3*) echo src/water/timer.ts ;;
  *pulls?state=open*) ;;
  *issues/99/comments*) cat "$WW_DIR/comments" ;;
  *"issues/7 "*) echo 'Touches: src/water/timer.ts' ;;
esac
exit 0
FAKE
chmod +x "$ww_dir/bin/gh"
ww_goal="fix-pr 40${ww}Water the beds on a timer${ww}red on commit 1111111"
ww_fix() { echo "$1" > "$ww_dir/head"; echo "$2" > "$ww_dir/checks"; echo "${4:-success}" > "$ww_dir/status"; WW_DIR="$ww_dir" PATH="$ww_dir/bin:$PATH" drop_moved_fixes "$3" busy; }
eq "a fix for the commit that is the head now is proposed" "$ww_goal" "$(ww_fix $ww_old red "$ww_goal")"
eq "a push that landed between the two reads, its checks still running, reads as busy" "busy 40${ww}Water the beds on a timer${ww}its newest commit is still waiting on its checks" "$(ww_fix $ww_new pending "$ww_goal")"
eq "a newer commit that is not red is not given the older commit's fix" "1" "$(ww_fix $ww_new green "$ww_goal" | grep -c '^busy 40.*has a newer commit')"
eq "a head that cannot be read gets no fix on an older answer" "1" "$(ww_fix '' red "$ww_goal" | grep -c '^busy 40.*could not be read')"
eq "a red from a commit status, outside the jobs, keeps its fix" "$ww_goal" "$(ww_fix $ww_new green "$ww_goal" failure)"
eq "a change said to be red with nobody on it, now green, is left" "1" "$(ww_fix $ww_new green "fix-pr 40${ww}Beds${ww}First: 2 ready issues wait on it, and it is red with nobody on it" | grep -c 'no longer red')"
eq "the approval holds it in its own words, and other goals pass" "drain 41
held: fix-pr #40 waits: its newest commit is still waiting on its checks" "$(echo $ww_new > "$ww_dir/head"; echo pending > "$ww_dir/checks"; WW_DIR="$ww_dir" PATH="$ww_dir/bin:$PATH" drop_moved_fixes "$(printf 'drain 41\n%s\n' "$ww_goal")" held)"
eq "the plan and the approval both ask" "1 1" "$(grep -c 'drop_moved_fixes .* busy)' "$root/scripts/drive/plan.sh") $(grep -c 'drop_moved_fixes "$approved" held' "$root/scripts/drive/approval.sh")"
# A unit with no pull request yet keeps its files (#5928).
printf 'water src/water/\nbeds src/beds/\n' > "$ww_dir/work/.claude/areas.txt"
ww_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
{ printf '%s\tmaya-drive\t<!-- sipnship-proposal {"status":"started","units":[{"issues":[3],"areas":["beds"]}],"held":[]} -->\n' "$ww_now"
  printf '%s\tmaya-drive\t<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[7],"areas":["water"],"listed":true}],"looked":"%s","held":[]} -->\n' "$ww_now" "$ww_now"; } > "$ww_dir/comments"
eq "a ready issue naming a file that running work with no pull request is changing is held" "nothing: dispatch #7 waits for a change that has not landed yet (work in progress with no pull request yet, #3, shares src/water/timer.ts)" "$(cd "$ww_dir/work" && WW_DIR="$ww_dir" WORKTREE_ACCESS_CHECK=off COMMANDS_ACCESS_CHECK=off PATH="$ww_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null)"
eq "a unit with its own pull request, or one that closes it, is left to that change" "8${ww}loose" "$(unlanded_units '<!-- sipnship-proposal {"status":"started","units":[{"issues":[3],"pr":41},{"issues":[5]}],"held":[]} -->' "$(printf '3\n5\n8\n')" "42${ww}no${ww}5")"
eq "only an issue's own branches are read" "issue-3
issue-3-again" "$(issue_branches 3 "$(printf 'refs/heads/issue-3\nrefs/heads/issue-30\nrefs/heads/issue-3-again\n')")"
# Cut looks are counted, carried on from, and said with since when (#5923).
ww_s=$(short_looks_next "" yes no no 100)
eq "an approval cut short is carried on from by the next look" "100${ww}1${ww}catch" "$ww_s"
ww_s=$(short_looks_next "$ww_s" no no yes 200)
eq "the look that caught up keeps the count and plans next" "100${ww}1${ww}plan" "$ww_s"
ww_s=$(short_looks_next "$(short_looks_next "$ww_s" no yes no 300)" yes no no 400)
eq "three cut looks are counted from the first" "100${ww}3${ww}catch" "$ww_s"
eq "a catch-up look cut again never catches up twice running" "100${ww}4${ww}plan" "$(short_looks_next "$ww_s" yes no yes 500)"
eq "a whole look clears the count" "" "$(short_looks_next "$ww_s" no no no 600)"
eq "two say nothing, three say since when" "|1" "$(short_looks_words "100${ww}2${ww}plan")|$(short_looks_words "100${ww}3${ww}plan" | grep -cE 'last 3 looks for work, since [A-Z][a-z]+day [0-9]+:[0-9]+ [AP]M')"
# A slow look, whole: the approval is slow, and the look after it does not plan and gives the approval longer.
ww_w="$ww_dir/slow"; mkdir -p "$ww_w" "$ww_dir/nobin"; printf '#!/bin/sh\nexit 1\n' > "$ww_dir/nobin/gh"; chmod +x "$ww_dir/nobin/gh"
printf '#!/bin/sh\necho planned >> "%s/planned"\necho "proposal for Friday"\necho "published: Published the round on #99: 1 agent, proposed."\n' "$ww_w" > "$ww_dir/plan.sh"
printf '#!/bin/sh\n[ -n "${APPROVAL_SECONDS:-}" ] || sleep 600\necho "nothing: given ${APPROVAL_SECONDS:-the usual time}"\n' > "$ww_dir/approval.sh"
ww_look() { (cd "$ww_w" && WAKE_SPEND=/dev/null WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_FIX_SIDE=/dev/null WAKE_CLAIM_STALE=/dev/null WAKE_FIX_OWED=/dev/null WAKE_FIX_MAIN_OWED=/dev/null WAKE_AHEAD=/dev/null WAKE_REQUESTS=/dev/null WAKE_PUBLISH=/dev/null WAKE_APPROVAL_SECONDS=1 WAKE_PLAN="$ww_dir/plan.sh" WAKE_APPROVAL="$ww_dir/approval.sh" PATH="$ww_dir/nobin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>&1); }
eq "a slow approval ends the look saying so" "1" "$(ww_look | grep -c '^nothing: the approval did not finish')"
ww_two=$(ww_look)
eq "the next look carries on: no second plan, and the approval gets longer and is read" "1 1 1" "$(printf '%s\n' "$ww_two" | grep -c '^carrying on: ') $(wc -l < "$ww_w/planned" | tr -d ' ') $(printf '%s\n' "$ww_two" | grep -c 'given 200')"
ww_look >/dev/null; ww_look >/dev/null
eq "looks that keep being cut short are said, with since when" "1" "$(ww_look | grep -c '^stall: this computer has been too busy .*since ')"
# A CI runner's checkout removes .scratch/ before the next look (#7366): what the cut look read is taken up from outside it.
ww_w="$ww_dir/runner"; mkdir -p "$ww_w"; git -C "$ww_w" init -q && git -C "$ww_w" remote add origin https://github.com/maya/rooftop-garden.git
printf '#!/bin/sh\necho planned >> "%s/planned"\necho "proposal for Friday"\necho "published: Published the round on #99: 1 agent, proposed."\n' "$ww_w" > "$ww_dir/plan.sh"
SIPNSHIP_HOME_WAS=$SIPNSHIP_HOME; export SIPNSHIP_HOME="$ww_dir/home"
ww_look >/dev/null; rm -rf "$ww_w/.scratch"
ww_two=$(ww_look)
eq "a fresh checkout carries on from the cut look: one plan, and the longer approval is read" "1 1 1" "$(printf '%s\n' "$ww_two" | grep -c '^carrying on: ') $(wc -l < "$ww_w/planned" | tr -d ' ') $(printf '%s\n' "$ww_two" | grep -c 'given 200')"
eq "a look that finished leaves nothing behind to carry on from" "0" "$(ls "$ww_dir"/home/look-carry/*/ 2>/dev/null | grep -cE 'short-looks|plan-last')"
export SIPNSHIP_HOME=$SIPNSHIP_HOME_WAS
block_end

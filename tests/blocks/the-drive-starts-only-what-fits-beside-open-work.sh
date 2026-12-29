section 'the drive starts only what fits beside open work'
. "$root/scripts/drive/wake-lib.sh"
. "$root/scripts/drive/areas-lib.sh"
. "$root/scripts/drive/area-plan-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"
. "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/fit-lib.sh"
. "$root/scripts/drive/clash-lib.sh"
. "$root/scripts/drive/done-lib.sh"
ft=$(printf '\t')
# An approval note is never a goal.
eq "a note beside one goal says one goal" "start${ft}1 goal" "$(wake_decision "$(printf "note: the running round's units left nothing in twenty minutes (#3); it no longer holds the next round\ndispatch 4\napproved by Auto Drive\n")")"
eq "a note beside nothing starts nothing" "nothing${ft}no reply yet" "$(wake_decision "$(printf 'note: the running round waited on work nobody is on (#3); it no longer holds the next round\nnothing: no reply yet\n')")"
eq "the approval marks both its notes" "2" "$(cat "$root/scripts/drive/approval.sh" "$root/scripts/drive/dead-round-lib.sh" | grep -c 'echo "note: the running round')"
# A change of the running round that is open and has not landed.
ft_list='water src/water/
beds src/beds/
map src/map/'
ft_started='x	maya	<!-- sipnship-proposal {"status":"started","units":[{"issues":[3],"areas":["water"]},{"issues":[5],"areas":["map"],"pr":41}],"held":[]} -->'
eq "the open changes of the round are the named one and the one that closes a unit's issue" "40${ft}3${ft}water
41${ft}5${ft}map" "$(round_changes "$ft_started" "$(printf '40\n41\n')" "40${ft}no${ft}3")"
ft_changes="40${ft}3${ft}water${ft}src/water/timer.ts,src/water/log.test.ts,src/notes/"
eq "a unit sharing a file, a folder or an area is named with the change; a free one and the change's own unit are not" "7${ft}40${ft}3${ft}shares src/water/timer.ts
8${ft}40${ft}3${ft}area water" "$(change_clash "$ft_list" "" "$ft_changes" "7${ft}${ft}src/water/
8${ft}water${ft}
9${ft}${ft}src/beds/a.ts
3${ft}water${ft}")"
eq "a path changes only add to is no shared file" "" "$(change_clash "" "src/notes/" "$ft_changes" "9${ft}${ft}src/notes/")"
eq "the plan holds the unit behind the change, naming it" "unit${ft}9${ft}Beds${ft}${ft}src/beds/a.ts
hold${ft}7${ft}Timer${ft}After: a change that has not landed yet [pull request #40, shares src/water/timer.ts] (after: 3)" "$(plan_change_holds "$ft_list" "" "$ft_changes" "unit${ft}9${ft}Beds${ft}${ft}src/beds/a.ts
unit${ft}7${ft}Timer${ft}${ft}src/water/timer.ts")"
eq "the plan asks the same question the approval does" "1" "$(grep -c 'units=$(plan_change_holds ' "$root/scripts/drive/plan.sh")"
# An issue that names its files is compared by file, never held by area (#6728). Three cases from one evening.
ft_areas='work src/work/
setup src/setup/
ci-scripts ci/
spec specs/'
ft_u() { printf 'unit%s%s%sTitle%s%s%s' "$ft" "$1" "$ft" "$ft" "$ft" "$2"; }
ft_kept() { PLAN_LISTED="7 8" plan_change_holds "$ft_areas" "" "40${ft}3${ft}$1${ft}$2" "$3" | cut -f1,2 | tr '\t\n' '  '; }
eq "a change that only adds a spec holds no issue that names other files" "unit 7 " "$(ft_kept "spec,setup" specs/setup/spec.md "$(ft_u 7 src/setup/ask.ts)")"
eq "a change to two named files leaves issues naming others free" "unit 7 unit 8 " "$(ft_kept "work,setup" "src/work/graph.ts,src/setup/tab.ts" "$(ft_u 7 src/setup/ask.ts)
$(ft_u 8 src/work/coordinator.ts)")"
eq "two issues naming one workflow file each are free of another in the same folder" "unit 7 unit 8 " "$(ft_kept ci-scripts ci/trust.sh "$(ft_u 7 ci/build.yml)
$(ft_u 8 ci/test.yml)")"
eq "the same file, or a folder naming it, is still held and named" "hold 7 hold 8 " "$(ft_kept ci-scripts "ci/trust.sh,src/work/graph.ts" "$(ft_u 7 ci/trust.sh)
$(ft_u 8 src/work/)")"
eq "an issue that names no file is still held by area" "hold 9 " "$(ft_kept ci-scripts ci/trust.sh "$(ft_u 9 ci/build.yml)")"
eq "so is one beside a change whose files were not read" "hold 7 " "$(ft_kept ci-scripts "" "$(ft_u 7 ci/build.yml)")"
eq "and one naming a whole package folder beside its files" "hold 7 " "$(ft_kept ci-scripts ci/trust.sh "$(ft_u 7 packages/core/src/,ci/build.yml)")"
eq "the plan says how many it holds by file and how many by area" "held for other work: 1 by a shared file, 1 by area" "$(holds_said "$(PLAN_LISTED=7 plan_change_holds "$ft_areas" "" "40${ft}3${ft}ci-scripts${ft}ci/trust.sh" "$(ft_u 7 ci/trust.sh)
$(ft_u 9 ci/build.yml)")")"
eq "the plan prints that line" "1" "$(grep -c '^holds_said ' "$root/scripts/drive/plan.sh")"
# A running piece no area holds (#6801): one green test-file change waiting to land held a whole round, since no area read
# as every area. With its files known it holds only what shares them.
. "$root/scripts/drive/join-round-lib.sh"
jf_dir=$(mktemp -d); mkdir -p "$jf_dir/.claude"; printf '%s\n' "$ft_areas" > "$jf_dir/.claude/areas.txt"
jf_started='x	maya	<!-- sipnship-proposal {"status":"started","units":[{"issues":[82],"areas":[],"pr":94,"listed":true}],"held":[]} -->'
jf_proposed='y	maya	<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[92],"areas":["ci-scripts"],"listed":true},{"issues":[79],"areas":["work"],"listed":true},{"issues":[98],"areas":["spec"],"listed":true},{"issues":[84],"areas":["setup"],"listed":true},{"issues":[63],"areas":["work"],"listed":true}],"held":[]} -->'
jf_goals=$(printf 'dispatch %s\n' 92 79 98 84 63)
# jf_join STARTED_LINE BODY: the approval's join step over that running round, every issue's body being BODY.
jf_join() { (cd "$jf_dir" && JF_BODY=$2 && gh() { printf '%s\n' "$JF_BODY"; } && comments="$1
$jf_proposed" && inprog=82 open_prs=94 all_nums=94 ap_round=82 ap_loose='' approved=$jf_goals && join_published && printf '%s\n' "$approved"); }
eq "beside a green piece no area holds, all five units start" "$jf_goals" "$(jf_join "$jf_started" 'Touches: src/store/day.test.ts')"
jf_early=$(printf '%s' "$jf_started" | sed 's/,"pr":94//')
eq "so they do before its change is open, when its issue lists its files" "$jf_goals" "$(jf_join "$jf_early" 'Touches: src/store/day.test.ts')"
jf_blind=$(jf_join "$jf_early" 'No list here.')
eq "with no file of it known, every unit waits, each naming the piece and why" "5 1" "$(printf '%s\n' "$jf_blind" | grep -c '^held: dispatch #[0-9]* waits for #82, since its files are not known$') $(printf '%s\n' "$jf_blind" | grep -c '^held: 5 dispatch goal(s) wait for the running round (#82) to land')"
# A unit sharing a file with the piece's open change still waits, for that piece alone.
jf_fit=$( (cd "$jf_dir" && gh() { case "$*" in *issues/92*) echo 'Touches: src/store/day.test.ts' ;; *) echo 'Touches: src/setup/ask.ts' ;; esac; } && approve_fit "$(printf 'dispatch 92\ndispatch 84\n')" "$ft_areas" "" "$(printf '92\tci-scripts\tyes\n84\tsetup\tyes')" "94${ft}82${ft}${ft}src/store/day.test.ts" "" "") )
eq "a unit sharing a file with the piece's open change waits and names it; the one beside it starts" "1 1" "$(printf '%s\n' "$jf_fit" | grep -c '^dispatch 84') $(printf '%s\n' "$jf_fit" | grep -c '^held: dispatch #92 waits .*pull request #94, shares src/store/day.test.ts')"
rm -rf "$jf_dir"
# The whole approval, with a green change not landed yet.
ft_dir=$(mktemp -d); mkdir -p "$ft_dir/bin" "$ft_dir/work/.claude"
printf '%s\n' "$ft_list" > "$ft_dir/work/.claude/areas.txt"
cat > "$ft_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t2\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *labels=state:in-progress*) echo 3 ;;
  *pulls/40/files*) cat "$FT_DIR/files" ;;
  *pulls?state=open*) cat "$FT_DIR/pulls" ;;
  *issues/99/comments*) cat "$FT_DIR/comments" ;;
  *issues/7/comments*) ;;
  *"issues/7 "*) cat "$FT_DIR/body" ;;
esac
exit 0
FAKE
chmod +x "$ft_dir/bin/gh"
ft_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
ft_round() { # AREAS_OF_7
  printf '%s\tmaya-drive\t<!-- sipnship-proposal {"status":"started","units":[{"issues":[3],"areas":["water"]}],"held":[]} -->\n' "$ft_now"
  printf '%s\tmaya-drive\t<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[7],"areas":[%s]}],"looked":"%s","held":[]} -->\n' "$ft_now" "$1" "$ft_now"
}
ft_run() { (cd "$ft_dir/work" && FT_DIR="$ft_dir" WORKTREE_ACCESS_CHECK=off COMMANDS_ACCESS_CHECK=off PATH="$ft_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null); }
ft_round '"beds"' > "$ft_dir/comments"
printf '40\tno\t3\t\n' > "$ft_dir/pulls"; echo src/water/timer.ts > "$ft_dir/files"; echo 'Touches: src/water/timer.ts' > "$ft_dir/body"
eq "the approval holds a unit that shares a file with a change not landed yet, naming it" "nothing: dispatch #7 waits for a change that has not landed yet (open pull request #40, shares src/water/timer.ts)" "$(ft_run)"
echo 'Touches: src/beds/a.ts' > "$ft_dir/body"
eq "a unit clear of it starts" "dispatch 7
approved by Auto Drive" "$(ft_run)"
ft_round '"water"' > "$ft_dir/comments"; printf '40\tno\t3\t\n' > "$ft_dir/pulls"; echo 'Touches: src/water/log.ts' > "$ft_dir/body"
eq "one naming another file of the change's area is held only for publishing, never as the change's" "0" "$(ft_run | grep -c 'area water')"
ft_round '"beds"' > "$ft_dir/comments"
# A unit published with no areas has them worked out, or is held saying why.
: > "$ft_dir/pulls"; ft_round '' > "$ft_dir/comments"
echo 'Touches: src/water/log.ts' > "$ft_dir/body"
eq "a unit with no areas in the running unit's area is held" "1" "$(ft_run | grep -c '^nothing: .*wait for the running round')"
echo 'Touches: src/beds/a.ts' > "$ft_dir/body"
eq "one worked out to a free area starts" "dispatch 7
approved by Auto Drive" "$(ft_run)"
ft_fit=$(approve_fit "dispatch 7" "$ft_list" "" "7${ft}${ft}" "" "" "")
eq "with nothing to work them out from it is held, and the reason said" "1" "$(printf '%s\n' "$ft_fit" | grep -c '^held: .*#7 was published with no areas')"
ft_run_units="3${ft}water"
eq "what publishing would refuse is not handed out" "1" "$(approve_fit "dispatch 7" "$ft_list" "" "7${ft}water${ft}" "" "$ft_run_units" "" 2>/dev/null | grep -c '^held: .*would be refused when the round is published')"
eq "an apart line published with the round keeps the pair apart" "dispatch 7" "$(approve_fit "dispatch 7" "$ft_list" "" "7${ft}water${ft}" "" "$ft_run_units" "$(apart_lines '<!-- sipnship-proposal {"status":"proposed","units":[],"held":[],"apart":[{"issues":[3,7],"why":"one renames a title","areas":["water"]}]} -->')")"
# #6248: a unit whose change is held for the owner still owns its areas while its issue is labelled In progress, for
# publishing; so the approval holds a unit there too.
printf '40\tyes\t3\t\n' > "$ft_dir/pulls"; ft_round '"water"' > "$ft_dir/comments"
eq "a unit publishing would refuse for a held change's area is never approved" "1" "$(ft_run | grep -c '^nothing: dispatch #7 would be refused when the round is published: .*running unit #3 owns')"
ft_round '"beds"' > "$ft_dir/comments"
eq "one clear of the held change's area starts" "dispatch 7
approved by Auto Drive" "$(ft_run)"
# A goal naming a change is recorded against its head and comes back once nobody is on it.
eq "needed, nobody on it, head moved: derived again" "yes" "$(done_change_forgotten aaa 100 bbb yes "" 200)"
eq "needed, nobody on it, the agent long gone: derived again" "yes" "$(done_change_forgotten aaa 100 aaa yes "" 9000)"
eq "just sent, claimed, or no longer needed: the record stays" "no no no" "$(done_change_forgotten aaa 100 aaa yes "" 200) $(done_change_forgotten aaa 100 bbb yes 41 9000) $(done_change_forgotten aaa 100 bbb no "" 9000)"
ft_done="$ft_dir/done"; mkdir -p "$ft_done/.scratch/drive" "$ft_done/bin"
printf '#!/bin/sh\ncase "$*" in\n  *pulls/41*) echo "open|bbb|false|" ;;\n  *pulls/42*) echo "open|ccc|true|" ;;\n  *check-runs*) echo green ;;\nesac\nexit 0\n' > "$ft_done/bin/gh"; chmod +x "$ft_done/bin/gh"
ft_goals=$(printf 'merge-main 41\tBeds\nmerge-main 42\tMap')
printf '%s\n' "$ft_goals" > "$ft_done/.scratch/drive/done.tsv"
(cd "$ft_done" && idle_claimed() { :; } && PATH="$ft_done/bin:$PATH" forget_done_changes "$ft_goals")
eq "a change conflicting again is forgotten as done; a clean one stays" "$(printf 'merge-main 42\tMap')" "$(cat "$ft_done/.scratch/drive/done.tsv")"
(cd "$ft_done" && PATH="$ft_done/bin:$PATH" sh "$root/scripts/drive/goal-done.sh" "$(printf 'merge-main 41\tBeds')" >/dev/null)
eq "goal-done records a change goal with a head and a time" "1" "$(grep -c "merge-main 41" "$ft_done/.scratch/drive/done-head.tsv")"
# #6049: the files of several changes are read at once, and the lines keep the changes' order.
. "$root/scripts/drive/running-files-lib.sh"
ft_read=$( gh() { case "$2" in *pulls/40/*) sleep 1; echo src/a ;; *pulls/41/*) echo src/b ;; *) return 1 ;; esac; }
  change_files "$(printf '40\t3\twater\n41\t5\tmap\n42\t7\tbeds')" )
eq "each change keeps its own files, in order, and one that cannot be read has none" "40${ft}3${ft}water${ft}src/a
41${ft}5${ft}map${ft}src/b
42${ft}7${ft}beds${ft}" "$ft_read"

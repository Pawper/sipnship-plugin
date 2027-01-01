section 'work an open change already covers is owed no agent (drive, #5600, #5587, #5565, #5515)'
# Maya's rooftop-garden app: main is red (issue 12) and "Mend the watering test" (change 61) closes it; "Frost alerts"
# (change 62) is red only because of that test.
. "$root/hooks/scripts/board-checks-lib.sh"; . "$root/scripts/drive/plan-green-lib.sh"
. "$root/scripts/drive/drive-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/open-change-lib.sh"; . "$root/scripts/drive/waiting-change-lib.sh"
oc_t=$(printf '\t'); oc_us=$(printf '\037')
oc_dir=$SUITE_TMP_ROOT/open-change; mkdir -p "$oc_dir/bin" "$oc_dir/work"
cat > "$oc_dir/bin/gh" <<'OCGH'
#!/bin/sh
# A stand-in for gh: each answer is a file in $OC, already in the shape the script's --jq would give.
[ "$1" = auth ] && exit 0
case "$*" in
  *labels=ci-red*) printf '12\t1000\n' ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t1\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *pulls?state=open*u001f*) cat "$OC/pulls" 2>/dev/null ;;
  *"pulls?state=open"*".title, "*"@tsv"*) cat "$OC/changes" 2>/dev/null ;;
  *"pulls?state=open"*scan*) awk -F'\t' '{ print $1 "\t" ($3 == "-" ? "" : $3) }' "$OC/changes" ;;
  *pulls?state=open*) cat "$OC/pulls" 2>/dev/null ;;
  *pulls/61\ *) cat "$OC/named" ;;
  *check-runs*) cat "$OC/checks" 2>/dev/null ;;
  *commits/*/status*) : ;;
  *commits/*) echo 1000 ;;
  *"Fix agent asked"*) echo; sed 's/^/note /' "$OC/note" 2>/dev/null ;;
  *issues/62/comments*) cat "$OC/note" 2>/dev/null ;;
  *issues/99/comments*) cat "$OC/comments" ;;
  *issues/8\ --jq*.body*) cat "$OC/body" ;;
  *issues/*/comments*page=*) cat "$OC/claims" 2>/dev/null ;;
  *issues/7\ --jq\ .state*) echo open ;;
  *deploy.yml/runs*) cat "$OC/deploys" 2>/dev/null ;;
esac
exit 0
OCGH
chmod +x "$oc_dir/bin/gh"
oc() { (cd "$oc_dir/work" && OC="$oc_dir" PATH="$oc_dir/bin:$PATH" WORKTREE_ACCESS_CHECK=off COMMANDS_ACCESS_CHECK=off "$@"); }
printf '61\tabc123\t12\tissue-12\tno\tMend the watering test\n' > "$oc_dir/changes"
printf 'in_progress\t\tchecks\t71\n' > "$oc_dir/checks"
oc_waiting='note: the fix for the red main is already open, “Mend the watering test” (change #61), and is waiting for its checks, so no agent is sent'
eq "a red main whose fix waits for its checks is not owed one" "$oc_waiting" "$(oc sh "$root/scripts/drive/fix-main-owed.sh")"
printf 'completed\tfailure\tchecks\t71\n' > "$oc_dir/checks"
eq "once that change ends red the red main still gets no second fix" "" "$(oc sh "$root/scripts/drive/fix-main-owed.sh")"
: > "$oc_dir/changes"
eq "with no change open it is owed one" "fix-main 12" "$(oc sh "$root/scripts/drive/fix-main-owed.sh")"

# The plan's own round.
oc_prs="61${oc_us}issue-12${oc_us}abc123${oc_us}${oc_us}${oc_us}12${oc_us}"
oc_facts="pr${oc_t}61${oc_t}Mend the watering test"
oc_snap="pr${oc_t}61${oc_t}Mend the watering test${oc_t}pending${oc_t}blocked${oc_t}app
red${oc_t}12"
oc_round=$(propose_round "$(plan_red_main "$oc_snap" "$oc_prs" "$oc_facts")" 4 4 2)
eq "the plan proposes no fix for a red main whose fix is waiting" "0" "$(printf '%s\n' "$oc_round" | grep -c '^fix-main')"
eq "and says why" "$oc_waiting" "$(plan_red_main "$oc_snap" "$oc_prs" "$oc_facts" | awk -F'\t' '$1 == "rednote" { print $2 }')"
oc_round=$(propose_round "$(plan_red_main "$(printf '%s\n' "$oc_snap" | sed 's/pending/red/')" "$oc_prs" "$oc_facts")" 4 4 0)
eq "a fix that ended red is mended on its own change" "fix-pr 61|0" "$(printf '%s\n' "$oc_round" | grep '^fix-pr' | cut -f1)|$(printf '%s\n' "$oc_round" | grep -c '^fix-main')"

# A red change that waits on another.
eq "the note's words are read" "61 61 61 61" "$(echo "$(waits_named 'This waits on the fix in change #61.')" "$(waits_named 'Waits on: #61')" "$(waits_named 'Red from main; the fix is already open in #61, nothing to do here')" "$(waits_named 'Blocked by #61')")"
eq "an ended wait and the drive's own notes name nothing" "||" "$(waits_named 'Waits on #61
It no longer waits on #61')|$(waits_named 'Fix agent asked: waits on #61')|$(waits_named 'See #61')"
printf 'This is red from a test broken on main; it waits on #61.\n' > "$oc_dir/note"
printf 'open\t0\tMend the watering test\n' > "$oc_dir/named"
printf '62\037def456\037\037\0379\n' > "$oc_dir/pulls"
printf 'completed\tfailure\tchecks\t71\n' > "$oc_dir/checks"
eq "no fix agent for a change waiting on an open one" "" "$(oc sh "$root/scripts/drive/fix-owed.sh")"
oc_snap="pr${oc_t}62${oc_t}Frost alerts${oc_t}red${oc_t}blocked${oc_t}app"
oc_line=$(propose_round "$(oc sh -c '. "$0/scripts/drive/waiting-change-lib.sh"; pr_shas="62	def456"; plan_red_waits "$1"' "$root" "$oc_snap")" 4 4 2 | grep '^busy 62')
eq "the round says what it waits on" "busy 62${oc_t}Frost alerts${oc_t}it waits on the fix in “Mend the watering test” (change #61), so no agent is sent until that one lands" "$oc_line"
printf 'closed\t2000\tMend the watering test\n' > "$oc_dir/named"
oc_line=$(propose_round "$(oc sh -c '. "$0/scripts/drive/waiting-change-lib.sh"; pr_shas="62	def456"; plan_red_waits "$1"' "$root" "$oc_snap")" 4 4 2 | grep ' 62' | cut -f1)
eq "once it lands, main is merged in before any fix" "merge-main 62|" "$oc_line|$(oc sh "$root/scripts/drive/fix-owed.sh")"
printf 'closed\t500\tMend the watering test\n' > "$oc_dir/named"
eq "a failure newer than that landing is its own and is fixed" "fix-agent 62" "$(oc sh "$root/scripts/drive/fix-owed.sh")"

# A red-main fix brought up ahead of another change carries its work: a clean copy of it is the fix (#5606).
. "$root/scripts/drive/twin-changes-lib.sh"
mkdir -p "$oc_dir/carry"
cat > "$oc_dir/carry/gh" <<'OCCARRY'
#!/bin/sh
case "$*" in
  *labels=ci-red*) echo 12 ;;
  *issues/61/comments*) echo "Fix agent asked: bringing this up to date ahead of #60 (aaaa1111), so its checks run once."; cat "$OC/told61" 2>/dev/null ;;
  *compare/aaaa1111...abc123*) echo ahead ;;
  *compare/aaaa1111...main*) echo diverged ;;
  *pulls/60\ *) printf '%s\tmain\n' "${OC_MERGED:-false}" ;;
  *pulls/61\ *head.sha*) echo abc123 ;;
  *pulls/63\ *head.sha*) echo fed987 ;;
  *pulls/63\ *.title*) echo "Mend the watering test, clean" ;;
esac
exit 0
OCCARRY
chmod +x "$oc_dir/carry/gh"
occ() { OC="$oc_dir" PATH="$oc_dir/carry:$PATH" "$@"; }
printf '61\tabc123\t12\tissue-12\tno\tMend the watering test\n63\tfed987\t12\tissue-12-clean\tno\tMend the watering test, clean\n' > "$oc_dir/changes"
oc_two=$(cat "$oc_dir/changes")
eq "a clean copy of a red-main fix carrying unlanded work is the fix" "63" "$(occ red_fix_change "$oc_two" 12 | cut -f1)"
eq "once the carried change lands, the first is the fix again" "61" "$(OC_MERGED=true occ red_fix_change "$oc_two" 12 | cut -f1)"
oc_prs2="$oc_prs
63${oc_us}issue-12-clean${oc_us}fed987${oc_us}${oc_us}${oc_us}12${oc_us}"
eq "the plan names the clean copy" "1" "$(occ plan_red_main "red${oc_t}12" "$oc_prs2" "pr${oc_t}63${oc_t}Mend the watering test, clean" | grep -c 'change #63')"
app_post_note_text() { printf '%s: %s\n' "$1" "$2" >> "$oc_dir/posted"; printf '%s\n' "$2" > "$oc_dir/told$1"; }
oc_pair=$(printf '61\tno\t12\n63\tno\t12\n')
eq "the refused fix is told, not the clean copy" "told: change 61 is replaced by its clean copy, change 63" "$(occ twin_changes_post "$oc_pair")"
eq "the clean copy is never told to close, and the note is said once" "|1 0" "$(occ twin_changes_post "$oc_pair")|$(grep -c '^61:' "$oc_dir/posted") $(grep -c '^63:' "$oc_dir/posted")"
unset -f app_post_note_text

# Every road that starts an agent refuses work already carried (#5565).
printf '61\tabc123\t7\tissue-7\tno\tWater the beds at dawn\n' > "$oc_dir/changes"
printf '2026-11-21T08:00:00Z\tmaya-drive\t<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[7],"areas":[]}],"held":[]} -->\n' > "$oc_dir/comments"
eq "a round approved after a change opened for its issue starts no agent" "nothing: issue #7 is not started: an open change, “Water the beds at dawn” (change #61), already carries it" "$(oc sh "$root/scripts/drive/approval.sh" 2>/dev/null)"
eq "a start-next request meets the same refusal at its claim" "taken: an open pull request (#61) already carries it" "$(oc sh "$root/scripts/drive/claim.sh" 7 claim t2 2>/dev/null)"
eq "a fix agent sent to another change is refused too" "taken: an open pull request (#61) already carries it" "$(oc sh "$root/scripts/drive/claim.sh" 7 claim t3 fix 70 2>/dev/null)"
# A change that says "Part of #7: what is left" carries it as the claim reads it, so the approval and the plan leave it out too (#6321).
printf '61\tabc123\t-\tissue-7\tno\tWater the beds at dawn\t7\n' > "$oc_dir/changes"
eq "a round approved after a Part of change opened for its issue starts no agent" "nothing: issue #7 is not started: an open change, “Water the beds at dawn” (change #61), already carries it" "$(oc sh "$root/scripts/drive/approval.sh" 2>/dev/null)"
oc_part_prs=$(printf '61\0371-branch\037abc123\037\037\037\037\0377\n')
eq "the plan reads the Part of issues of an open change" "61${oc_t}no${oc_t}7" "$(occ pull_part_row "$oc_part_prs")"
eq "and holds a Ready issue so carried, as it holds one a change closes" "hold${oc_t}7${oc_t}Water the beds at dawn${oc_t}Its pull request (#61) is already open and carries it; no agent is started on it" "$(occ carried_holds "$(printf 'issue\t7\tWater the beds at dawn\tstate: ready\t\t\n')" '' '' "$(occ pull_part_row "$oc_part_prs")")"
# The night two changes did the same work: one claim, its token handed to two agents, a branch each.
: > "$oc_dir/changes"
printf '1\t%s\tClaim: unit-token\t\n' "$(date +%s)" > "$oc_dir/claims"
(cd "$oc_dir/work" && git init -q . 2>/dev/null)
eq "the first agent begins" "free" "$(oc sh "$root/scripts/drive/claim.sh" 7 begin unit-token 2>/dev/null)"
eq "a second agent with the same token is refused" "taken: an agent already began on it with this claim, so a second one would build the same work twice" "$(oc sh "$root/scripts/drive/claim.sh" 7 begin unit-token 2>/dev/null)"
eq "a look alone still answers free" "free" "$(oc sh "$root/scripts/drive/claim.sh" 7 check unit-token 2>/dev/null)"
eq "the drive's brief has an agent begin" "1" "$(grep -c 'claim.sh" N begin TOKEN' "$root/skills/project-drive/SKILL.md")"

# Goals the same look already did (#5515).
printf '61\tabc123\t-\tbatch-release\tno\tRelease the plugin as 0.5.2\n' > "$oc_dir/changes"
printf 'Touches: src/water/schedule.ts\nWater at dawn.\n' > "$oc_dir/body"
echo 1 > "$oc_dir/deploys"
mkdir -p "$oc_dir/work/.claude"; printf 'water src/water/\n' > "$oc_dir/work/.claude/areas.txt"
oc_goals="release 0.5.2 (3 plugin commits unreleased)
name-files 8${oc_t}Dawn watering
deploy (2 landed changes are not live yet, the oldest for 12 minutes)
merge-main 41${oc_t}Beds"
oc_left() { oc sh -c '. "$0/scripts/drive/bundle-lib.sh"; . "$0/scripts/drive/guess-lib.sh"; . "$0/scripts/drive/open-change-lib.sh"; approval_left_out "$1"' "$root" "$oc_goals"; }
eq "a release with its change, a named issue and a running deploy are left out, each with why" "held: the release of 0.5.2 is left out: its change is already open, “Release the plugin as 0.5.2” (change #61)
held: naming the files of issue #8 is left out: it already names them
held: the deploy is left out: one is already running
merge-main 41${oc_t}Beds" "$(oc_left)"
: > "$oc_dir/changes"; echo 0 > "$oc_dir/deploys"; printf 'Touches: src/unknown/\n' > "$oc_dir/body"
eq "with none of that true every goal stands" "$oc_goals" "$(oc_left)"
rm -rf "$oc_dir"

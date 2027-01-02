section 'a design wait holds a build, a blocked checkout says why, and the plan uses the leftovers helpers (#5160, #5179, #5185)'
. "$root/tests/plan-ready-case.sh"
. "$root/scripts/drive/checkout-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/fix-side-lib.sh"
. "$root/scripts/drive/plan-leftovers-lib.sh"
dw_t=$(printf '\t'); dw_u=$(printf '\037')
dw_dir="$SUITE_TMP_ROOT/design-wait"; mkdir -p "$dw_dir"
# Maya's rooftop-garden app: the bed map build waits for the read of its design, a held change (90) closing issue 80.
dw_prs="90${dw_u}bed-map-design${dw_u}abc${dw_u}${dw_u}Queue: hold${dw_u}80${dw_u}"
dw_case() { (cd "$dw_dir" && plan_case "$(prc_row "$@")" "$dw_pr" "$dw_note"); }
dw_note=""; dw_pr=$dw_prs
eq "a body that says held until the design change is read is a hold" "1" "$(dw_case 71 'Draw the bed map' 'Held until the design in #90 is read and decided.' 'app/beds.ts' | grep -c "^hold${dw_t}71${dw_t}.*waiting for your read (#90)")"
eq "naming the design issue the held change closes holds it too" "1" "$(dw_case 71 'Draw the bed map' 'It waits on the read of #80.' 'app/beds.ts' | grep -c "waiting for your read (#90)")"
eq "someone else's quoted words hold nothing" "0" "$(dw_case 71 'Draw the bed map' 'She wrote "held until #90 is read".' 'app/beds.ts' | grep -c '^hold')"
dw_pr=""
eq "once it lands the build is planned by itself" "0" "$(dw_case 71 'Draw the bed map' 'Held until the design in #90 is read and decided.' 'app/beds.ts' | grep -c '^hold')"
dw_pr=$dw_prs; dw_note='Nothing was built here: waits on the read of #90\nthe rest'
dw_row="71${dw_t}Draw the bed map"
eq "an agent's nothing-was-built note holds the issue the same way" "1" "$(cd "$dw_dir" && plan_first=71; dw_case 71 'Draw the bed map' '' 'app/beds.ts' | grep -c "waiting for your read (#90)")"
eq "and it is kept for a look that does not read the comments" "71${dw_t}90," "$(cat "$dw_dir/.scratch/drive/read-waits.tsv")"
dw_note=""; dw_case 71 'Draw the bed map' '' 'app/beds.ts' >/dev/null
eq "a later read with no such note lets it go" "" "$(cat "$dw_dir/.scratch/drive/read-waits.tsv")"

# A blocked fast-forward names what blocks it, and an identical untracked copy is moved aside.
cs_g="$SUITE_TMP_ROOT/blocked-checkout"; mkdir -p "$cs_g/origin"
git -C "$cs_g/origin" init -q -b main && git -C "$cs_g/origin" config user.email t@t && git -C "$cs_g/origin" config user.name t
printf 'beds\n' > "$cs_g/origin/beds.txt"; git -C "$cs_g/origin" add -A; git -C "$cs_g/origin" commit -q -m one
git clone -q "$cs_g/origin" "$cs_g/clone" 2>/dev/null
printf 'water daily\n' > "$cs_g/origin/watering.txt"; git -C "$cs_g/origin" add -A; git -C "$cs_g/origin" commit -q -m two
printf 'water daily\n' > "$cs_g/clone/watering.txt"
eq "an untracked copy identical to main's no longer blocks" "" "$(cd "$cs_g/clone" && checkout_level_with_main 2>/dev/null)"
eq "the checkout moved, and the copy was kept aside, not deleted" "$(git -C "$cs_g/origin" rev-parse main) 1" "$(git -C "$cs_g/clone" rev-parse main) $(find "$cs_g/clone/.scratch/drive/moved-aside" -name watering.txt | wc -l | tr -d ' ')"
printf 'compost\n' > "$cs_g/origin/compost.txt"; git -C "$cs_g/origin" add -A; git -C "$cs_g/origin" commit -q -m three
printf 'my own compost notes\n' > "$cs_g/clone/compost.txt"
cs_said=$(cd "$cs_g/clone" && checkout_level_with_main 2>/dev/null)
eq "a different untracked file is named, with the one step" "1" "$(printf '%s\n' "$cs_said" | grep -c 'files here are in the way (compost.txt); run git stash -u')"
eq "and it stays where it was" "my own compost notes" "$(cat "$cs_g/clone/compost.txt")"
eq "the Work tab's stall line says the same" "stall: your drive's copy of the project is ${cs_said#checkout: }" "$(checkout_stall "$cs_said")"

# Findings lead as a unit under the issue the change closes.
pl_prs="77${dw_u}seed-fix${dw_u}abc${dw_u}queue:paused${dw_u}${dw_u}71${dw_u}"
pl_facts=$(printf 'issue\t71\tFix the watering schedule\tstate:in-progress\tx\t\n')
eq "a findings line becomes a unit for the issue, with the change's files" "unit${dw_t}71${dw_t}Fix the watering schedule (sent back with findings)${dw_t}${dw_t}app/seeds.ts" "$(gh() { echo app/seeds.ts; }; plan_findings_units 'fix-findings 77: the seed list drops a bed' "$pl_prs" "$pl_facts")"
eq "its hold lines go, so it is never counted stalled" "hold 80${dw_t}Bed labels${dw_t}why" "$(plan_without_holds "$(printf 'hold 71\tFix\twhy\nhold 80\tBed labels\twhy\n')" '71 ')"

# The freed note: the last published round held 71 behind 70, which has closed.
pl_c=$(printf '2026-12-04T22:00:00Z\tmaya\tQueue request: start-now #71 by maya\n2026-12-04T23:00:00Z\tmaya\t<!-- sipnship-proposal {"status":"proposed","units":[],"held":[{"issues":[71],"waitsOn":[70],"areas":[],"why":"Waits for \\"Move the planter list\\" to land"}]} -->\n')
pl_ready=$(printf 'issue\t71\tFix the watering schedule\tstate:ready\tx\t\n')
eq "a start asked for and now free is found, with what landed" "71${dw_t}Fix the watering schedule${dw_t}Move the planter list" "$(plan_freed "$pl_c" "$pl_ready" "")"
eq "not while what it waits for is open" "" "$(plan_freed "$pl_c" "$(printf '%s\nissue\t70\tMove\tstate:in-progress\tx\t\n' "$pl_ready")" "")"
pl_post() { (app_post_log_text() { printf 'log %s %s\n' "$1" "$2" >> "$dw_dir/posted"; }; app_post_note_text() { printf 'note %s %s\n' "$1" "$2" >> "$dw_dir/posted"; }; : > "$dw_dir/posted"; plan_leftovers_post "$@" >/dev/null; cat "$dw_dir/posted"); }
eq "with Auto Drive off the freed note is posted on the drive issue" "1" "$(pl_post 'off 5' "$pl_c" "$pl_ready" "" "" | grep -c '^note 5 "Fix the watering schedule" can start now')"
eq "with Auto Drive on it is not" "" "$(pl_post 'on 5' "$pl_c" "$pl_ready" "" "")"
pl_h=$(hold_reasons "$(printf 'issue\t71\tFix the watering schedule\tstate:ready\tx\tafter #70\nissue\t70\tMove the planter list\tstate:in-progress\tx\t\n')")
eq "a Start now held behind a change is answered with its title" "1" "$(pl_post 'on 5' "$pl_c" "$pl_ready" "$pl_h" "" | grep -cF 'log 5 Queue answer: start-now #71: not-started: it waits for "Move the planter list"')"

# After the move level with main, a moved-aside file found missing is brought back, and two runs at once leave all of them there (#6319).
mv_g="$SUITE_TMP_ROOT/moved-aside-restored"; mkdir -p "$mv_g/origin"
git -C "$mv_g/origin" init -q -b main && git -C "$mv_g/origin" config user.email t@t && git -C "$mv_g/origin" config user.name t
printf 'beds\n' > "$mv_g/origin/beds.txt"; git -C "$mv_g/origin" add -A; git -C "$mv_g/origin" commit -q -m one
git clone -q "$mv_g/origin" "$mv_g/clone" 2>/dev/null
for mv_n in 1 2 3 4 5 6; do printf 'row %s\n' "$mv_n" > "$mv_g/origin/row$mv_n.txt"; printf 'row %s\n' "$mv_n" > "$mv_g/clone/row$mv_n.txt"; done
git -C "$mv_g/origin" add -A; git -C "$mv_g/origin" commit -q -m two
(cd "$mv_g/clone" && checkout_level_with_main >/dev/null 2>&1 & cd "$mv_g/clone" && checkout_level_with_main >/dev/null 2>&1 & wait)
mv_have=0; for mv_n in 1 2 3 4 5 6; do [ "$(cat "$mv_g/clone/row$mv_n.txt" 2>/dev/null)" = "row $mv_n" ] && mv_have=$((mv_have + 1)); done
eq "two runs at once leave every moved-aside file in place" "6" "$mv_have"
rm "$mv_g/clone/row3.txt"
(cd "$mv_g/clone" && checkout_restore_moved "row3.txt" 2>/dev/null)
eq "a moved-aside file found missing is brought back with main's content" "row 3" "$(cat "$mv_g/clone/row3.txt" 2>/dev/null)"
# A Start this next on an issue that is set aside, with no note saying why, is answered in plain words (#7358).
pl_bc=$(printf '2026-12-04T22:00:00Z\tmaya\tQueue request: start-next #72 by maya\n')
pl_bf=$(printf 'issue\t72\tAdd the compost bin\tstate:blocked\tno\t\n')
eq "a start asked for on a set-aside issue is found with a reason" "72${dw_t}it is set aside, and nothing on it says what it needs first" "$(plan_unstartable "$pl_bc" "$pl_bf")"
eq "the answer is posted on the drive issue, with no issue number in its reason" "1" "$(pl_post 'on 5' "$pl_bc" "$pl_bf" "" "" | grep -cF 'log 5 Queue answer: start-next #72: not-started: it is set aside')"
eq "once it is answered nothing more is said" "" "$(plan_unstartable "$(printf '%s\n2026-12-04T22:30:00Z\tsipnship[bot]\tQueue answer: start-next #72: not-started: x\n' "$pl_bc")" "$pl_bf")"
eq "a ready issue is not answered" "" "$(plan_unstartable "$pl_bc" "$(printf 'issue\t72\tAdd the compost bin\tstate:ready\tno\t\n')")"

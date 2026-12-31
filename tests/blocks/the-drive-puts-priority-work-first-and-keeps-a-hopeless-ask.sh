section 'the drive puts priority work first and keeps a hopeless ask-fix quiet (drive)'
. "$root/scripts/drive/priority-lib.sh"
pz_read() { node "$root/scripts/drive/node/settings.mjs" priorities "$1"; }
. "$root/scripts/drive/ask-gate-lib.sh"
. "$root/scripts/drive/done-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/round-lib.sh"
. "$root/scripts/drive/plan-read-lib.sh"
. "$root/scripts/drive/areas-lib.sh"
. "$root/scripts/drive/area-plan-lib.sh"
pz_t=$(printf '\t')
pz_cfg='{"ownerDecisions": ["prices"], "priorities": ["review: it unblocks your reviews", "queue: it makes your rounds faster"], "unitsPerRound": 2}'
eq "the config's priorities are read in order, each with its words" "review${pz_t}it unblocks your reviews
queue${pz_t}it makes your rounds faster" "$(pz_read "$pz_cfg")"
eq "no priorities key, no entries" "" "$(pz_read '{"unitsPerRound": 2}')"
pz_areas="review specs/024/ packages/web/src/review-
queue packages/core/src/queue-
beds packages/web/src/beds-"
pz_guess=$(printf '1\tTint the beds\tpackages/web/src/beds-card.ts\n2\tShow the review drawer\tpackages/web/src/review-drawer.ts\n3\tFaster queue\tpackages/core/src/queue-rows.ts\n4\tWater schedule\tpackages/web/src/beds-water.ts\n')
pz_facts=$(printf 'issue\t1\tTint\tstate:ready\t2026-11-14T00:00:00Z\tb\nissue\t2\tDrawer\tstate:ready\t2026-11-14T00:00:00Z\tb\nissue\t3\tQueue\tstate:ready\t2026-11-14T00:00:00Z\tb\nissue\t4\tWater\tstate:ready,Garden\t2026-11-14T00:00:00Z\tb\n')
pz_pri=$(priority_issues "$(pz_read "$pz_cfg")" "$pz_guess" "$pz_facts" "$pz_areas")
eq "an issue in a priority area gets its entry's place and words, one outside gets none" "2${pz_t}1${pz_t}it unblocks your reviews
3${pz_t}2${pz_t}it makes your rounds faster" "$pz_pri"
eq "a priority can be a label" "4${pz_t}1${pz_t}it matters" "$(priority_issues "$(printf 'garden%sit matters\n' "$pz_t")" "$pz_guess" "$pz_facts" "$pz_areas")"
eq "no priorities, no lines" "" "$(priority_issues '' "$pz_guess" "$pz_facts" "$pz_areas")"
pz_units=$(printf 'unit\t1\tTint the beds\t\tpackages/web/src/beds-card.ts\nunit\t4\tWater schedule\t\tpackages/web/src/beds-water.ts\nunit\t3\tFaster queue\t\tpackages/core/src/queue-rows.ts\nunit\t2\tShow the review drawer\t\tpackages/web/src/review-drawer.ts\n')
pz_round=$(printf 'dispatch 1\tTint\nstop: proposal ready for approval\n')
eq "with priorities the first slots go to the priority areas, the first entry first, each saying why" "dispatch 2${pz_t}Show the review drawer${pz_t}First: it unblocks your reviews
dispatch 3${pz_t}Faster queue${pz_t}First: it makes your rounds faster
defer 2 unit(s): the limit of 2 agents a round is reached (#1, #4)" "$(apply_units "$pz_round" "$pz_units" 2 '' "$pz_pri" | grep -v '^stop:')"
eq "without priorities the order is the plan's own" "dispatch 1${pz_t}Tint the beds
dispatch 4${pz_t}Water schedule" "$(apply_units "$pz_round" "$pz_units" 2 '' '' | grep '^dispatch')"
eq "a fix for main still leads a priority" "dispatch 1${pz_t}Tint the beds${pz_t}First: A fix for a failure on main
dispatch 2${pz_t}Show the review drawer${pz_t}First: it unblocks your reviews" "$(apply_units "$pz_round" "$pz_units" 2 ' 1 ' "$pz_pri" | grep '^dispatch')"
eq "an approved dispatch that went First is not held behind the running round" "dispatch 2${pz_t}Drawer${pz_t}First: it unblocks your reviews
held: 1 dispatch goal(s) wait for the running round (#9) to land" "$(hold_dispatch "$(printf 'dispatch 2\tDrawer\tFirst: it unblocks your reviews\ndispatch 3\tBeds\n')" 9)"
eq "plan.sh reads the config's priorities and hands them to the units" "1 1" "$(cd "$(mktemp -d)" && mkdir .claude && printf '%s' "$pz_cfg" > .claude/project-drive.json && . "$root/scripts/drive/plan-settings-lib.sh" && here="$root/scripts/drive" && plan_settings '' && printf '%s\n' "$priorities" | grep -c "^review${pz_t}") $(grep -c 'priority_issues "$priorities"' "$root/scripts/drive/plan.sh")"
if [ -f "$root/../.claude/project-drive.json" ]; then
  pz_pri_cfg=$(pz_read "$(cat "$root/../.claude/project-drive.json")")
  eq "this project's config names review and speed work first" "review 1 1" "$(printf '%s\n' "$pz_pri_cfg" | head -n 1 | cut -f1) $(printf '%s\n' "$pz_pri_cfg" | grep -c 'it unblocks your reviews' | awk '$1 > 0 { print 1 }') $(printf '%s\n' "$pz_pri_cfg" | grep -c 'it makes your rounds faster' | awk '$1 > 0 { print 1 }')"
fi
if [ -f "$root/../scripts/ci/cross-cutting.txt" ]; then
  # The tests a screen change can break run on the pull request, and a push is refused when one fails.
  eq "the field-meaning test runs on a pull request that changes a screen or core" "1" "$(grep -c 'packages/web/src/\*.*packages/web/test/mote-field-card.test.ts' "$root/../scripts/ci/cross-cutting.txt")"
  eq "the checks job runs the cross-cutting step on a pull request" "1" "$(grep -c 'scripts/ci/cross-cutting.sh' "$root/../.github/workflows/ci.yml")"
  eq "the pull request template says a suite run counts only if nothing changed after it" "1" "$(grep -c 'counts only if nothing changed after it' "$root/../.github/pull_request_template.md")"
fi
# An ask-fix the drive could do nothing about is a hold, not a goal on every tick.
pz_extra=$(printf 'ask-fix 31\tMeasure the soil probe (not marked waiting: no ask in the shape)\nask-fix 32\tPick the label colour (not marked waiting: no ask in the shape)\n')
pz_ff=$(printf 'issue\t31\tMeasure the soil probe\tstate:ready\t2026-11-13T20:00:00Z\tb\nissue\t32\tPick the label colour\tstate:ready\t2026-11-13T21:00:00Z\tb\n')
pz_note=$(mktemp)
printf '31\t2026-11-13T20:00:00Z\n32\t2026-11-13T18:00:00Z\n' > "$pz_note"
eq "an ask-fix tried and unchanged becomes a hold, a changed issue is proposed again" "hold 31${pz_t}Measure the soil probe${pz_t}Its open question is not in the ask shape, and the drive could not put it there; it waits for your answer or for the issue to change
ask-fix 32${pz_t}Pick the label colour (not marked waiting: no ask in the shape)" "$(quiet_ask_fixes "$pz_extra" "$pz_ff" "$pz_note")"
eq "with no note every ask-fix is a goal" "$pz_extra" "$(quiet_ask_fixes "$pz_extra" "$pz_ff" "$pz_note.none")"
# A declined goal is remembered with the issue's updated time (goal-seen.sh): quiet while it is unchanged, proposed again after it changes.
pz_dn=$(mktemp)
printf 'ask-owner\t31\t2026-11-13T20:00:00Z\nmark-waiting\t32\t2026-11-13T18:00:00Z\n' > "$pz_dn"
pz_goals=$(printf 'ask-owner 31\tMeasure the soil probe (decides pricing)\nmark-waiting 32\tPick the label colour (a question to the owner is open)\ndispatch 33\tWater the beds\n')
eq "a declined goal on an unchanged issue is not printed again, a changed issue's is" "hold 31${pz_t}Measure the soil probe (decides pricing)${pz_t}The drive read this issue and declined ask-owner for it; it is proposed again when the issue changes
mark-waiting 32${pz_t}Pick the label colour (a question to the owner is open)
dispatch 33${pz_t}Water the beds" "$(quiet_declined_goals "$pz_goals" "$pz_ff" "$pz_dn")"
eq "with nothing declined every goal is printed" "$pz_goals" "$(quiet_declined_goals "$pz_goals" "$pz_ff" "$pz_dn.none")"
eq "plan.sh reads the declined note, and goal-seen.sh writes it" "1 1" "$(grep -c 'quiet_declined_goals "$round" "$facts" .scratch/drive/declined.tsv' "$root/scripts/drive/plan.sh") $(grep -c 'declined.tsv' "$root/scripts/drive/goal-seen.sh" | awk '$1 > 0 { print 1 }')"
# A goal already found done (the release landed, the issue closed) is
# dropped from the approved list the first time, with one line saying so;
# without this it is carried from the same static proposal and reply and
# skipped again, in silence or noise, every round after (#2052).
pd_goals=$(printf 'release 0.43.44 (1 plugin commit unreleased)\nset-aside 2018 Tune the trellis (red 3 times)\ndispatch 33\tWater the beds\n')
eq "a goal already recorded as done is dropped, the others pass" "release 0.43.44 (1 plugin commit unreleased)
dispatch 33${pz_t}Water the beds" "$(drop_done_goals "$pd_goals" "$(printf 'set-aside 2018 Tune the trellis (red 3 times)\n')")"
eq "with nothing recorded done every goal passes" "$pd_goals" "$(drop_done_goals "$pd_goals" "")"
eq "approval.sh reads the done record, and goal-done.sh writes it" "1 1" "$(grep -c 'drop_done_goals "\$approved" "\$(cat .scratch/drive/done.tsv' "$root/scripts/drive/approval.sh") $(grep -c 'done.tsv' "$root/scripts/drive/goal-done.sh" | awk '$1 > 0 { print 1 }')"
eq "a withdrawn ask ends the question, as an answer does" "yes" "$(ask_answered '- q r')"
eq "the answer line is found with markdown around it" "1" "$(grep -c 'Builder answer:\[ \*_\]\*' "$root/scripts/drive/ask-gate-lib.sh")"
pz_round2=$(printf 'dispatch 31\tMeasure the soil probe\nstop: proposal ready for approval\n')
eq "a quiet ask-fix alone leaves nothing to approve, and still keeps the issue out of dispatch" "hold 31${pz_t}Measure the soil probe${pz_t}Its open question is not in the ask shape, and the drive could not put it there; it waits for your answer or for the issue to change
stop: proposal ready for approval" "$(add_owner_goals "$pz_round2" "$(printf 'ask-fix 31\tMeasure the soil probe (not marked waiting: x)\n')" "$pz_ff" "$pz_note")"
eq "ask-fix-seen.sh records the issue and its updated time" "1" "$(grep -c 'updated_at' "$root/scripts/drive/ask-fix-seen.sh")"
eq "plan.sh keeps an ask-fix already tried quiet" "1" "$(grep -c 'add_owner_goals "$round" "$extra" "$facts" .scratch/drive/ask-fix.txt' "$root/scripts/drive/plan.sh")"
eq "the skill gives the drive its own action for an ask-fix nobody can reach" "1 1" "$(grep -c 'ask-fix-seen.sh' "$root/skills/project-drive/SKILL.md" | awk '$1 > 0 { print 1 }') $(grep -c 'A scheduled tick has no such agent' "$root/skills/project-drive/SKILL.md")"
# The plan says what it is reading while it reads.
eq "the plan prints a progress line on stderr, never on stdout" "plan: reading pull request 5" "$(plan_say 'reading pull request 5' 2>&1 >/dev/null)"
eq "plan.sh says what it has read" "1 1" "$(grep -c 'plan_say "read the board' "$root/scripts/drive/plan.sh") $(grep -c 'plan_say "reading pull request' "$root/scripts/drive/pr-read-lib.sh")"
eq "the answers reader is bounded and says why" "1" "$(grep -c 'timeout 90' "$root/scripts/drive/answers.sh")"

# A broad shared folder joins no issues, a bundle has a size limit, and a partly landed issue is a hold (#1891, #1926).
bu_ready=""; bu_i=0
for bu_f in docs/mission.md docs/plan.md docs/decisions/a.md docs/mission.md docs/plan.md docs/decisions/b.md docs/mission.md docs/plan.md docs/decisions/c.md docs/mission.md docs/plan.md docs/decisions/d.md; do
  bu_i=$((bu_i + 1)); bu_ready="${bu_ready}$((500 + bu_i))${pz_t}Rooftop garden note $bu_i${pz_t}${bu_f}
"
done
bu_areas='garden-docs docs/ specs/040-docs/
beds specs/031-beds/ src/beds/'
bu_units=$(plan_units "$bu_ready" '')
eq "twelve issues naming the docs folder and nothing else in common are twelve units, never one" "12 0" "$(printf '%s\n' "$bu_units" | grep -c '^unit') $(printf '%s\n' "$bu_units" | awk -F'\t' '$1 == "unit" && split($2, q, " ") > 1' | wc -l | tr -d ' ')"
bu_areaunits=$(area_units "$bu_areas" "$bu_units" '' '')
eq "and the area that holds the docs folder does not join them either" "12" "$(printf '%s\n' "$bu_areaunits" | grep -c '^unit')"
bu_seven=$(printf '1\tA\tsrc/beds/a.ts\n2\tB\tsrc/beds/a.ts\n3\tC\tsrc/beds/a.ts\n4\tD\tsrc/beds/a.ts\n5\tE\tsrc/beds/a.ts\n6\tF\tsrc/beds/a.ts\n7\tG\tsrc/beds/a.ts\n')
eq "seven issues in one file are a bundle of four and the rest" "1 2 3 4|5 6 7" "$(plan_units "$bu_seven" '' | awk -F'\t' '$1 == "unit" { print $2 }' | paste -sd'|' -)"
eq "past the limit an area bundle stops at four too" "4" "$(area_units "$bu_areas" "$(printf 'unit\t1\tA\t\tsrc/beds/a.ts\nunit\t2\tB\t\tsrc/beds/b.ts\nunit\t3\tC\t\tsrc/beds/c.ts\nunit\t4\tD\t\tsrc/beds/d.ts\nunit\t5\tE\t\tsrc/beds/e.ts\n')" '' '' | awk -F'\t' '$1 == "unit" { n = split($2, q, " "); if (n > m) m = n } END { print m }')"
eq "a spec folder still joins issues" "1" "$(plan_units "$(printf '1\tA\tspecs/040-docs/,specs/040-docs/a.md\n2\tB\tspecs/040-docs/,specs/040-docs/b.md\n')" '' | grep -c '^unit')"
eq "a unit's areas are read in one process, whatever its files" "beds,garden-docs" "$(unit_areas "$bu_areas" 'src/beds/a.ts,docs/x.md,notes/x.txt')"
eq "plan.sh reads no issue as partly landed and bounds the comment reads" "0 1" "$(grep -c 'partly' "$root/scripts/drive/plan.sh") $(grep -c 'plan_left_until=' "$root/scripts/drive/plan.sh")"

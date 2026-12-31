section 'the plan reads areas like publish-round, and no second release (drive)'
. "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/hold-reasons-lib.sh"
da_list=$(cat "$fx/drive-areas/areas.txt")
da_facts=$(cat "$fx/drive-areas/facts.tsv")
da_t=$(printf '\t')
da_titles=$(printf '301\tWater the beds\n402\tWater the beds on a timer\n403\tTint the beds by sun\n404\tFix the schedule page\n405\tTune the build\n')
# A running unit owns the watering area; the ready ones in it wait behind it, as publish-round.sh would insist.
eq "an issue in the area a running unit owns is a hold naming that unit, not a dispatch" "hold${da_t}402${da_t}Water the beds on a timer${da_t}After: Water the beds [area: watering] (after: 301)
unit${da_t}403${da_t}Tint the beds by sun${da_t}${da_t}src/beds/tint.ts" "$(area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\nunit\t403\tTint the beds by sun\t\tsrc/beds/tint.ts\n')" "$(printf '301\twatering\n')" "$da_titles")"
eq "the plan's output then passes publish-round's own area check" "" "$(area_problem "$(round_areas "$da_list" "$(printf 'unit: 403 | areas: src/beds/tint.ts\nhold: 402 | after: 301 | areas: src/water/timer.ts\n')")" "$(printf '301\twatering\n')")"
eq "a unit that is part of the running unit is left alone" "unit${da_t}301${da_t}Water the beds${da_t}${da_t}src/water/a.ts" "$(area_units "$da_list" "$(printf 'unit\t301\tWater the beds\t\tsrc/water/a.ts\n')" "$(printf '301\twatering\n')" "$da_titles")"
eq "two ready issues in one area become one unit" "unit${da_t}402 404${da_t}Water the beds on a timer | Fix the schedule page${da_t}both change the watering area${da_t}src/water/timer.ts,src/schedule.ts" "$(area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\nunit\t404\tFix the schedule page\t\tsrc/schedule.ts\n')" '' "$da_titles")"
eq "two ready issues in the tooling area become one unit" "unit${da_t}405 406${da_t}Tune the build | Fix the scripts${da_t}both change the tooling area${da_t}ci/a.sh,scripts/b.sh" "$(area_units "$da_list" "$(printf 'unit\t405\tTune the build\t\tci/a.sh\nunit\t406\tFix the scripts\t\tscripts/b.sh\n')" '' "$da_titles")"
eq "three issues a partial landing returned to Ready, one area, come out as one unit" "unit${da_t}402 404 407" "$(area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\nunit\t404\tFix the schedule page\t\tsrc/schedule.ts\nunit\t407\tShow the next watering\t\tsrc/water/next.ts\n')" '' "$da_titles" | cut -f1,2)"
dab_list=$(printf 'watering src/water/\nbeds src/beds/\nsun src/sun/\n')
dab_out=$(PLAN_BROAD_AREAS=2 area_units "$dab_list" "$(printf 'unit\t410\tTidy the app\t\tsrc/\nunit\t411\tWater the beds\t\tsrc/water/t.ts\n')" '' '')
eq "a unit that names no files and guesses every area is held alone, with its reason" "yes" "$(printf '%s\n' "$dab_out" | grep -q "^hold${da_t}410${da_t}Tidy the app${da_t}Its files are not known" && echo yes)"
eq "a hold says the folders it names are too wide, and which (#3464)" "yes" "$(printf '%s\n' "$dab_out" | grep -q "^hold${da_t}410${da_t}Tidy the app${da_t}Its files are not known: the folders it names are too wide to place (src/)" && echo yes)"
eq "a hold with no files at all says it names none (#3464)" "yes" "$(PLAN_BROAD_AREAS=2 area_units "$dab_list" "$(printf 'unit\t412\tTidy the roof\t\tsrc/water/t.ts,src/beds/t.ts,src/sun/t.ts\n')" '' '' | grep -q "^hold${da_t}412${da_t}Tidy the roof${da_t}Its files are not known: it names none" && echo yes)"
eq "the rest of the round still publishes as a unit" "unit${da_t}411" "$(printf '%s\n' "$dab_out" | grep '^unit' | cut -f1,2)"
eq "units in different areas stay apart" "2" "$(area_units "$da_list" "$(printf 'unit\t402\tWater\t\tsrc/water/t.ts\nunit\t403\tTint\t\tsrc/beds/t.ts\n')" '' "$da_titles" | grep -c '^unit')"
eq "with no areas list the lines pass unchanged" "unit${da_t}402${da_t}Water${da_t}${da_t}x" "$(area_units '' "$(printf 'unit\t402\tWater\t\tx\n')" "$(printf '301\twatering\n')" '')"
eq "a hold line passes through" "hold${da_t}9${da_t}Seeds${da_t}After: Pots" "$(area_units "$da_list" "$(printf 'hold\t9\tSeeds\tAfter: Pots\n')" '' '')"
eq "plan.sh reads the running units' areas and plans by area" "1 1" "$(grep -c 'running_units "' "$root/scripts/drive/plan.sh") $(grep -c 'area_units "$areas_text"' "$root/scripts/drive/plan.sh")"
. "$root/scripts/drive/plan-holds-lib.sh"
dp_cm='x <!-- sipnship-proposal {"status":"started","units":[{"issues":[300],"areas":["watering"]}],"held":[]} -->'
dp_unit=$(printf 'unit	402	Water the beds on a timer		src/water/timer.ts
')
# The plan freed unit 300 (nobody on it), so run_units is empty; publish still counts it from the label, so the plan holds 402 itself.
dp_snap=$(printf 'issue	300	Water the beds	in-progress
')
eq "a unit publish counts as running, that the plan freed, holds a ready unit in its area instead of a refusal" "hold${da_t}402${da_t}Water the beds on a timer${da_t}After: Water the beds [area: watering] (after: 300)" "$(hold_for_publish_view "$da_list" "$dp_unit" "$dp_cm" "$dp_snap" '' "$(printf '300	Water the beds
')")"
eq "a unit the plan also counts as running is left to its own hold" "unit${da_t}402${da_t}Water the beds on a timer${da_t}${da_t}src/water/timer.ts" "$(hold_for_publish_view "$da_list" "$dp_unit" "$dp_cm" "$dp_snap" "$(printf '300	watering
')" '')"
eq "with no unit running the units pass unchanged" "$dp_unit" "$(hold_for_publish_view "$da_list" "$dp_unit" '' '' '' '')"
# A file on no area never hides the areas of the others, so a unit beside a running unit is a hold, not a start the publisher refuses (areas file: Maya's rooftop-garden app).
eq "a file on no area is left out, the others still name their areas" "watering,beds" "$(unit_areas "$da_list" 'src/water/timer.ts,notes/loose.txt,src/beds/tint.ts')"
eq "files on no area at all name none" "" "$(unit_areas "$da_list" 'notes/loose.txt')"
eq "a bare folder name is not a prefix of every area path under it" "" "$(unit_areas "$da_list" 'src')"
eq "a folder with its trailing slash still places a file under it" "beds" "$(unit_areas "$da_list" 'src/beds/')"
eq "two ready issues, one with a file on no area, beside a running unit: two holds, no start" "hold${da_t}402${da_t}Water the beds on a timer${da_t}After: Water the beds [area: watering] (after: 301)
hold${da_t}404${da_t}Fix the schedule page${da_t}After: Water the beds [area: watering] (after: 301)" "$(area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tnotes/loose.txt,src/water/timer.ts\nunit\t404\tFix the schedule page\t\tsrc/schedule.ts\n')" "$(printf '301\twatering\n')" "$da_titles")"
eq "two ready issues in one area with none running are one bundle" "1" "$(area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tnotes/loose.txt,src/water/timer.ts\nunit\t404\tFix the schedule page\t\tsrc/schedule.ts\n')" '' "$da_titles" | grep -c '^unit')"
# An issue that lists its files is never held, or bundled with another, by area alone: areas decide
# holds only for an issue with no file list (#2452). PLAN_LISTED (as plan_units already reads it)
# names the issues whose first line lists their files.
eq "without a file list, a ready issue in the running unit's area is held" "hold${da_t}402${da_t}Water the beds on a timer${da_t}After: Water the beds [area: watering] (after: 301)" "$(area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\n')" "$(printf '301\twatering\n')" "$da_titles")"
eq "the same issue, with a file list, is never held by area alone" "unit${da_t}402${da_t}Water the beds on a timer${da_t}${da_t}src/water/timer.ts" "$(PLAN_LISTED=402 area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\n')" "$(printf '301\twatering\n')" "$da_titles")"
eq "two listed issues in one area with no shared file stay two units, not one bundle" "2" "$(PLAN_LISTED='402 404' area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\nunit\t404\tFix the schedule page\t\tsrc/schedule.ts\n')" '' "$da_titles" | grep -c '^unit')"
eq "one listed and one guessed issue sharing only an area are still two units" "2" "$(PLAN_LISTED='402' area_units "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\nunit\t404\tFix the schedule page\t\tsrc/schedule.ts\n')" '' "$da_titles" | grep -c '^unit')"
# apply_units can still fill a round with two dispatches that share one area (an asked-for unit and a
# priority unit, say, both in "queue"), which publish-round.sh refuses outright; the plan holds the
# later one behind the earlier instead, so its round always publishes (#2136).
da_round=$(printf 'dispatch 402\tWater the beds on a timer\ndispatch 403\tTint the beds by sun\nstop: proposal ready for approval\n')
da_units=$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\nunit\t403\tTint the beds by sun\t\tsrc/water/other.ts\n')
eq "two dispatches in one area: the later holds behind the earlier" "dispatch 402${da_t}Water the beds on a timer
hold 403${da_t}Tint the beds by sun${da_t}After: Water the beds on a timer [area: watering] (after: 402)
stop: proposal ready for approval" "$(dispatch_area_holds "$da_round" "$da_units" "$da_list")"
da_units2=$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\nunit\t403\tTint the beds by sun\t\tsrc/beds/tint.ts\n')
eq "two dispatches in different areas both keep their place" "$da_round" "$(dispatch_area_holds "$da_round" "$da_units2" "$da_list")"
eq "with no areas list the round passes unchanged" "$da_round" "$(dispatch_area_holds "$da_round" "$da_units" '')"
# A round of a dozen issues that each list their files, across areas: no hold's reason is an area; a hold names the file shared (#2535).
da_big_units=""; da_big_round=""
for da_i in 1 2 3 4 5 6 7 8 9 10 11 12; do
  case $da_i in 1|2|3) da_f="src/water/part$da_i.ts";; 4|5|6) da_f="src/beds/part$da_i.ts";; *) da_f="src/schedule/part$da_i.ts";; esac
  [ $da_i = 6 ] && da_f="src/beds/part5.ts"
  da_big_units="${da_big_units}unit	50$da_i	Garden task $da_i		$da_f
"
  da_big_round="${da_big_round}dispatch 50$da_i	Garden task $da_i
"
done
da_big=$(PLAN_LISTED="501 502 503 504 505 506 507 508 509 5010 5011 5012" dispatch_area_holds "$da_big_round" "$da_big_units" "$da_list")
eq "a dozen listed issues across areas: no hold's reason is an area" "0" "$(printf '%s\n' "$da_big" | grep '^hold' | grep -c '\[area:')"
eq "the one pair that lists a file in common is held, naming the file" "hold 506${da_t}Garden task 6${da_t}After: Garden task 5 [shares: src/beds/part5.ts] (after: 505)" "$(printf '%s\n' "$da_big" | grep '^hold')"
eq "a listed unit is never held by held_area_holds by area alone" "unit${da_t}402${da_t}Water the beds on a timer${da_t}${da_t}src/water/timer.ts" "$(PLAN_LISTED=402 held_area_holds "$da_list" "$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\n')" "$(printf '301\t\twatering\n')" "$(printf '301\t301\n')" "$da_titles")"
. "$root/scripts/drive/propose-lib.sh"
da_fixed=$(dispatch_area_holds "$da_round" "$da_units" "$da_list")
da_rf=$(round_file "$da_fixed" "$da_units" "$da_list" "$(printf '402\n403\n')" "")
eq "the fixed round's own hold names what it waits on, and publish-round's area check passes it" "" "$(area_problem "$(round_areas "$da_list" "$da_rf")" "")"
# round_file carries PLAN_LISTED into "listed: yes" on a unit whose every issue lists its own files,
# so publish-round's area check and the approval step's join check trust that list too (#2452).
da_one_unit=$(printf 'dispatch 402\tWater the beds on a timer\nstop: x\n')
da_one_units=$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/water/timer.ts\n')
eq "a unit whose issue lists its files is marked listed: yes" "unit: 402 | areas: watering | listed: yes" "$(PLAN_LISTED=402 round_file "$da_one_unit" "$da_one_units" "$da_list" "$(printf '402\n')" "" | grep '^unit:')"
eq "the same unit, guessed, carries no listed field" "unit: 402 | areas: watering" "$(round_file "$da_one_unit" "$da_one_units" "$da_list" "$(printf '402\n')" "" | grep '^unit:')"
# A Touches line of spec folders plus a mocks folder the areas file lists only in part: the unit sits in the areas it does know, and the plan names the path no area holds (#3399).
da_pl_list=$(printf 'watering\tspecs/001-water/ design/mocks/water/Timer\nbeds\tspecs/002-beds/\n')
da_pl_round=$(printf 'dispatch 410\tWater and beds\nstop: x\n')
da_pl_units=$(printf 'unit\t410\tWater and beds\t\tspecs/001-water/,specs/002-beds/,design/mocks/water/Tank/\n')
da_pl_unit=$(PLAN_LISTED=410 round_file "$da_pl_round" "$da_pl_units" "$da_pl_list" "$(printf '410\n')" "" | grep '^unit:')
eq "a Touches line of known spec folders places the unit in each of their areas" "1" "$(printf '%s\n' "$da_pl_unit" | grep -c 'areas: watering, beds')"
eq "the one mocks folder no area holds is named, with the areas file as the place to add it" "1" "$(printf '%s\n' "$da_pl_unit" | grep -c 'No area holds design/mocks/water/Tank/: add it to .claude/areas.txt')"
da_pl_none=$(PLAN_LISTED=410 round_file "$da_pl_round" "$(printf 'unit\t410\tWater and beds\t\tdesign/mocks/water/Tank/\n')" "$da_pl_list" "$(printf '410\n')" "" | grep '^unit:')
eq "a unit whose every path is in no area says which path, not only areas: none" "unit: 410 | why: No area holds design/mocks/water/Tank/: add it to .claude/areas.txt | areas: none | listed: yes" "$da_pl_none"
eq "a unit with every path placed gains no such line" "0" "$(PLAN_LISTED=410 round_file "$da_pl_round" "$(printf 'unit\t410\tWater\t\tspecs/001-water/\n')" "$da_pl_list" "$(printf '410\n')" "" | grep -c 'No area holds')"
# A unit marked "listed: yes" is never refused for sharing an area alone, with another unit of the
# round or with a running unit (#2452): the published area check holds to the same rule area_units does.
eq "two units sharing an area, one listed, pass the area check that would otherwise refuse them" "" "$(area_problem "$(round_areas "$da_list" "$(printf 'unit: 402 | areas: watering | listed: yes\nunit: 404 | areas: watering\n')")" "")"
eq "neither marked listed, the same two units are refused" "1" "$(area_problem "$(round_areas "$da_list" "$(printf 'unit: 402 | areas: watering\nunit: 404 | areas: watering\n')")" "" | grep -c 'are two units in one area')"
eq "a listed unit sharing the running unit's area passes too" "" "$(area_problem "$(round_areas "$da_list" "$(printf 'unit: 402 | areas: watering | listed: yes\n')")" "$(printf '301\twatering\n')")"
eq "the same unmarked unit is refused for sharing the running unit's area" "1" "$(area_problem "$(round_areas "$da_list" "$(printf 'unit: 402 | areas: watering\n')")" "$(printf '301\twatering\n')" | grep -c 'is in the area watering, which the running unit')"
# A green pull request held for the builder's read is not landing and never counts toward a drain (spec 010).
. "$root/scripts/drive/plan-green-lib.sh"
hl_snap=$(printf 'pr\t41\tWater the beds\tgreen\tmergeable\tapp\t0\tno\tno\tno\tnone\npr\t42\tTint the beds\tgreen\tmergeable\tapp\t0\tyes\tno\tno\tnone\n')
hl_round=$(propose_round "$hl_snap" 2 4 2)
hl_all=$(held_green_line "$(landing_goals "$hl_round" "$(printf '41\t3\n')" 15 '' '' 42)" "$hl_snap")
eq "a free green pull request is landing; the held one is not on that line" "landing 41: green; the queue lands them, and a drain is proposed if they sit 15 minutes" "$(printf '%s\n' "$hl_all" | grep '^landing')"
eq "the held green pull request has a line of its own" "held 42: green, waiting for the builder's read" "$(printf '%s\n' "$hl_all" | grep '^held')"
hl_only=$(propose_round "$(printf 'pr\t42\tTint the beds\tgreen\tmergeable\tapp\t0\tyes\tno\tno\tnone\n')" 2 4 2)
hl_only=$(landing_goals "$hl_only" "$(printf '42\t40\n')" 15 '' '' 42)
eq "only held ones: no drain is proposed however long they sit" "0" "$(held_green_line "$hl_only" "$(printf 'pr\t42\tTint the beds\tgreen\tmergeable\tapp\t0\tyes\tno\tno\tnone\n')" | grep -c '^drain')"
eq "one held and one free green pull request, both past 15 minutes: the drain names the free one alone" "drain 41${da_t}(green for 30 minutes; one drain lands them)" "$(landing_goals "$hl_round" "$(printf '41\t30\n42\t30\n')" 15 '' '' 42 | grep '^drain')"
eq "a held pull request is named once, as held, never as busy or hold" "1 0" "$(say_every_pr "$hl_all" "$hl_snap" | grep -c '^held') $(say_every_pr "$hl_all" "$hl_snap" | grep -c '^hold 42')"
eq "the held line is information, not a numbered goal" "held 42: green, waiting for the builder's read" "$(number_proposal "$hl_all" | grep '^held')"
# A deferred issue in a running unit's area waits on that unit.
da_round=$(printf 'dispatch 1\tWater the beds\ndefer 2 unit(s): the limit of 1 agent a round is reached (#402, #403 #404)\nstop: proposal ready\n')
eq "a deferred unit in a running unit's area is held after that unit; the rest wait for a runner" "hold: 402 | after: 301 | why: Its area, watering, is owned by the running unit
hold: 403 404 | why: The limit of 1 agent a round is reached; it starts as soon as one finishes" "$(deferred_holds "$da_round" "$(printf '301\twatering\n')" "$(printf '402\twatering\n403\tbeds\n')")"
# An open release pull request means no second release.
eq "an open pull request that bumps the plugin to that version carries the release" "410" "$(open_release_pr "$da_facts" "$(printf '410\tno\t401\n')" 0.7.3)"
eq "so does one that only closes the release issue" "410" "$(open_release_pr "$(printf 'issue\t401\tPlugin 0.7.3\tstate:ready\tx\tbody\npr\t410\tCarry it\tSUCCESS\tMERGEABLE\tcarry\tsrc/a.ts\n')" "$(printf '410\tno\t401\n')" 0.7.3)"
eq "a version that only starts the same carries none" "" "$(open_release_pr "$da_facts" '' 0.7.30)"
eq "no open pull request for it means the release stands" "" "$(open_release_pr "$(printf 'pr\t411\tTidy the bed map\tPENDING\tMERGEABLE\ttidy\tsrc/beds/map.ts\n')" '' 0.7.3)"
eq "plan.sh drops the release goal while one is open" "1" "$(grep -c 'release_proposal "$facts" "$pull_links"' "$root/scripts/drive/plan.sh")"
# A ready issue that names no file is placed, or held, never dispatched blind (areas file: Maya's rooftop-garden app).
eq "an issue with no path is placed by the area its title says" "src/water/" "$(title_area_files 'The watering page forgets the last schedule' 'watering   src/water/ src/schedule.ts
beds       src/beds/')"
eq "a hyphenated area name is read as words" "design/tokens.json" "$(title_area_files 'Fix the design system palette' 'design-system   design/tokens.json design/generated/')"
eq "a title that says no area is not placed" "" "$(title_area_files 'Tidy up the readme' "$(cat "$fx/drive-areas/areas.txt")")"
eq "a word inside another word is not an area" "" "$(title_area_files 'Bedside manner' 'beds   src/beds/')"
da_nopath=$(printf '501\tTidy up the readme\t\n')
da_unit=$(plan_units "$da_nopath" "")
eq "with a unit running, an issue whose area is unknown is a hold that says so, not a dispatch" "hold${da_t}501${da_t}Tidy up the readme${da_t}Its area is not known: it names no file or area, and \"Water the beds\" is running. The agent's turn: name its files on its first line to place it (after: 301)" "$(unplaced_holds "$da_unit" "$da_nopath" "$(printf '301\twatering\n')" "$da_titles")"
eq "with nothing running it passes as it came" "$da_unit" "$(unplaced_holds "$da_unit" "$da_nopath" '' "$da_titles")"
da_mixed=$(printf '501\tTidy up the readme\t\n402\tWater the beds on a timer\tsrc/water/timer.ts\n')
eq "an issue with files is left alone beside it" "unit${da_t}402" "$(unplaced_holds "$(plan_units "$da_mixed" '')" "$da_mixed" "$(printf '301\twatering\n')" "$da_titles" | grep '^unit' | cut -f1,2)"
eq "an unplaced issue's hold says whose turn it is, in plain words" "1" "$(unplaced_holds "$da_unit" "$da_nopath" "$(printf '301\twatering\n')" "$da_titles" | grep -c "The agent's turn: name its files on its first line")"
eq "an issue whose only change waits for the builder's read says so, never that it names no file" "hold${da_t}501${da_t}Tidy up the readme${da_t}Its pull request (#77) is held for your read; no agent is started on it" "$(unplaced_holds "$da_unit" "$da_nopath" "$(printf '301\twatering\n')" "$da_titles" "$(held_pull_of_issues "$(printf '77\tyes\t501\n78\tno\t502\n')")")"
eq "only an issue of a held pull request is mapped to it" "501	77" "$(held_pull_of_issues "$(printf '77\tyes\t501\n78\tno\t502\n')")"
# #6529: an issue whose files are all on no area (a test named without its folder) is a hold an agent is sent to name, never a
# dispatch the approval step holds on every look while a unit runs.
. "$root/scripts/drive/name-files-lib.sh"; . "$root/scripts/drive/round-lib.sh"
da_off_g=$(printf '520\tShow the tank level\ttests/blocks/tank.sh\n')
da_off=$(unplaced_holds "$(printf 'unit\t520\tShow the tank level\t\ttests/blocks/tank.sh\n')" "$da_off_g" "$(printf '301\twatering\n')" "$da_titles" "" "$da_list")
eq "with a unit running, an issue whose files no area holds is a hold naming them" "hold${da_t}520${da_t}Show the tank level${da_t}Its area is not known: no area holds the files it names (tests/blocks/tank.sh), and \"Water the beds\" is running. The agent's turn: name its files by their whole path on its first line to place it (after: 301)" "$da_off"
eq "an agent is then proposed to name its files" "name-files 520" "$(name_files_goals "$(apply_units "$(printf 'stop: x\n')" "$da_off" 9999 "" "" "")" 4 0 "" "" | grep '^name-files' | cut -f1)"
eq "one file in an area keeps it a unit" "unit${da_t}520" "$(unplaced_holds "$(printf 'unit\t520\tShow the tank level\t\ttests/blocks/tank.sh,src/water/tank.ts\n')" "$(printf '520\tShow the tank level\ttests/blocks/tank.sh,src/water/tank.ts\n')" "$(printf '301\twatering\n')" "$da_titles" "" "$da_list" | cut -f1,2)"
eq "with nothing running it is still a unit, which nothing holds" "unit${da_t}520" "$(unplaced_holds "$(printf 'unit\t520\tShow the tank level\t\ttests/blocks/tank.sh\n')" "$da_off_g" '' "$da_titles" "" "$da_list" | cut -f1,2)"
eq "plan.sh hands unplaced_holds the areas list" "1" "$(grep -c 'unplaced_holds "$units" "$guesses" "$run_units" "$issue_titles" "$(held_pull_of_issues "$pull_links")" "$areas_text"' "$root/scripts/drive/plan.sh")"
# A path past the 300th character places the issue (#2273): the board carries the paths of the whole text beside the short text.
pp_body="$(printf 'What happened %.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25) and nothing here names a place."
pp_paths="plugin/scripts/drive/,specs/023-drive-on-work"
eq "the short text alone names no path" "" "$(guess_files "Fix the plan $(printf '%s' "$pp_body" | cut -c1-300)" '' '')"
eq "the paths field places it by a path past the 300th character" "plugin/scripts/drive/,specs/023-drive-on-work/" "$(guess_files "Fix the plan $(printf '%s' "$pp_body" | cut -c1-300) $pp_paths" '' '')"
eq "the board reading carries the paths field from the whole text, and the plan reads it" "1 2 1" "$(grep -c 'PATHS(comma separated)' "$root/hooks/scripts/board-now.sh") $(grep -c 'guess_files(text, mocks, past)' "$root/scripts/drive/plan-ready-lib.sh") $(grep -c 'held_pull_of_issues' "$root/scripts/drive/plan.sh")"
eq "plan.sh places by title and holds the unplaced" "1 1" "$(grep -c 'title_area_files(title " " body, areas)' "$root/scripts/drive/plan-ready-lib.sh") $(grep -c 'unplaced_holds "$units"' "$root/scripts/drive/plan.sh")"
# A held issue in two areas, and a ready issue in the second: the plan holds the newcomer behind the held one, and the round built from the plan's own lines publishes (#1894).
hh_c="2026-11-17T10:00:00Z${da_t}maya-drive${da_t}<!-- sipnship-proposal {\"status\":\"started\",\"units\":[{\"issues\":[301],\"areas\":[\"watering\"]}],\"held\":[{\"issues\":[410],\"waitsOn\":[301],\"areas\":[\"beds\",\"tooling\"],\"why\":\"Waits on the watering change\"}]} -->"
hh_titles=$(printf '301\tWater the beds\n410\tTint the beds by sun\n411\tTune the build\n')
hh_hold=$(published_holds "$hh_c" "$(printf 'issue\t301\tWater the beds\tstate:in-progress\tx\nissue\t410\tTint the beds by sun\tstate:ready\tx\nissue\t411\tTune the build\tstate:ready\tx\n')" '')
eq "the held entry's issues, waits and areas are read from the last round" "410${da_t}301${da_t}beds,tooling" "$(published_held_areas "$hh_c")"
hh_out=$(held_area_holds "$da_list" "$(printf 'unit\t411\tTune the build\t\tci/a.sh\n')" "$(published_held_areas "$hh_c")" "$hh_hold" "$hh_titles")
eq "a ready issue in an area a held issue names is a hold behind the held issue, never a dispatch" "hold${da_t}411${da_t}Tune the build${da_t}After: Tint the beds by sun [area: tooling] (after: 410)" "$hh_out"
eq "the round built from those lines publishes without a refusal" "" "$(area_problem "$(round_areas "$da_list" "$(printf 'hold: 410 | after: 301 | areas: src/beds/tint.ts,ci/a.sh\nhold: 411 | after: 410 | areas: ci/a.sh\n')")" "$(printf '301\twatering\n')")"
eq "a ready issue in another area still starts" "unit${da_t}412${da_t}Water${da_t}${da_t}src/water/t.ts" "$(held_area_holds "$da_list" "$(printf 'unit\t412\tWater\t\tsrc/water/t.ts\n')" "$(published_held_areas "$hh_c")" "$hh_hold" "$hh_titles")"
eq "plan.sh reads the held round's areas" "1" "$(grep -c 'held_area_holds "$areas_text"' "$root/scripts/drive/plan.sh")"
# Plugin and CI work is one unit, however each issue names its files or speaks of them.
pb_guesses=$(printf '1437\tFix the plan\t%s\n1431\tFix the round\t%s\n1440\tFix the summary\t%s\n' "$(guess_files 'Where: plugin/scripts/drive/plan.sh' '' '')" "$(guess_files 'Where: plugin/tests/run.sh and plugin/scripts/drive/round-lib.sh' '' '')" "$(guess_files 'The drive'"'"'s plan says a summary is due' '' '')")
eq "two plugin issues naming different plugin files, and one that only speaks of the drive's plan, are one unit" "unit${da_t}1437 1431 1440${da_t}Fix the plan | Fix the round | Fix the summary${da_t}all 3 are plugin or CI work, which shares one test suite" "$(plan_units "$pb_guesses" '' | cut -f1-4)"
# A listed issue's own files are never credited with an unrelated issue's broad guess merely because
# both carry the synthetic @tooling tag (#3104): reproduces #3102's shape, where a 2-path listed issue
# was merged with two genuinely file-less issues under @tooling alone and so held as "files not known"
# for a guess that was never its own.
tm_ready=$(printf '3102\tFix the plan\tplugin/scripts/drive/plan.sh,plugin/scripts/drive/approval.sh\n3096\tFix the budget\tscripts/ci/one.sh\n3093\tFix the wake\t.github/workflows/two.yml\n')
tm_out=$(PLAN_LISTED=3102 plan_units "$tm_ready" '')
eq "a listed issue's own 2-file guess stays its own unit, not merged with unlisted tooling issues" "unit${da_t}3102${da_t}Fix the plan${da_t}${da_t}plugin/scripts/drive/plan.sh,plugin/scripts/drive/approval.sh" "$(printf '%s\n' "$tm_out" | awk -F'\t' '$2 == "3102"')"
eq "the two unlisted issues still bundle with each other on the shared test suite" "unit${da_t}3096 3093${da_t}Fix the budget | Fix the wake${da_t}both are plugin or CI work, which shares one test suite${da_t}scripts/ci/one.sh,.github/workflows/two.yml" "$(printf '%s\n' "$tm_out" | awk -F'\t' '$2 == "3096 3093"')"
eq "so the whole plan is two units, not one spanning all three" "2" "$(printf '%s\n' "$tm_out" | grep -c '^unit')"
# The once-a-day summary is found on any page of a busy drive issue's day.
sm_today=$(date +%Y-%m-%d)
gh() {
  case "$*" in *--paginate*) sm_n=150 ;; *) sm_n=100 ;; esac
  seq 1 "$sm_n" | while read -r sm_i; do if [ "$sm_i" -eq 130 ]; then printf 'Summary for %s, written on the second page\n' "$sm_today"; else printf 'Watering note %s\n' "$sm_i"; fi; done
}
sm_run() ( settings=$(node "$root/scripts/drive/node/settings.mjs" settings '{"summaryAt":"00:00"}'); auto="on 77"; summary_note )
eq "a summary on the second page of 150 comments is seen, so none is due" "" "$(sm_run)"
gh() { seq 1 150 | sed 's/^/Watering note /'; }
eq "no summary in the day still says it is due" "1" "$(sm_run | grep -c '^summary: due; post today')"
gh() { return 1; }
eq "a failed read of the drive issue's comments says the summary is not read, never that it is due" "summary: not read; GitHub could not be reached, so whether today's summary is posted is not known" "$(sm_run)"
unset -f gh
eq "the plan bounds every GitHub call it makes, and names one it stopped" "1 1" "$(grep -c 'timeout "$pgr_t" "$plan_gh_bin"' "$root/scripts/drive/issue-reads-lib.sh") $(grep -c 'did not answer in' "$root/scripts/drive/issue-reads-lib.sh")"
# #3876: a read of one issue's comments is kept for the next look while the board gives the issue the same last update, for
# half an hour at most; anything else, and any write, goes to GitHub every time.
ir_t=$(mktemp -d); mkdir -p "$ir_t/bin"
printf '#!/bin/sh\necho call >> "%s/calls"\necho "comments of Maya'"'"'s bed map"\n' "$ir_t" > "$ir_t/bin/gh"; chmod +x "$ir_t/bin/gh"
ir_run() { (cd "$ir_t" && PATH="$ir_t/bin:$PATH" sh -c '
  . "$1/scripts/drive/issue-reads-lib.sh"
  issue_reads_start "$(printf "issue\t5\tBed map\tstate:ready\t$2\tb\n")" "'"$ir_t"'/kept"
  [ -z "$3" ] || ir_now=$3
  gh api "repos/{owner}/{repo}/issues/5/comments?per_page=100" --jq ".[].body"; gh api --paginate "repos/{owner}/{repo}/issues/5/comments?per_page=100" --jq ".[].body"
  gh api -X POST "repos/{owner}/{repo}/issues/${4:-6}/comments" -f body=x >/dev/null; [ -z "$4" ] || gh api "repos/{owner}/{repo}/issues/5/comments?per_page=100" --jq ".[].body" >/dev/null
  gh api "repos/{owner}/{repo}/pulls/5" >/dev/null' sh "$root" "$1" "${2:-}" "${3:-}"); wc -l < "$ir_t/calls" | tr -d ' '; }
eq "first look: the read and the write both go to GitHub, and the answer is the one GitHub gave" "comments of Maya's bed map|comments of Maya's bed map|4" "$(ir_run 2026-11-21T09:00:00Z | tr '\n' '|' | sed 's/|$//')"
eq "next look, the issue unchanged: the read is kept, the write and the other read still go" "comments of Maya's bed map|comments of Maya's bed map|6" "$(ir_run 2026-11-21T09:00:00Z | tr '\n' '|' | sed 's/|$//')"
eq "the issue changed: read again" "10" "$(ir_run 2026-11-21T09:05:00Z | tail -n 1)"
eq "half an hour on, unchanged: read again" "14" "$(ir_run 2026-11-21T09:05:00Z "$(( $(date +%s) + 1900 ))" | tail -n 1)"
mv "$ir_t/bin/gh" "$ir_t/gh.ok"; printf '#!/bin/sh\necho call >> "%s/calls"\nexit 1\n' "$ir_t" > "$ir_t/bin/gh"; chmod +x "$ir_t/bin/gh"
ir_failed=$(ir_run 2026-11-21T09:10:00Z | tail -n 1); mv "$ir_t/gh.ok" "$ir_t/bin/gh"
eq "a failed read is never kept: the next look reads again" "18 22" "$ir_failed $(ir_run 2026-11-21T09:10:00Z | tail -n 1)"
eq "a write to the issue in the same look drops what was kept of it, and no answer is left half written" "25 0" "$(ir_run 2026-11-21T09:10:00Z '' 5 | tail -n 1) $(ls "$ir_t/kept" | grep -c '\.new')"
: > "$ir_t/calls"
eq "past the late mark a read is not made and reads as not known, a write still goes, and the plan learns it was late" "1|1|yes" "$( (cd "$ir_t" && PATH="$ir_t/bin:$PATH" PLAN_LATE_SECONDS=0 sh -c '
  . "$1/scripts/drive/plan-bound-lib.sh"; . "$1/scripts/drive/issue-reads-lib.sh"
  issue_reads_start "$(printf "issue\t7\tTiers\tstate:ready\tt\tb\n")" "'"$ir_t"'/kept"
  gh api "repos/{owner}/{repo}/issues/7/comments" >/dev/null; r=$?
  gh api -X POST "repos/{owner}/{repo}/issues/7/comments" -f body=x >/dev/null
  printf "%s|%s|%s" "$r" "$(wc -l < "'"$ir_t"'/calls" | tr -d " ")" "$(issue_reads_late)"' sh "$root") )"
eq "each plan writes its answer in a file of its own process" "1" "$(grep -c 'ir_tmp="\$ir_f.new.\$\$"' "$root/scripts/drive/issue-reads-lib.sh")"
# #3876, #3990: a GitHub call never runs past ten seconds before the plan's own bound, however long its own limit, so a call
# begun just before the late mark cannot carry the plan past the bound. The time the plan has run is handed in (plan_tick
# stands in for the clock) and `timeout` is a stand-in that writes the limit it was given and answers as the call would: the
# test reads the limit the plan chose and the words it said, never how long anything took.
ir_cap_run() { (cd "$ir_t" && sh -c '. "$1/scripts/drive/plan-bound-lib.sh"; . "$1/scripts/drive/issue-reads-lib.sh"
  el=$2; lim=$3; rc=$4; plan_gh_bin=gh-stand-in; plan_tick() { plan_el=$el; }; timeout() { printf "%s" "$1" > "$lim"; return "$rc"; }
  PLAN_SECONDS=150; plan_gh_run api "repos/{owner}/{repo}/issues/5/comments" 8>"$lim.err"; printf "%s|%s|%s" "$?" "$(cat "$lim")" "$(grep -c "did not answer in $(cat "$lim") seconds" "$lim.err")"' sh "$root" "$1" "$(mktemp)" "$2"); }
eq "fifteen seconds left: the call is given five, and a call stopped there is said so" "124|5|1" "$(ir_cap_run 135 124)"
eq "two seconds left: never under five; a hundred and forty left: a read's own fifteen seconds (#5997)" "0|5|0 0|15|0" "$(ir_cap_run 148 0) $(ir_cap_run 10 0)"
ir_lim_of() { (cd "$ir_t" && sh -c '. "$1/scripts/drive/issue-reads-lib.sh"; lim=$2; shift 2; plan_gh_bin=gh-stand-in; timeout() { printf "%s" "$1" > "$lim"; }
  plan_gh_run "$@"; cat "$lim"' sh "$root" "$(mktemp)" "$@"); }
eq "a list of many pages has thirty seconds, a write and a command that is not a read keep two minutes" "30 120 120" "$(ir_lim_of api --paginate "repos/{owner}/{repo}/issues/comments") $(ir_lim_of api -X POST "repos/{owner}/{repo}/issues/7/comments" -f body=x) $(ir_lim_of issue edit 7)"
# A slow read, for real: the run a claim names does not answer in time. The plan goes on, the call is named, and the claim
# is kept, since a run not known to have ended still runs (#6010).
if command -v timeout >/dev/null 2>&1; then
  ir_slow=$(mktemp -d)
  printf '#!/bin/sh\ncase "$*" in *actions/runs/*) sleep 20; echo completed ;; *) printf "12\\t901\\t%%s\\tClaim: other-1\\t777\\n" "$(( $(date +%%s) - 60 ))" ;; esac\n' > "$ir_slow/gh"
  chmod +x "$ir_slow/gh"
  ir_got=$( (cd "$ir_t" && PATH="$ir_slow:$PATH" PLAN_READ_SECONDS=1 sh -c '
    for f in plan-bound-lib issue-reads-lib claim-lib taken-lib claimed-lib; do . "$1/scripts/drive/$f.sh"; done
    plan_gh_bin=$2/gh
    claimed_ready_holds "$(printf "issue\t12\tShade map\tstate:ready\t\t\n")" 8>"$2/err" | cut -f1,2 | tr "\t" " "
    grep -c "actions/runs/777.*did not answer in 1 seconds" "$2/err"' sh "$root" "$ir_slow" | tr '\n' ' ') )
  eq "a read that does not answer is stopped and named, and its claim is kept" "hold 12 1 " "$ir_got"
  rm -rf "$ir_slow"
fi
# The clock costs no process where the shell keeps SECONDS: it is asked on every GitHub call and every ready issue.
eq "the plan's clock is a variable, read with no process where the shell keeps SECONDS" "7|0" "$( . "$root/scripts/drive/plan-bound-lib.sh"; ir_dc=$(mktemp); date() { echo used >> "$ir_dc"; }; SECONDS=7; plan_tick; printf '%s|%s' "$plan_el" "$(wc -l < "$ir_dc" | tr -d ' ')")"
# The publish the plan starts gets the time left less five seconds, since the cap on the plan's own calls does not reach it.
# The same stand-ins: the publish is never run for real; the test reads the limit given and the words said.
ir_pub_run() { (ir_el=$1; ir_rc=$2; ir_pub=$(mktemp -d); mkdir -p "$ir_pub/h"; printf '#!/bin/sh\nexit 0\n' > "$ir_pub/h/publish-round.sh"; cd "$ir_pub" || exit 1
  for f in drive-lib round-lib round-words-lib propose-lib plan-bound-lib round-notes-lib areas-lib; do . "$root/scripts/drive/$f.sh" 2>/dev/null; done
  here=$ir_pub/h; PLAN_PUBLISH=yes; PLAN_SECONDS=150; ir_lim=$(mktemp)
  plan_tick() { plan_el=$ir_el; }; timeout() { printf '%s' "$1" > "$ir_lim"; [ "$ir_rc" != 124 ] || return 124; echo "the round is on the Work tab"; return 0; }
  ir_o=$(publish_proposal "$(printf 'stop: proposal ready for approval\n')" "" "" "" "sized words" "")
  printf '%s|%s' "$(cat "$ir_lim")" "$ir_o"); }
eq "eight seconds left and the publish stopped: given three, and it says the round was not published" "3|not published: the publish did not finish in the 3 seconds the look had left, so this round was not published" "$(ir_pub_run 142 124)"
eq "a hundred seconds left: given ninety-five, and it publishes" "95|published: the round is on the Work tab" "$(ir_pub_run 50 0)"
eq "a plan that ran to 147 of 150 seconds with the look's grace of 25 still gives the publish 23 (#6136)" "23|published: the round is on the Work tab" "$(PLAN_PUBLISH_GRACE=25; ir_pub_run 147 0)"
eq "the late marker is this plan's own, so a slower plan in the same folder never makes another late" "no" "$( (cd "$ir_t" && sh -c '. "$1/scripts/drive/issue-reads-lib.sh"; ir_dir=$2; : > "$ir_dir/late.999999"; issue_reads_late' sh "$root" "$ir_t/kept") )"
eq "the summary check reads every page" "1" "$(grep -c 'gh api --paginate .*issues/$drive_issue/comments' "$root/scripts/drive/round-notes-lib.sh")"

# Two looks at the board close together spend one call (#4237); BOARD_NOW_TTL=0 reads fresh.
bc_dir=$(mktemp -d); mkdir -p "$bc_dir/bin" "$bc_dir/repo"; git -C "$bc_dir/repo" init -q 2>/dev/null
printf '#!/bin/sh\necho x >> "%s/calls"\nprintf "total\t0\n"\n' "$bc_dir" > "$bc_dir/bin/gh"; chmod +x "$bc_dir/bin/gh"
(cd "$bc_dir/repo" && PATH="$bc_dir/bin:$PATH" sh "$root/hooks/scripts/board-now.sh" >/dev/null 2>&1; PATH="$bc_dir/bin:$PATH" sh "$root/hooks/scripts/board-now.sh" >/dev/null 2>&1)
eq "a second look within the window is answered from the first" "1" "$(wc -l < "$bc_dir/calls" | tr -d ' ')"
(cd "$bc_dir/repo" && BOARD_NOW_TTL=0 PATH="$bc_dir/bin:$PATH" sh "$root/hooks/scripts/board-now.sh" >/dev/null 2>&1)
eq "a ttl of zero reads fresh" "2" "$(wc -l < "$bc_dir/calls" | tr -d ' ')"
rm -rf "$bc_dir"
# #6248: what the plan proposes is checked against what publishing counts as running, every issue labelled In progress,
# before it is printed: a unit in such an area is a hold, never a dispatch publishing refuses.
da_started='x <!-- sipnship-proposal {"status":"started","units":[{"issues":[301],"areas":["watering"]}],"held":[]} -->'
da_pub=$(publisher_running "$da_started" "$(printf 'issue\t301\tWater the beds\tstate:in-progress\nissue\t402\tTimer\tstate:ready\n')")
eq "an issue labelled In progress keeps its unit running for publishing" "301${da_t}watering" "$da_pub"
. "$root/scripts/drive/rank-lib.sh"
da_safe=$(gh() { :; }; round_areas_safe "$(printf 'dispatch 402\tWater the beds on a timer\n')" "$da_one_units" "$da_list" "$da_pub" "$(printf '301\tWater the beds\n')")
eq "a proposed unit in that area is a hold behind it" "hold 402${da_t}Water the beds on a timer${da_t}After: Water the beds [area: watering] (after: 301)" "$da_safe"
da_free=$( cd "$(mktemp -d)" && gh() { :; } && round_areas_safe "$(printf 'dispatch 402\tWater the beds on a timer\n')" "$da_one_units" '' "$(printf '301\tsrc/water/timer.ts\n')" "$(printf '301\tWater the beds\n')" )
eq "with no areas list a unit on a running unit's file is a hold too" "1" "$(printf '%s\n' "$da_free" | grep -c '^hold 402')"
eq "the plan holds it before the proposal is numbered" "yes" "$(awk '/round=.\(round_areas_safe /{ a = NR } /^number_proposal /{ b = NR } END { if (a && b && a < b) print "yes" }' "$root/scripts/drive/plan.sh")"

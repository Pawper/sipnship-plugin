section 'drive bundles issues by the files they touch'
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
db="$fx/drive-bundles"
db_ready=$(cat "$db/ready.tsv")
db_units=$(plan_units "$db_ready" "")
eq "overlapping guesses bundle, through a third issue too" "unit	12 14 17	Water the beds on a schedule | Remind me before a frost night | Name the reminder screen	all 3 change src/schedule.ts	src/schedule.ts,specs/030-watering/,src/reminders.ts,src/home.ts" "$(printf '%s\n' "$db_units" | sed -n 1p)"
eq "disjoint guesses stay separate units" "2" "$(printf '%s\n' "$db_units" | grep -c '^unit	1[56]	')"
eq "a unit with a bundle says why together in plain words" "both change src/beds" "$(plan_units "$(printf '1\tA\tsrc/beds/\n2\tB\tsrc/beds/list.ts\n')" "" | awk -F'\t' '{ print $4 }' | sed 's#/list.ts##')"
rf_units=$(plan_units "$(printf '1\tWater the beds\tsrc/home/\n2\tTint the beds\tsrc/beds/\n3\tName the beds\tsrc/beds/card.ts\n')" "")
eq "two rushed issues sharing an area are one unit, and it leads the round" "unit	2 3	Tint the beds | Name the beds	both change src/beds/card.ts	src/beds/,src/beds/card.ts" "$(rush_first "$rf_units" "2 3" | sed -n 1p)"
eq "no rush leaves the order alone" "$rf_units" "$(rush_first "$rf_units" "")"
db_held=$(plan_units "$db_ready" "$(cat "$db/running.tsv")")
eq "a unit touching running work is held, naming the running bundle" "hold	16	Tint the bed cards by moisture	After: Frost alerts show the night's low [shares: src/beds/list.ts]" "$(printf '%s\n' "$db_held" | grep '^hold')"
eq "held work is not in any unit" "0" "$(printf '%s\n' "$db_held" | grep '^unit' | grep -c '	16	\|^unit	16')"
eq "a proposal never holds two units sharing a file" "yes" "$(units_disjoint "$db_held")"
eq "the disjointness check catches a shared file" "no" "$(units_disjoint "$(printf 'unit\t1\tA\t\tsrc/a.ts,src/b/\nunit\t2\tB\t\tsrc/b/c.ts\n')")"
eq "a folder and a file in it overlap" "unit	1 2	A | B	both change src/beds/list.ts	src/beds/,src/beds/list.ts" "$(plan_units "$(printf '1\tA\tsrc/beds/\n2\tB\tsrc/beds/list.ts\n')" "")"
eq "units from a full set are disjoint" "yes" "$(units_disjoint "$db_units")"
eq "a body's paths: files and folders, not links, issue numbers or prose" "src/sun.ts
specs/030-watering/
src/beds/card.ts" "$(body_paths "$(cat "$db/body-watering.txt")")"
db_past=$(past_spec_files "$(cat "$db/history.txt")")
eq "past work on a spec names the files it touched" "specs/030-watering	src/sun.ts" "$db_past"
# A spec worked on for weeks has touched most of the repository; one running issue naming it must not
# be read as touching everything its history ever touched, or it holds every other ready issue (#2274).
# Only a file most of that spec's past changes shared is carried forward; one of five, each touching a
# different one-off file (and never together), reaches no majority and is dropped.
mb_hist=$(printf '@@ Mote bubble sits off the screen on a phone (#1)
specs/007-mote/spec.md
packages/web/src/mote/bubble.ts

@@ Mote bubble keeps its place while scrolling (#2)
specs/007-mote/spec.md
packages/core/src/mote-anim.ts

@@ Mote bubble reads the memory card right (#3)
specs/007-mote/spec.md
plugin/scripts/drive/plan.sh

@@ Mote bubble: a smaller target on phones (#4)
specs/007-mote/spec.md
scripts/ci/hotspots.txt

@@ Mote bubble: one more polish pass (#5)
specs/007-mote/spec.md
docs/notes.md
')
mb_past=$(past_spec_files "$mb_hist")
# One batch-merged commit that touched two specs and the areas list is most of each sparse spec's history; the shared config file never joins two issues (#2366).
ca_past=$(past_spec_files "$(printf '@@ Never shelve a screen (#9)\nspecs/020-flow/spec.md\nspecs/023-drive/spec.md\n.claude/areas.txt\n')")
eq "a config file every spec's commits touch is never carried forward" "" "$ca_past"
# One repository-wide commit (a template sync) touching a spec's folder is not work on that spec: it carries forward no file, so an issue naming the spec is not guessed to touch every area (#2403).
ws_hist=$( { printf '@@ Sync the template (#5)\nspecs/023-drive/spec.md\n'; i=0; while [ $i -lt 200 ]; do printf 'packages/web/src/f%s.ts\n' "$i"; i=$((i + 1)); done; printf '\n@@ Show the drive on Work (#6)\nspecs/023-drive/spec.md\npackages/web/src/work.ts\n\n@@ Tune the drive card (#7)\nspecs/023-drive/spec.md\npackages/web/src/work.ts\n'; } )
eq "a repository-wide commit carries no file forward for a spec; its own commits still do" "specs/023-drive	packages/web/src/work.ts" "$(past_spec_files "$ws_hist")"
ca_a=$(guess_files 'Touches: packages/web/src/graph/client.ts. Spec: specs/020-flow' '' "$ca_past")
ca_b=$(guess_files 'Touches: plugin/scripts/drive/plan.sh. Spec: specs/023-drive' '' "$ca_past")
eq "two issues on different specs whose history shares only the areas list stay separate units" "2 0" "$(plan_units "$(printf '1\tA\t%s\n2\tB\t%s\n' "$ca_a" "$ca_b")" "" | grep -c '^unit	[12]	') 0"
eq "a file only one of five past changes under a spec touched is not carried forward" "" "$mb_past"
mb_running_guess=$(guess_files 'Mote bubble sits right on a phone. Spec: specs/007-mote/' '' "$mb_past")
mb_running=$(printf 'Mote bubble placement on a phone\t%s\n' "$mb_running_guess")
mb_drive_issue=$(printf '1\tThe plan reads areas the drive script names\t%s\n' "$(guess_files 'Where: plugin/scripts/drive/plan.sh' '' '')")
mb_units=$(plan_units "$mb_drive_issue" "$mb_running")
eq "the Mote-bubble-placement scenario: a running change and an unrelated drive-script issue dispatch, never a hold" "1 0" "$(printf '%s\n' "$mb_units" | grep -c '^unit	') $(printf '%s\n' "$mb_units" | grep -c '^hold	')"
eq "the mocks map adds the whole screen" "src/beds/*.ts
design/mocks/Beds.html
design/mocks/BedsDark.html" "$(mocks_files 'src/beds/card.ts' "$(cat "$db/mocks.txt")")"
eq "a guess joins the body's paths, the screen's mocks and the spec's past files" "design/mocks/Beds.html,design/mocks/BedsDark.html,specs/030-watering/,src/beds/*.ts,src/beds/card.ts,src/sun.ts" "$(guess_files "$(cat "$db/body-watering.txt")" "$(cat "$db/mocks.txt")" "$db_past")"
eq "a body naming no path guesses nothing" "" "$(guess_files 'Make the tomatoes happier' "" "")"
# A bare package folder is not a screen (#2285): it pulls in no mock it never named.
db_wide_mocks=$(printf 'rows packages/web/src/work-rows.ts design/mocks/dashboard/RowsInCardsX.html\nguide packages/web/src/review-guide.ts design/mocks/dashboard/ReviewGuideX.html\n')
eq "naming only bare package folders guesses those folders and no mock" "packages/core/,packages/service/,packages/web/" "$(guess_files 'Touches: packages/service/ packages/core/ packages/web/' "$db_wide_mocks" "")"
eq "a bare top-level folder matches no mocks line" "" "$(mocks_files 'packages/web/ plugin/' "$db_wide_mocks")"
eq "a path inside the screen's folder still adds its mock" "packages/web/src/work-rows.ts
design/mocks/dashboard/RowsInCardsX.html" "$(mocks_files 'packages/web/src/work-rows.ts' "$db_wide_mocks")"
db_round=$(printf 'dispatch 12\tWater\ndispatch 15\tPhotos\nstop: proposal ready for approval')
eq "units replace dispatches: a bundle is one goal with its why" "dispatch 12 14 17	Water the beds on a schedule | Remind me before a frost night | Name the reminder screen	Why together: all 3 change src/schedule.ts
dispatch 15	Add a plant photo to each bed
hold 16	Tint the bed cards by moisture	After: Frost alerts show the night's low [shares: src/beds/list.ts]
stop: proposal ready for approval" "$(apply_units "$db_round" "$db_held" 2)"
eq "units beyond the limit are deferred" "dispatch 12 14 17	Water the beds on a schedule | Remind me before a frost night | Name the reminder screen	Why together: all 3 change src/schedule.ts
hold 16	Tint the bed cards by moisture	After: Frost alerts show the night's low [shares: src/beds/list.ts]
defer 1 unit(s): the limit of 1 agent a round is reached (#15)
stop: proposal ready for approval" "$(apply_units "$db_round" "$db_held" 1)"
eq "when everything is held the round says work is in flight" "hold 16	Tint the bed cards by moisture	After: Frost alerts show the night's low [shares: src/beds/list.ts]
stop: work is in flight; nothing to propose until it lands" "$(apply_units "$(printf 'dispatch 16\tTint\nstop: proposal ready for approval')" "$(plan_units "$(printf '16\tTint the bed cards by moisture\tsrc/beds/list.ts\n')" "$(cat "$db/running.tsv")")" 2)"
# A ready issue that says it comes after another is held back, naming what it waits on in the builder's words;
# one that names an issue no longer open holds nothing, since its reason ended (read afresh every run).
db_facts=$(cat "$db/held-facts.tsv")
eq "a ready issue behind a question or other work is held, saying what it waits on" "hold	31	The bed map shows the soil type	Waits on your answer on \"How long may a reminder wait?\" (after: 22)
hold	33	Compost reminders repeat until done	Waits for \"Bed photos show the date\" to land (after: 30)" "$(hold_reasons "$db_facts")"
eq "everything held with reasons says so, never work in flight" "hold 31	The bed map shows the soil type	Waits on your answer on \"How long may a reminder wait?\" (after: 22)
stop: everything left waits on what its hold line names; publish the round with each hold and its reason" "$(apply_units "$(printf 'dispatch 31\tSoil\nstop: proposal ready for approval')" "$(hold_reasons "$db_facts" | sed -n 1p)" 2)"
# An issue whose first line lists its files (Touches:) is planned from that list alone: never from a path its prose
# mentions in passing, the spec its Spec line names, that spec's past files or a mock its screen maps to (#2444). In the
# round this reproduces, a running issue's Spec line pulled in the drive skill and the test suite from the spec's history,
# so an unrelated stall issue and a wake issue were held behind it "since it changes the same files", and a row file's
# mock joined a cost issue to it; five machines sat idle.
dl="$fx/drive-listed"
dl_past=$(past_spec_files "$(cat "$dl/history.txt")")
dl_mocks=$(cat "$dl/mocks.txt")
dl_g() { guess_files "$(cat "$dl/$1.txt")" "$dl_mocks" "$dl_past"; }
eq "a listed issue's files are its list, nothing its prose, its spec's history or a mock adds" "packages/core/src/beds-asked.ts,packages/core/src/beds-view.ts,packages/web/src/bed-row.ts" "$(dl_g running-card)"
eq "a listed folder stays a folder, and a listed spec folder stays in" "packages/core/src/minutes.ts,packages/core/src/seed-cost.ts,packages/web/src/cost.ts,specs/017-seeds/" "$(dl_g ready-cost)"
eq "the list ends at the first word that is no path" "packages/web/src/graph/client.ts" "$(listed_files 'Touches: packages/web/src/graph/client.ts. Spec: specs/020-flow')"
eq "a body whose first line lists nothing has no list" "" "$(listed_files "$(printf 'Water the beds\nTouches: src/a.ts\n')")"
eq "an issue with no list is still guessed from its body" "plugin/skills/garden/SKILL.md,plugin/tests/run.sh,specs/023-garden-drive/" "$(guess_files 'The garden drive forgets a round. Spec: specs/023-garden-drive' '' "$dl_past")"
dl_running=$(printf 'Show the plan on the beds card\t%s\t2446\n' "$(dl_g running-card)")
dl_ready=$(printf '2443\tA look never waits\t%s\n2442\tThe service sets a stall right\t%s\n2438\tCost agrees with itself\t%s\n2433\tThe harvest row opens beside its card\t%s\n' "$(dl_g ready-wake)" "$(dl_g ready-stall)" "$(dl_g ready-cost)" "$(dl_g ready-rows)")
dl_units=$(PLAN_LISTED="2446 2443 2442 2438 2433" plan_units "$dl_ready" "$dl_running")
eq "issues that list no file in common with the running one are never held behind it" "0 4" "$(printf '%s\n' "$dl_units" | grep -c '^hold') $(printf '%s\n' "$dl_units" | grep '^unit' | cut -f2 | wc -w | tr -d ' ')"
dl_bed=$(printf '2450\tThe bed row says its last watering\t%s\n2451\tEvery screen reads its words from one place\t%s\n' "$(dl_g ready-bed-row)" "$(dl_g ready-web-folder)")
eq "an issue listing a file the running one lists is held, naming the file" "hold	2450	The bed row says its last watering	After: Show the plan on the beds card [shares: packages/web/src/bed-row.ts] (after: 2446)" "$(PLAN_LISTED="2446 2450" plan_units "$(printf '%s\n' "$dl_bed" | sed -n 1p)" "$dl_running" | grep '^hold')"
eq "an issue listing a folder the running one's file lies under is held, naming the file" "hold	2451	Every screen reads its words from one place	After: Show the plan on the beds card [shares: packages/web/src/bed-row.ts] (after: 2446)" "$(PLAN_LISTED="2446 2451" plan_units "$(printf '%s\n' "$dl_bed" | sed -n 2p)" "$dl_running" | grep '^hold')"
eq "two listed plugin issues with no file in common: no hold for sharing the test suite" "0" "$(PLAN_LISTED="1 9" plan_units "$(printf '1\tTune the brief\tplugin/brief.sh\n')" "$(printf 'Hook fix\tplugin/hooks/a.sh\t9\n')" | grep -c '^hold')"
eq "an unlisted plugin issue still waits on running plugin work, saying why" "hold	1	Tune the brief	After: Hook fix [tooling] (after: 9)" "$(plan_units "$(printf '1\tTune the brief\tplugin/brief.sh\n')" "$(printf 'Hook fix\tplugin/hooks/a.sh\t9\n')" | grep '^hold')"
. "$root/scripts/drive/propose-lib.sh"
eq "the published hold says which file the two share" "hold: 2450 | why: Waits for \"Show the plan on the beds card\" to land first, since both change packages/web/src/bed-row.ts | after: 2446 | areas: none" "$(round_file "$(printf 'hold 2450\tThe bed row\tAfter: Show the plan on the beds card [shares: packages/web/src/bed-row.ts] (after: 2446)\n')" '' '' 2450 '' '' | grep '^hold:')"
eq "an area hold says which area" "hold: 2438 | why: Waits for \"Show the plan on the beds card\" to land first, since both are in the cost area | after: 2446 | areas: none" "$(round_file "$(printf 'hold 2438\tCost\tAfter: Show the plan on the beds card [area: cost] (after: 2446)\n')" '' '' 2438 '' '' | grep '^hold:')"
eq "a suite hold says it is the shared test suite" "hold: 1 | why: Waits for \"Hook fix\" to land first, since both are plugin or CI work, which shares one test suite | after: 9 | areas: none" "$(round_file "$(printf 'hold 1\tBrief\tAfter: Hook fix [tooling] (after: 9)\n')" '' '' 1 '' '' | grep '^hold:')"
eq "a stall counts holds behind one unit together, whatever each shares" "stall: every ready issue is held (2), and nothing in it waits on you; 2 of them wait for \"Show the plan\" to land, the reason most share" "$(stall_note "$(printf 'hold 1\tA\tAfter: Show the plan [shares: a.ts] (after: 9)\nhold 2\tB\tAfter: Show the plan [area: cost] (after: 9)\n')" 4)"
eq "the board carries an issue's Touches line as its own field, and the plan reads it" "1 2 1" "$(grep -c 'TOUCHES(its first line' "$root/hooks/scripts/board-now.sh") $(grep -c 'guess_files "$issue_text"' "$root/scripts/drive/plan.sh" "$root/scripts/drive/left-lib.sh" | awk -F: '{ s += $2 } END { print s }') $(grep -c 'PLAN_LISTED=' "$root/scripts/drive/plan.sh")"
eq "the plan puts an issue's Touches column first and counts it as listed" "src/beds/card.ts| 7" "$(title=Beds c='Touches: src/beds/card.ts' d=src/sun.ts e=src/beds/card.ts num=7 plan_listed=''; plan_issue_text; printf '%s|%s' "$(listed_files "$issue_text")" "$plan_listed")"
eq "an issue with no Touches column is not listed" "Beds x src/sun.ts|" "$(title=Beds c=x d=src/sun.ts e='' num=7 plan_listed=''; plan_issue_text; printf '%s|%s' "$issue_text" "$plan_listed")"
# A Touches line just added can still read back empty through bodyText, GitHub's
# separately rendered and cached text of the body, for a time after the edit even
# though the raw body already carries it; board-now.sh reads the raw body for this
# field alone so a fresh, well-formed line is never missed (#3283).
eq "the Touches field is read from the raw body, never the bodyText that can lag behind a fresh edit" "1 0" "$(grep -cF '((.body // "") | split("\n")[0] | if test("^[ ]*Touches:")' "$root/hooks/scripts/board-now.sh") $(grep -cF '((.bodyText // "") | split("\n")[0] | if test("^[ ]*Touches:")' "$root/hooks/scripts/board-now.sh")"
# The same tab-separated issue row board-now.sh prints, through the same \037 field
# split and trailing-CR strip plan.sh's own read loop uses (not vars set by hand):
# a well-formed Touches first line still ends up in plan_listed and names its files.
tb_us=$(printf '\037'); tb_cr=$(printf '\r')
tb_row=$(printf 'issue\t7001\tThe watering alert redraws from a mock the owner picks\tstate:ready\t2026-11-29T23:32:24Z\tTouches: src/beds/watering-alert.ts src/beds/alerts.ts test/watering-alert.test.ts Seen Sunday at the dashboard, with two alerts showing at once.\tsrc/beds/watering-alert.ts,src/beds/alerts.ts,test/watering-alert.test.ts\tsrc/beds/watering-alert.ts src/beds/alerts.ts test/watering-alert.test.ts')
tb_out=$(plan_listed=''; printf '%s\n' "$tb_row" | tr '\t' "$tb_us" | { IFS="$tb_us" read -r kind num title a b c d e; e=${e%"$tb_cr"}; plan_issue_text; printf '%s|%s' "$(listed_files "$issue_text")" "$plan_listed"; })
eq "a well-formed Touches first line, read through board-now.sh's own row shape and plan.sh's field split, is listed" "src/beds/alerts.ts,src/beds/watering-alert.ts,test/watering-alert.test.ts| 7001" "$tb_out"
# A first line naming many paths is read as exactly those paths (#3321). Maya's rooftop-garden app: a change that lists
# five files in two packages and a mocks folder, read through the board's row shape and the plan's own field split, is
# placed by that list, a folder counts as that folder only, and the plan neither holds it for unknown files nor reads it
# as spanning every area.
mp_line='Touches: packages/web/src/bed-card.ts packages/web/src/bed-row.ts packages/core/src/beds-view.ts packages/core/src/beds-asked.ts packages/core/test/beds-view.test.ts design/mocks/dashboard/Beds/'
mp_row=$(printf 'issue\t7002\tShow each bed'"'"'s last watering\tstate:ready\t2026-11-30T20:00:00Z\t%s Seen on the beds screen.\tdesign/mocks/dashboard/Beds/,packages/core/src/beds-asked.ts,packages/web/src/bed-card.ts,docs/beds.md,src/a,src/b,src/c,src/d,src/e,src/f,src/g,src/h\t%s\n' "$mp_line" "${mp_line#Touches: }")
mp_out=$(plan_listed=''; printf '%s\n' "$mp_row" | tr '\t' "$tb_us" | { IFS="$tb_us" read -r kind num title a b c d e; e=${e%"$tb_cr"}; plan_issue_text; printf '%s|%s' "$(listed_files "$issue_text")" "$plan_listed"; })
eq "a first line naming five files in two packages and a mocks folder is listed as exactly those six paths" "design/mocks/dashboard/Beds/,packages/core/src/beds-asked.ts,packages/core/src/beds-view.ts,packages/core/test/beds-view.test.ts,packages/web/src/bed-card.ts,packages/web/src/bed-row.ts| 7002" "$mp_out"
eq "a listed folder counts as that folder only: nothing under it is added" "design/mocks/dashboard/Beds/" "$(guess_files "$mp_line" "design/mocks/dashboard/Beds/	design/mocks/dashboard/Beds/extra.html" '' | tr ',' '\n' | grep '^design/')"
. "$root/scripts/drive/area-plan-lib.sh"
mp_areas=$(printf 'web packages/web/\ncore packages/core/\nmocks design/mocks/\nplugin plugin/\nci scripts/\n')
mp_g=$(guess_files "$mp_line" '' '')
mp_units=$(PLAN_LISTED=" 7002" plan_units "$(printf '7002\tShow each bed'"'"'s last watering\t%s\n' "$mp_g")" '')
eq "a listed change spanning more areas than the plan reads as broad is placed, never held for unknown files" "0 1" "$(PLAN_LISTED=" 7002" PLAN_BROAD_AREAS=2 area_units "$mp_areas" "$mp_units" '' '' | grep -c '^hold') $(PLAN_LISTED=" 7002" PLAN_BROAD_AREAS=2 area_units "$mp_areas" "$mp_units" '' '' | grep -c '^unit')"
eq "the same many-area change with no list is still held as unknown" "1" "$(PLAN_LISTED="" PLAN_BROAD_AREAS=2 area_units "$mp_areas" "$mp_units" '' '' | grep -c '^hold.*Its files are not known')"
mp_run=$(PLAN_LISTED=" 7002" plan_units "$(printf '7002\tShow each bed'"'"'s last watering\t%s\n' "$mp_g")" "$(printf 'Water the roof beds\tpackages/web/src/water.ts\t7001\n')")
eq "and a running change in one of its packages holds it only for a file they share, never for the package" "0" "$(printf '%s\n' "$mp_run" | grep -c '^hold')"



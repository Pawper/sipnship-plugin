section 'a draft held for the builder'"'"'s read is never bundled with fixes that need no read (drive)'
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/disjoint-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/reads-held-lib.sh"
# The round that bundled four issues into one held change, as Maya's rooftop-garden app would meet it: two fixes to the planning, a fix to a screen, and a draft of her stories.
dh_t=$(printf '\t')
dh_ready=$(printf '1\tTell a stalled plan from a quiet one\tplugin/scripts/drive/plan.sh\n2\tName what waits behind a held change\tplugin/scripts/drive/plan.sh,plugin/scripts/drive/bundle-lib.sh\n3\tShow the screens when no story is written\tpackages/web/src/tabs/design-flow-own.ts,specs/020-design-flow/\n4\tWrite the stories of the planting calendar\tspecs/020-design-flow/,specs/021-beds/\n')
dh_before=$(plan_units "$dh_ready" "")
eq "before: the screen fix and the draft share a spec folder, so they were one unit" "1" "$(printf '%s\n' "$dh_before" | grep -c "^unit${dh_t}3 4${dh_t}")"
dh_after=$(READ_ISSUES=" 4" plan_units "$dh_ready" "")
eq "a draft for the read and a fix beside it are two units" "yes" "$(printf '%s\n' "$dh_after" | awk -F'\t' '$1 == "unit" && $2 == "4" { d = 1 } $1 == "unit" && $2 == "3" { f = 1 } END { print (d && f) ? "yes" : "no" }')"
eq "the draft is never in a unit with a fix" "0" "$(printf '%s\n' "$dh_after" | awk -F'\t' '$1 == "unit" && $2 ~ /(^| )4( |$)/ && $2 != "4"' | wc -l | tr -d ' ')"
eq "the two fixes to the planning are still one unit, and land without waiting for the draft" "yes" "$(printf '%s\n' "$dh_after" | awk -F'\t' '$1 == "unit" && $2 == "1 2" { print "yes" }')"
eq "the units share no file, so the draft starts beside the rest" "yes" "$(units_disjoint "$dh_after")"
eq "the draft keeps the specs only it touches" "specs/021-beds/" "$(printf '%s\n' "$dh_after" | awk -F'\t' '$1 == "unit" && $2 == "4" { print $5 }')"
# Telling a draft from a fix, from the issue's own words and its files.
eq "a change under the specs folder alone will be held for a read" "yes" "$(reads_held "Write the stories" "specs/020-design-flow/,specs/021-beds/")"
eq "a change under the mocks folder alone will be held for a read" "yes" "$(reads_held "Redraw the bed board" "design/mocks/dashboard/Beds.html,design/mocks/dashboard/gen_beds.mjs")"
eq "an issue that says it is a draft for the owner's read, naming no code, will be held" "yes" "$(reads_held "A draft of the watering rules for the owner's read" "")"
eq "an issue that talks about drafts but touches code is code work" "no" "$(reads_held "A draft held for the owner's read is never bundled with fixes" "plugin/scripts/drive/bundle-lib.sh")"
eq "a fix to a screen is not held for a read" "no" "$(reads_held "Show the screens when no story is written" "packages/web/src/tabs/design-flow-own.ts,specs/020-design-flow/")"
eq "an issue with no files and no such words is not held for a read" "no" "$(reads_held "Water the north bed on time" "")"
eq "the plan tells them apart before it bundles" "1 1" "$(grep -c 'reads_held(title " " body " " paths, g)' "$root/scripts/drive/plan-ready-lib.sh") $(grep -c 'READ_ISSUES="$read_issues" PLAN_LISTED="$plan_listed" plan_units' "$root/scripts/drive/plan.sh")"
# #3823: a folder many areas share never bundles unrelated issues, and a design for the read is never in a unit with code work (Maya's rooftop-garden app).
eq "an issue titled Design: is held for the read, whatever files its words guess" "yes" "$(reads_held "Design: how the bed board reads" "packages/service/src/")"
. "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/join-round-lib.sh"; . "$root/scripts/drive/round-lib.sh"
dw_ready=$(printf '1\tShow the last watering\tpackages/service/src/\n2\tTint the beds\tpackages/service/src/\n3\tDesign: the frost story\tpackages/service/src/\n4\tName the reminder\tpackages/service/src\n')
dw_units=$(READ_ISSUES=" 3" plan_units "$dw_ready" "")
eq "issues that name only a wide folder in common are not one unit" "4" "$(printf '%s\n' "$dw_units" | grep -c '^unit')"
dw_list=$(printf 'service\tpackages/service/src/water.ts\nbeds\tpackages/service/src/beds.ts\ntabs\tpackages/service/src/tabs.ts\nsetup\tpackages/service/src/setup.ts\nplugin\tplugin/\n' | tr '\t' ' ')
# The plan places a folder the way round_file and publish-round do, with or without its last slash, so the two never disagree about a unit's areas (the review of #3860).
eq "a folder is placed in every area inside it, as publish-round places it" "service,beds,tabs,setup" "$(unit_areas "$dw_list" 'packages/service/src/')"
eq "the same folder without its last slash is placed the same" "service,beds,tabs,setup" "$(unit_areas "$dw_list" 'packages/service/src')"
eq "a path that begins an area's path is placed there, as the publisher places it" "service,beds,tabs,setup" "$(unit_areas "$dw_list" 'packages/service/sr')"
eq "for bundling, a package's source folder by itself is dropped and its files kept" "packages/service/src/beds.ts" "$(broad_free_files 'packages/service/src/,packages/service/src/beds.ts,packages/web')"
# End to end, as plan.sh and publish-round.sh run it, under set -e: guesses of only a wide folder (seven areas inside) are held as files not known, a file beside them starts, and the publisher finds nothing to refuse.
. "$root/scripts/drive/areas-lib.sh"; . "$root/scripts/drive/propose-lib.sh"
dw_wide=$(printf '%s\nfrost packages/service/src/frost.ts\nseeds packages/service/src/seeds.ts\nrain packages/service/src/rain.ts\n' "$dw_list")
dw_chain() { (set -e
  u=$(READ_ISSUES=" 3" PLAN_LISTED="" plan_units "$2" "")
  au=$(PLAN_LISTED="" area_units "$1" "$u" '' '')
  rnd=$(printf '%s\n' "$au" | awk -F'\t' '$1 == "unit" { print "dispatch " $2 "\t" $3 } $1 == "hold" { print "hold " $2 "\t" $3 "\t" $4 }')
  rnd=$(dispatch_area_holds "$rnd" "$au" "$1")
  f=$(round_file "$rnd" "$au" "$1" "" "")
  printf 'held:%s dispatched:%s problem:[%s]\n' "$(printf '%s\n' "$rnd" | awk '/^hold / { sub(/\t.*/, ""); printf " %s", $2 }')" "$(printf '%s\n' "$rnd" | awk '/^dispatch / { sub(/\t.*/, ""); printf " %s", $2 }')" "$(area_problem "$(round_areas "$1" "$f")" "")"
) 2>&1; }
eq "wide guesses are held, the file beside them starts, and the round publishes" "held: 1 2 4 dispatched: 3 5 problem:[]" "$(dw_chain "$dw_wide" "$(printf '%s\n5\tShow the bed count\tpackages/service/src/beds.ts\n' "$dw_ready")")"
# A folder deeper than a package's source folder, named without its last slash, is placed the same way (the re-read of #3860).
dw_deep=$(printf '%s\n' "$dw_list" | sed 's#packages/service/src/#packages/service/src/screens/#'; printf 'frost packages/service/src/screens/frost.ts\nseeds packages/service/src/screens/seeds.ts\nrain packages/service/src/screens/rain.ts\n')
eq "a deeper folder without its last slash is in the areas inside it" "service,beds,tabs,setup,frost,seeds,rain" "$(unit_areas "$dw_deep" 'packages/service/src/screens')"
eq "a bare top name is still no folder" "" "$(unit_areas "$dw_deep" 'packages')"
# A folder named by part of a file name (an area listed by a file-name stem, packages/service/src/rows-) is placed as the publisher places it (the third read of #3860).
dw_stem=$(printf '%s\nrows packages/service/src/rows-\n' "$dw_list")
eq "a name that is part of an area's file-name stem is in that area" "rows" "$(unit_areas "$dw_stem" 'packages/service/src/rows')"
eq "the stem's name beside a file of that stem: the round publishes" "problem:[]" "$(dw_chain "$dw_stem" "$(printf '1\tTidy the rows\tpackages/service/src/rows\n2\tSort the row list\tpackages/service/src/rows-list.ts\n')" | sed 's/.* problem/problem/')"
eq "a deeper wide folder beside a file in one of its areas: the folder is held, the file starts, the round publishes" "held: 1 dispatched: 2 problem:[]" "$(dw_chain "$dw_deep" "$(printf '1\tTidy the screens\tpackages/service/src/screens\n2\tShow the frost alert\tpackages/service/src/screens/frost.ts\n')")"
dw_prop=$(printf '10\tservice,beds,tabs,setup,plugin,a,b\n11\tbeds\n12\tservice,beds,tabs,setup,plugin,a,b\tyes\n13\t\n')
dw_held="held: 1 dispatch goal(s) wait: their files are not known well enough to show they stay clear of work already in progress (#20, #21); they start once that work lands, or once their issues list their files (Touches: PATH PATH)"
eq "work in progress no round names holds a guessed dispatch that spans many areas" "$dw_held" "$(join_dispatch "$(printf 'dispatch 10\tWide\n')" '' '' "$dw_prop" "20 21")"
eq "and one on no area of the list, with the same words" "$dw_held" "$(join_dispatch "$(printf 'dispatch 13\tNowhere\n')" '' '' "$dw_prop" "20 21")"
eq "a unit whose issues list their own files goes ahead, however many areas (#2452)" "dispatch 12${dh_t}Listed" "$(join_dispatch "$(printf 'dispatch 12\tListed\n')" '' '' "$dw_prop" "20 21")"
eq "a narrow dispatch beside it goes ahead" "dispatch 11${dh_t}Narrow" "$(join_dispatch "$(printf 'dispatch 11\tNarrow\n')" '' '' "$dw_prop" "20 21")"
eq "with nothing in progress a wide dispatch is left alone" "dispatch 10${dh_t}Wide" "$(join_dispatch "$(printf 'dispatch 10\tWide\n')" '' '' "$dw_prop" "")"
eq "a dispatch never waits on its own issue (Start now), only on the others, which alone are named" "held: 1 dispatch goal(s) wait: their files are not known well enough to show they stay clear of work already in progress (#21); they start once that work lands, or once their issues list their files (Touches: PATH PATH)" "$(join_dispatch "$(printf 'dispatch 10\tWide\n')" '' '' "$dw_prop" "10 21")"
eq "with only its own issue in progress it goes ahead" "dispatch 10${dh_t}Wide" "$(join_dispatch "$(printf 'dispatch 10\tWide\n')" '' '' "$dw_prop" "10")"
eq "the approval passes loose work only where the project keeps an areas list" "1" "$(grep -c 'if \[ -z "\$ap_round" \] && \[ -f .claude/areas.txt \]; then$' "$root/scripts/drive/approval.sh")"
# Loose work counts only with evidence, as the round's own check reads it (#3789): a stale In-progress label with no branch and no open pull request is found unattended at once (no round start to wait from), and the approval then asks only whether a live claim holds it.
. "$root/scripts/drive/dead-round-lib.sh"
eq "an In-progress issue with no branch and no pull request is unattended, with no grace to wait" "21" "$(unattended_round_issues 1000 0 "$(printf '20\n21\n')" "refs/heads/issue-20-frost" "" 0)"
eq "the approval reads loose work that way, and frees what no live claim holds" "1 1" "$(grep -c 'unattended_round_issues "\$ap_now" 0 "\$inprog"' "$root/scripts/drive/approval.sh") $(grep -c 'ap_loose=\$(without_issues "\$inprog"' "$root/scripts/drive/approval.sh")"
eq "the drive skill says a draft for the read is its own unit" "1" "$(grep -c 'never bundled with work that needs no read' "$root/skills/project-drive/SKILL.md")"
block_end

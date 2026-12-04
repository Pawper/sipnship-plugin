section 'a draft held for the builder'"'"'s read is never bundled with fixes that need no read (drive)'
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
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
eq "the plan tells them apart before it bundles" "1 1" "$(grep -c 'reads_held "$title $c $d" "$g"' "$root/scripts/drive/plan.sh") $(grep -c 'READ_ISSUES="$read_issues" PLAN_LISTED="$plan_listed" plan_units' "$root/scripts/drive/plan.sh")"
eq "the drive skill says a draft for the read is its own unit" "1" "$(grep -c 'never bundled with work that needs no read' "$root/skills/project-drive/SKILL.md")"
block_end

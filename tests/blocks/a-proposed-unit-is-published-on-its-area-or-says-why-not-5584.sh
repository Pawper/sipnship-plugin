section 'a proposed unit is published on its area, or the look says it could not work one out (drive, #5584)'
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/reads-held-lib.sh"
. "$root/scripts/drive/areas-lib.sh"; . "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/propose-lib.sh"
# Maya's rooftop-garden app: two builds of approved designs that name their spec folder alone, beside a code fix naming the same folder.
na_t=$(printf '\t')
na_list=$(printf 'watering specs/030-watering/ src/water/\nbeds specs/031-beds/ src/beds/\n')
eq "a build that names its spec folder alone is code work, not a draft for a read" "no" "$(reads_held "Build: the watering calendar" "specs/030-watering/")"
eq "a design that names its spec folder alone is still held for a read" "yes" "$(reads_held "Design: the watering calendar" "specs/030-watering/")"
na_ready=$(printf '1\tFix the timer\tsrc/water/timer.ts,specs/030-watering/\n2\tDesign: the frost story\tspecs/030-watering/\n')
na_units=$(READ_ISSUES=" 2" plan_units "$na_ready" "")
eq "a draft with no file of its own is never a unit on no area: it waits for the work that owns them" "0 1" "$(printf '%s\n' "$na_units" | grep -c "^unit${na_t}2${na_t}") $(printf '%s\n' "$na_units" | grep -c "^hold${na_t}2${na_t}Design: the frost story${na_t}After: Fix the timer \[shares: specs/030-watering/\] (after: 1)")"
na_file=$(round_file "dispatch 7${na_t}Water the roof" "unit${na_t}7${na_t}Water the roof${na_t}${na_t}" "$na_list" "" "")
eq "a unit with no known file says this look could not work out its area" "unit: 7 | why: No file is known for it, so this look could not work out its area | areas: none" "$(printf '%s\n' "$na_file" | grep '^unit:')"
na_prev=$(printf '7\twatering,gone\t\n')
eq "a unit the last look placed keeps that area, and says so" "unit: 7 | why: No file is known for it, so this look could not work out its area and keeps the one from the last look | areas: watering" "$(printf '%s\n' "$na_file" | keep_placed_areas "$na_prev" "$na_list" | grep '^unit:')"
eq "where running work is already in that area it waits instead, never on none" "0 1" "$(na_out=$(printf '%s\n' "$na_file" | keep_placed_areas "$na_prev" "$na_list" "$(printf '9\twatering\n')"); printf '%s %s' "$(printf '%s\n' "$na_out" | grep -c '^unit:')" "$(printf '%s\n' "$na_out" | grep -c '^hold: 7 | why: This look could not work out its area')")"
eq "a unit no look has placed stays as it came" "$na_file" "$(printf '%s\n' "$na_file" | keep_placed_areas "" "$na_list")"
na_two=$(printf 'status: proposed\nunit: 4 | areas: watering\nunit: 7 | why: No file is known for it, so this look could not work out its area | areas: none\n')
eq "two units are never put in one area by the last look" "1" "$(printf '%s\n' "$na_two" | keep_placed_areas "$na_prev" "$na_list" | grep -c '^hold: 7 ')"

section 'a unit the newest look holds is not started from a kept round (drive, #6835)'
# Maya's rooftop-garden app: a short look kept the earlier proposed round, which still names "Soil sensors" (41) and
# "Watering page" (42); the same look held 41 because what is left of it waits on other open issues.
. "$root/scripts/drive/left-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/open-change-lib.sh"
kh_tab=$(printf '\t')
kh_dir=$SUITE_TMP_ROOT/kept-holds; mkdir -p "$kh_dir/bin" "$kh_dir/proj"
printf '#!/bin/sh\nexit 0\n' > "$kh_dir/bin/gh"; chmod +x "$kh_dir/bin/gh"
kh_round=$(printf 'dispatch 42\tWatering page\nhold 41\tSoil sensors\tWhat is left waits for "Moisture probes" to land (after: 40)\nstop: proposal ready for approval\n')
kh_goals=$(printf 'dispatch 41\ndispatch 42\n')
kh_left() ( cd "$kh_dir/proj" && PATH="$kh_dir/bin:$PATH" approval_left_out "$kh_goals" 2>/dev/null )
( cd "$kh_dir/proj" && plan_holds_keep "$kh_round" )
eq "the look's hold lines are kept, and only those" "hold 41${kh_tab}Soil sensors${kh_tab}What is left waits for \"Moisture probes\" to land (after: 40)" "$(cat "$kh_dir/proj/.scratch/drive/plan-holds.txt")"
kh_out=$(kh_left)
eq "the unit the look holds is held, with the look's reason" "1" "$(printf '%s\n' "$kh_out" | grep -c '^held: issue #41 is not started: the newest look holds it (What is left waits for')"
eq "it is not started" "0" "$(printf '%s\n' "$kh_out" | grep -c '^dispatch 41')"
eq "a unit the look does not hold still starts" "1" "$(printf '%s\n' "$kh_out" | grep -c '^dispatch 42')"
# A look made long ago says nothing of the board now.
touch -d '2 hours ago' "$kh_dir/proj/.scratch/drive/plan-holds.txt" 2>/dev/null
eq "a hold from a look over half an hour old is not read" "0" "$(kh_left | grep -c '^held:')"
# A later look with no hold replaces the file, so the unit is free again.
( cd "$kh_dir/proj" && plan_holds_keep "$(printf 'dispatch 41\tSoil sensors\nstop: proposal ready for approval\n')" )
eq "a later look that holds nothing frees the unit" "0" "$(kh_left | grep -c '^held:')"
eq "plan.sh keeps the holds beside the goals" "1" "$(grep -c 'plan_holds_keep "$round"' "$root/scripts/drive/plan.sh")"
rm -rf "$kh_dir"

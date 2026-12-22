section 'a look short of time still starts what the standing round approved (drive, #5344)'
. "$root/scripts/drive/wake-lib.sh"
# Maya's rooftop-garden app: the approval names unit 4 and 7 9, the partial plan prints only unit 4.
sr_plan=$(printf 'dispatch 4\tWater the beds\nnote: this look ran short of time, so it stopped reading GitHub partway and did not check whether finished changes are waiting to land, a release is due, or whether landed work has gone live\n')
sr_whole=$(printf 'dispatch 4\tWater the beds\ndispatch 7 9\tShow the next watering\n')
sr_appr=$(printf 'dispatch 4\tWater the beds\ndispatch 7 9\tShow the next watering\napproved by maya\n')
eq "a plan that stopped reading is partial" "yes" "$(plan_is_partial "$sr_plan")"
eq "a plan that read everything is not" "no" "$(plan_is_partial "$sr_whole")"
eq "against the partial plan, one approved unit looks dropped" "7 9" "$(approved_not_planned "$sr_plan" "$sr_appr")"
eq "wake-check keeps the approval when the plan was partial" "1" "$(grep -c 'plan_is_partial "$(cat .scratch/drive/plan.txt' "$root/scripts/drive/wake-check.sh")"
eq "and says the look ran short of time, not that the goals are gone" "1" "$(grep -c 'kept: this look ran short of time and planned only part of the board' "$root/scripts/drive/wake-check.sh")"

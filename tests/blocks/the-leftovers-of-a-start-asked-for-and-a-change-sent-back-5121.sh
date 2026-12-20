section 'a freed start is told once, a refusal names its change, findings lead the round, the pauser is told (#5121)'
. "$root/scripts/drive/asked-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/fix-side-lib.sh"
lf_t=$(printf '\t')
# Maya's rooftop-garden app: the watering fix waited for the planter list change, which has landed.
lf_c=$(printf '2026-12-04T22:00:00Z\tmaya\tQueue request: start-next #71 by maya\n')
lf_n=$(freed_note "$lf_c" 71 "Fix the watering schedule" "Move the planter list" off)
eq "with Auto Drive off the note says which piece can start and that one press starts it" "1" "$(printf '%s\n' "$lf_n" | grep -c 'can start now.*one press on Start now starts it')"
eq "the note carries no issue number in its words" "0" "$(printf '%s\n' "$lf_n" | grep -v '^<!--' | grep -c '#')"
eq "with Auto Drive on nothing is said" "" "$(freed_note "$lf_c" 71 "Fix the watering schedule" "Move the planter list" on)"
lf_posted=$(printf '%s\n2026-12-05T06:00:00Z\tsipnship[bot]\t%s\n' "$lf_c" "$(printf '%s' "$lf_n" | tr '\n' ' ')")
eq "the note is posted once" "" "$(freed_note "$lf_posted" 71 "Fix the watering schedule" "Move the planter list" off)"
lf_p=$(printf '%s\n2026-12-05T06:05:00Z\tmaya\tQueue request: start-now #71 by maya\n' "$lf_posted")
eq "a press starts that issue" "71" "$(asked_now "$lf_p")"
# A refusal names the change the plan really holds the issue behind.
lf_facts=$(printf 'issue\t71\tFix the watering schedule\tstate:ready\tno\tafter #70\nissue\t70\tMove the planter list\tstate:in-progress\tno\t\n')
lf_h=$(hold_reasons "$lf_facts")
eq "the answer names the title the plan holds it behind" "it waits for \"Move the planter list\"" "$(not_started_why 71 "$lf_h")"
eq "and it is the title in the plan's own hold line" "1" "$(printf '%s\n' "$lf_h" | grep -c "Waits for \"Move the planter list\" to land")"
eq "an issue the plan does not hold names nothing" "" "$(not_started_why 99 "$lf_h")"
# Findings lead.
lf_fu=$(findings_unit "fix-findings 77: the seed list drops a bed" "Seed list fix" "seeds.ts")
eq "a change sent back is a unit that can move" "unit${lf_t}77${lf_t}Seed list fix${lf_t}${lf_t}seeds.ts" "$lf_fu"
eq "any other line makes no unit" "" "$(findings_unit "dispatch 77" x y)"
lf_u=$(printf 'unit\t80\tBed labels\t\tseeds.ts\n%s\n' "$lf_fu")
eq "it leads new work in the same area" "77 80" "$(findings_ahead "$lf_u" "77" | cut -f2 | tr '\n' ' ' | sed 's/ $//')"
# The pauser is told once.
lf_m=$(pauser_note maya 77 "")
eq "whoever paused it is told it is mended" "1" "$(printf '%s\n' "$lf_m" | grep -c '^@maya .*mended and pushed')"
eq "once" "" "$(pauser_note maya 77 "$(printf '%s' "$lf_m" | tr '\n' ' ')")"
eq "nobody known, nothing said" "" "$(pauser_note "" 77 "")"

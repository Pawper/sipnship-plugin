section 'what only a person can do starts no agent (drive, #7298)'
# Maya's rooftop-garden app: all that was left of a change was a recorded run that needs a person at the computer, and
# the round still offered an agent for it, which could only turn it into steps for Maya.
. "$root/tests/plan-ready-case.sh"
po() { PO_W=$1 awk "$LEFT_AWK"'BEGIN { print left_person_only(ENVIRON["PO_W"]) }'; }
eq "a run that needs a person at the machine is a person's" "1" "$(po 'a recorded run with the real sensor, which needs a person at the machine')"
eq "so is a step only the owner can make" "1" "$(po 'a check that only the owner can make')"
eq "a part an agent can build keeps the issue startable" "0" "$(po 'the watering chart; a recorded run needs a person at the machine')"
eq "building something about a person's step is work for an agent" "0" "$(po 'holding an issue whose remainder only a person can do, as Instructions')"
eq "a screen that says it needs a person is built" "0" "$(po 'show that the hose needs a person to turn it')"
eq "nothing left names no person" "0" "$(po '')"
po_row=$(prc_row 61 'Hose timer' 'Keep it.' 'src/water/timer.ts')
po_held=$(plan_case "$po_row" '' 'Left: a recorded run with the real sensor, which needs a person at the machine')
eq "the plan holds it and offers no agent" "1 0" "$(printf '%s\n' "$po_held" | grep -c 'only a person can take') $(printf '%s\n' "$po_held" | grep -c '^61')"
eq "a newer note naming something to build starts it again" "1" "$(plan_case "$po_row" '' 'Left: a run, which needs a person\nLeft: the weekly total' | grep -cF 'Hose timer (left: the weekly total)')"
unset -f po

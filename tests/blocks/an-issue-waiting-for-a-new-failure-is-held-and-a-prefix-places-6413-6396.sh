section 'an issue waiting for a new failure is held until it changes, and a first line of name prefixes places it (drive)'
. "$root/tests/plan-ready-case.sh"
wf_tab=$(printf '\t')
wf_row=$(prc_row 51 'Watering page fails once a week' 'A check on the rooftop-garden page failed once.')
eq "a note that the issue waits for a new failure holds it" "hold" "$(plan_case "$wf_row" '' 'Nothing was built here: waits for a new failure of the watering check' | cut -f1)"
eq "the hold says in plain words what it waits for" "yes" "$(plan_case "$wf_row" '' 'Nothing was built here: waits for a new failure of the watering check' | grep -qF 'It waits for the next failure' && echo yes || echo no)"
eq "a change to the issue after the note proposes it again" "51" "$(plan_case "$(printf 'issue\t51\tWatering page fails once a week\tstate:ready\t2026-12-04T10:00:00Z\tA check failed once.\t\t\n')" '' 'Nothing was built here: waits for a new failure\n<built-at 2026-12-04T09:00:00Z>' | cut -f1)"
eq "an issue with no such note is proposed" "51" "$(plan_case "$wf_row" '' '' | cut -f1)"
eq "a bare name prefix on the first line is a path, so the issue is placed" "docs/x.md,hold-" "$(plan_case "$(prc_row 52 'Drive notes' 'x' 'hold- docs/x.md')" '' '' | cut -f3)"
eq "a release that also leaves a Left line still holds an issue waiting for a new failure" "hold" "$(plan_case "$wf_row" '' 'Nothing was built here: nothing buildable\nLeft: finding the cause, which needs the next failure to print its trace' | cut -f1)"
eq "the drive's own status note a few minutes later does not lift the hold" "hold" "$(plan_case "$(printf 'issue\t51\tWatering page fails once a week\tstate:ready\t2026-12-04T10:00:00Z\tA check failed once.\t\t\n')" '' 'Nothing was built here: waits for a new failure\n<built-at 2026-12-04T09:00:00Z>
<!-- sipnship-status -->Set back to ready at 9:33 AM, nobody was on it.' | cut -f1)"
wf_old=$(printf '%b' 'Left: the rest of the watering check\nNothing was built here: the issue waits for a new failure of the watering check')
eq "a newer release that waits for a new failure holds an issue an older note left a part of" "hold" "$(plan_case "$wf_row" '' "$wf_old" | cut -f1)"
eq "and the hold says what it waits for" "yes" "$(plan_case "$wf_row" '' "$wf_old" | grep -qF 'It waits for the next failure' && echo yes || echo no)"

section 'an issue whose only remainder is a design call is held until it changes or the design lands (drive)'
. "$root/tests/plan-ready-case.sh"
dc_row=$(prc_row 51 'Bed map page' 'Show the beds of the rooftop garden.')
# dc_first FACTS COMMENTS: "hold" or "51", what the plan does with issue 51 when it has COMMENTS.
dc_first() { plan_case "$1" '' "$2" | awk -F'\t' '$1 == "hold" && $2 == 51 { print "hold"; exit } $1 == 51 { print 51; exit }'; }
dc_left='Left: a design call on how shaded beds are drawn; the legend needs a design first | areas: beds'
dc_none='Nothing was built here: nothing can be built yet'
dc_held=$(printf '%s\n%s' "$dc_left" "$dc_none")

eq "a release with nothing built and only design work left holds the issue" "hold" "$(dc_first "$dc_row" "$dc_held")"
eq "the hold says it waits on a design call, and on what" "yes" "$(plan_case "$dc_row" '' "$dc_held" | grep -q 'It waits on a design call.*how shaded beds are drawn' && echo yes || echo no)"
eq "so it does when the note of what is left follows the release" "hold" "$(dc_first "$dc_row" "$(printf '%s\n%s' "$dc_none" "$dc_left")")"
eq "and when the release note carries it itself" "hold" "$(dc_first "$dc_row" 'Nothing was built here: nothing can be built yet\nLeft: the design decision on the legend')"
eq "a release that says all that is left needs a design call holds too" "hold" "$(dc_first "$dc_row" 'Nothing was built here: everything left needs a design call first\nLeft: the shaded beds and the legend')"
eq "a part an agent can build keeps the issue in the plan" "51" "$(dc_first "$dc_row" "$(printf '%s\n%s' 'Left: the legend needs a design call; the bed list page' "$dc_none")")"
eq "so does building from a design" "51" "$(dc_first "$dc_row" "$(printf '%s\n%s' 'Left: build the legend from the design decision' "$dc_none")")"
eq "with no release of nothing built, the note is only what is left" "51" "$(dc_first "$dc_row" "$dc_left")"
eq "a change to the issue after the release proposes it again" "51" "$(dc_first "$(printf 'issue\t51\tBed map page\tstate:ready\t2026-12-04T10:00:00Z\tShow the beds.\t\t\n')" "$(printf '%s\n%s' "$dc_left" 'Nothing was built here: nothing can be built yet\n<built-at 2026-12-04T09:00:00Z>')")"
dc_named=$(printf '%s\n%s' 'Left: the legend, which needs the design #70' "$dc_none")
eq "a design it names that is still open holds it" "hold" "$(dc_first "$(printf '%s\n%s' "$dc_row" "$(prc_row 70 'Legend design' 'Draw the legend.')")" "$dc_named")"
eq "once that design has landed the issue is proposed again" "51" "$(dc_first "$dc_row" "$dc_named")"

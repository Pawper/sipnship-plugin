section 'a wait stays until it is over, and a note opening with a wait for a new failure holds (drive)'
. "$root/tests/plan-ready-case.sh"
ws_row=$(prc_row 51 'Watering page fails once a week' 'A check on the rooftop-garden page failed once.')
ws_two=$(printf '%s\n%s' "$ws_row" "$(prc_row 70 'Soil probe readings' 'Store the readings.')")
# ws_first FACTS COMMENTS: "hold" or "51", what the plan does with issue 51 when it has COMMENTS.
ws_first() { plan_case "$1" '' "$2" | awk -F'\t' '$1 == "hold" && $2 == 51 { print "hold"; exit } $1 == 51 { print 51; exit }'; }

eq "a note opening with a wait for a new failure holds, whatever its Left words say" "hold" "$(ws_first "$ws_row" 'Nothing was built here: waits for a new failure: no run has failed\nLeft: finding the cause; there is no trace to read')"
eq "the same words later in a note with its own next piece do not" "51" "$(ws_first "$ws_row" 'Nothing was built here: too large; one part waits for a new failure\nLeft: the watering page')"

ws_waited='Left: the chart, which waits on #70'
ws_later='Nothing was built here: the chart cannot be drawn yet (#70)\nLeft: the chart, once the readings are stored (#70)'
eq "a later note that drops the words of a wait keeps the wait" "hold" "$(ws_first "$ws_two" "$(printf '%s\n%s' "$ws_waited" "$ws_later")")"
eq "the wait ends when the issue it names has closed" "51" "$(ws_first "$ws_row" "$(printf '%s\n%s' "$ws_waited" 'Left: the chart (#70)')")"
eq "a note that says the wait is over ends it" "51" "$(ws_first "$ws_two" "$(printf '%s\n%s\n%s' "$ws_waited" 'The wait is over.' 'Left: the chart')")"
eq "so does one that says it no longer waits on that issue" "51" "$(ws_first "$ws_two" "$(printf '%s\n%s' "$ws_waited" 'Left: the chart, which no longer waits on #70')")"
eq "one that names another issue leaves it" "hold" "$(ws_first "$ws_two" "$(printf '%s\n%s' "$ws_waited" 'Left: the chart, which no longer waits on #71')")"

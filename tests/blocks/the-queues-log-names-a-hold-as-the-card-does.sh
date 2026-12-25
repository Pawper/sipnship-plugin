section "the queue's log names a hold as the card does"
# Maya's rooftop-garden app: 48 (watering page) paused by maya, 51 (frost alert) held, 52 (seed list) held through
# its issue. The label says nothing of who, so the queue keeps it from the request it honoured.
hn=$(mktemp -d)
hn_run() { flaky_dir="$hn" sh -c '. "$1"; . "$2"; flaky_dir=$4; eval "$3"' sh "$root/templates/scripts/ci/waiting-hold-lib.sh" "$root/templates/scripts/ci/queue/pause.sh" "$1" "$hn"; }
eq "a paused change with no record is named alone" " #48" "$(hn_run 'paused_names 48')"
hn_run 'record_by pause.by 48 maya'
eq "a paused change says who paused it" " #48 (paused by maya) #49" "$(hn_run 'paused_names "48 49"')"
hn_run 'record_keep pause.by 49'
eq "a record goes with its label" " #48" "$(hn_run 'paused_names 48')"
eq "a hold nobody can be traced to is held for a read" " #51 (held for you to read)" "$(hn_run 'held_each 51 ""')"
hn_run 'record_by hold.by 51 "maya	Held to wait its turn: waits for #48"'
eq "a hold to wait says it waits its turn" " #51 (waiting its turn)" "$(hn_run 'held_each 51 ""')"
hn_run 'record_by hold.by 51 "maya	Held for you to read: the frost wording"'
eq "a hold to read says so" " #51 (held for you to read)" "$(hn_run 'held_each 51 ""')"
hn_run 'record_by hold.by 51 "maya	until the sensor is in"'
eq "any other requested hold names who asked, once" " #51 (held at maya's request)" "$(hn_run 'held_each 51 ""')"
hn_run 'record_by hold.by 51'
eq "a released hold leaves no record" "" "$(cat "$hn/hold.by")"
eq "a change held through its issue keeps the issue's words" " #52 (its issue #12 is waiting on you)" "$(hn_run 'held_each 52 "52	12"')"
# The pause request itself leaves the record, and resume takes it away.
hn_req() { hn_run "gh_write() { :; }; gh() { echo '$2'; }; requests_answer() { :; }; pause_restart() { :; }; pause_stop() { :; }; say() { :; }; requests_pause r1 $1 48 maya"; }
hn_req pause queue:paused
eq "an honoured pause records who asked" " #48 (paused by maya)" "$(hn_run 'paused_names 48')"
hn_req resume ready
eq "a resume takes the record away" " #48" "$(hn_run 'paused_names 48')"
rm -rf "$hn"

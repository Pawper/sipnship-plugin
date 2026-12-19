section 'a start the builder asked for and was answered not started still leads the next round (drive, #4130)'
. "$root/scripts/drive/asked-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"
as_t=$(printf '\t')
# Maya's rooftop-garden app: two fixes for the watering schedule were asked for; one was answered "not started" because it waited for a change.
as_c=$(printf '2026-12-04T22:00:00Z\tmaya\tQueue request: start-next #71 by maya\n2026-12-04T22:00:05Z\tsipnship[bot]\tQueue answer: start-next #71: not started, it waits for "Move the planter list" and leads the next round once that lands\n2026-12-04T22:01:00Z\tmaya\tQueue request: start-next #72 by maya\n')
eq "a request answered not started is still alive" "71 72" "$(asked_cancelled "$as_c" "$(asked_issues "$as_c")")"
as_x=$(printf '%s\n2026-12-05T06:00:00Z\tsipnship[bot]\tQueue answer: start-next #71: cancelled\n' "$as_c")
eq "only the builder taking it back ends it" "72" "$(asked_cancelled "$as_x" "$(asked_issues "$as_x")")"
# With one slot and several units, the unit carrying an asked issue is the one that gets it, however the rest rank.
as_u=$(printf 'unit\t80 81 82\tBed labels | Bed colours | Bed icons\tShare a file\ta.ts\nunit\t71\tWatering schedule fix\t\tb.ts\nunit\t90\tSoil notes\t\tc.ts\n')
eq "with one slot, the asked unit takes it over a larger bundle" "dispatch 71${as_t}Watering schedule fix" "$(apply_units "$(printf 'dispatch 1\tx\n')" "$as_u" 1 "" "" "71" | grep '^dispatch ')"
eq "and the larger bundle is the one deferred" "1" "$(apply_units "$(printf 'dispatch 1\tx\nstop: nothing\n')" "$as_u" 1 "" "" "71" | grep -c '^defer 2 unit')"

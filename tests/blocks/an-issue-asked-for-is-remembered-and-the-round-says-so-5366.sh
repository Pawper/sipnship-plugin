section 'an issue asked for with start next stays first after its request is out of reach, and the round says it was asked for (drive, #5366)'
. "$root/scripts/drive/asked-lib.sh"
. "$root/scripts/drive/propose-lib.sh"
ak_d=$(mktemp -d); ak_t=$(printf '\t')
# Maya's rooftop-garden app: the watering fix was asked for and answered "not started"; later looks no longer read that far back.
ak_c=$(printf '2026-12-21T20:44:06Z\tmaya\tQueue request: start-next #71 by maya\n2026-12-21T21:26:53Z\tsipnship[bot]\tQueue answer: start-next #71: not-started: this run starts no builds; it stays first in line.\n')
eq "the request is read" "71" "$(asked_kept "$ak_c" "$ak_d/asked.tsv")"
eq "a later look without the request still puts it first" "71" "$(asked_kept "$(printf '2026-12-22T09:00:00Z\tsipnship[bot]\tProposed next round: 2 agents.\n')" "$ak_d/asked.tsv")"
eq "a newer request joins behind it" "71 72" "$(asked_kept "$(printf '2026-12-22T10:00:00Z\tmaya\tQueue request: start-next #72 by maya\n')" "$ak_d/asked.tsv")"
eq "the builder taking it back ends it" "72" "$(asked_kept "$(printf '2026-12-22T11:00:00Z\tsipnship[bot]\tQueue answer: start-next #71: cancelled\n')" "$ak_d/asked.tsv")"
eq "and it stays ended" "72" "$(asked_kept "" "$ak_d/asked.tsv")"
ak_round=$(printf 'dispatch 72%sWatering schedule fix\nhold 73%sSoil notes%sAfter: Planter list [shares: beds.ts] (after: 74)\n' "$ak_t" "$ak_t" "$ak_t")
ak_units=$(printf 'unit\t72\tWatering schedule fix\t\tbeds.ts\n')
ak_file=$(ASKED_ISSUES="72 73" round_file "$ak_round" "$ak_units" "" "$(printf '72\n73\n')" "")
eq "the round's note says the unit was asked for" "1" "$(printf '%s\n' "$ak_file" | grep -c '^unit: 72 | why: You asked for this with Start this next')"
eq "a held one says what it waits for and that it was asked for" "1" "$(printf '%s\n' "$ak_file" | grep -c '^hold: 73 | why: Waits for "Planter list" to land first.*you asked for it')"
eq "an unasked round says neither" "0" "$(ASKED_ISSUES= round_file "$ak_round" "$ak_units" "" "$(printf '72\n73\n')" "" | grep -c 'asked for')"

section 'the drain says where each stretch of a round goes (queue, #4811)'
# On 2026-12-17 three laps of 96, 86 and 114 seconds hid what they held: landing an earlier batch, the choosing, a batch cut. Each stretch now has its own lap.
dl_q="$root/templates/scripts/ci"
dl_has() { grep -c "$2\"" "$1" | sed 's/^[1-9][0-9]*$/1/'; }
for dl_lap in "listing the open changes and settling open batches" "putting the rush list, stuck builds and one retry each right" "telling SipNShip the open changes and what needs attention" "reading each change for the round (round_read)" "reading each open change" "choosing what is green and reading the others"; do
  eq "the round has a lap named: $dl_lap" "1" "$(grep -c "gather_lap \"$dl_lap" "$dl_q/merge-queue.sh" | sed 's/^[1-9][0-9]*$/1/')"
done
for dl_lap in "telling SipNShip the batch is cut and answering requests" "reading whether it is held" "reading its labels" "fetching its head"; do
  eq "the batch has a lap named: $dl_lap" "1" "$(grep -c "b_lap \"[^\"]*$dl_lap" "$dl_q/queue/batch.sh" | sed 's/^[1-9][0-9]*$/1/')"
done
# Order: each lap ends the stretch it names, so the first of the round comes before the reading of changes, which comes before the choosing.
eq "the laps of a round are in the order the work is done" "1 2 3 4 5 6" "$(for dl_lap in "listing the open changes" "reading each open change" "putting the rush list" "telling SipNShip the open changes" "reading each change for the round" "choosing what is green"; do grep -n "gather_lap \"$dl_lap" "$dl_q/merge-queue.sh" | head -n 1 | cut -d: -f1; done | awk 'NR > 1 && $1 <= prev { bad = 1 } { prev = $1 } END { print bad ? "out of order" : "1 2 3 4 5 6" }')"
eq "a lap says how long its stretch took, in the drain's own words" "  timing: reading each change for the round (round_read) took 5s" "$( ( say() { echo "$*"; }; date() { echo 1005; }; . "$dl_q/queue/gather-time.sh"; gl_t=1000; gather_lap "reading each change for the round (round_read)" ) )"
eq "merge-queue.sh did not grow, since it may only shrink" "1" "$([ "$(wc -l < "$dl_q/merge-queue.sh" | tr -d ' ')" -le 362 ] && echo 1 || echo 0)"
eq "the repository's copies are the same" "same same" "$( [ ! -f "$root/../scripts/ci/merge-queue.sh" ] && echo same || { cmp -s "$dl_q/merge-queue.sh" "$root/../scripts/ci/merge-queue.sh" && echo same; } ) $( [ ! -f "$root/../scripts/ci/queue/batch.sh" ] && echo same || { cmp -s "$dl_q/queue/batch.sh" "$root/../scripts/ci/queue/batch.sh" && echo same; } )"

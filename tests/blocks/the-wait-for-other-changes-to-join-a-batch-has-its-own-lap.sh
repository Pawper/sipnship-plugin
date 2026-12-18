section 'the wait for other changes to join a batch has its own lap (queue, #3879)'
# On 2026-12-17 a batch of Maya's rooftop-garden change waited five minutes for others and the log called it "making the lists and the status page".
lp_b="$root/templates/scripts/ci/queue/batch.sh"
lp_line=$(grep -n '^gather_more; b_lap' "$lp_b" | head -n 1 | cut -d: -f2-)
lp_run() (
  . "$root/templates/scripts/ci/queue/rules-place.sh" 2>/dev/null
  b_lap() { echo "lap: $1"; }
  gather_more() { echo "gathering"; }
  eval "$lp_line"
)
eq "the gathering is followed by a lap that names the wait" "gathering lap: waiting for other changes to join" "$(lp_run | tr '\n' ' ' | sed 's/ $//')"
eq "the lap sits right after gather_more, so the wait is not counted into the lists" "1" "$(grep -c '^gather_more; b_lap "waiting for other changes to join"$' "$lp_b")"
eq "what comes before the wait has its own lap, so the wait carries only itself" "1" "$(grep -c 'b_merged=\$((b_merged + 1)); b_lap "#\$pr: recording it in the batch"' "$lp_b")"
eq "the lap that follows the wait is still the lists, after it" "1" "$(grep -c 'b_lap "making the lists and the status page' "$lp_b")"
eq "the repository's copy is the same" "same" "$( [ ! -f "$root/../scripts/ci/queue/batch.sh" ] && echo same; [ -f "$root/../scripts/ci/queue/batch.sh" ] && cmp -s "$lp_b" "$root/../scripts/ci/queue/batch.sh" && echo same )"

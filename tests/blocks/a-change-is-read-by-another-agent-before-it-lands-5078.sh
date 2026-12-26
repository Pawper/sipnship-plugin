section 'a change is read by another agent before it lands, by readers its size asks, and a finding stands only if it is not refuted (drive)'
# The sample project is Maya's rooftop-garden app: her frost-alert change.
. "$root/scripts/drive/reading-lib.sh"
rd_tab=$(printf '\t')
rd_f() { printf '%s\t%s\t%s\n' "$1" "$2" "$3"; }
eq "a change with no code gets one reader" "one" "$(reading_readers "$(rd_f 12 2 specs/012-frost/spec.md)")"
eq "a few lines to an unshared file get the first reader only" "first" "$(reading_readers "$(rd_f 3 1 packages/web/src/frost-alert.ts)")"
eq "a few lines to shared code get both readers" "both" "$(reading_readers "$(rd_f 3 1 packages/core/src/frost-alert.ts)")"
eq "a larger change gets both readers" "both" "$(reading_readers "$(rd_f 90 4 packages/web/src/frost-alert.ts)")"
eq "a finding the refuter showed wrong is not shown; one it could not is" "Frost alerts never reach Maya's phone." \
  "$(reading_standing "refuted${rd_tab}Name could be clearer.
stands${rd_tab}Frost alerts never reach Maya's phone.")"
rd_c="$(reading_line abc123 reading 0)
$(reading_line abc123 sent-back 2)
$(reading_line old999 sound 0)"
eq "the latest reading of the head counts" "sent-back" "$(reading_state "$rd_c" abc123)"
eq "a reading of another head says nothing" "none" "$(reading_state "$rd_c" def456)"
eq "a change being read or sent back is held from a batch; a sound one is not" "held held free free" \
  "$(for s in reading sent-back sound none; do reading_holds $s && printf 'held ' || printf 'free '; done | sed 's/ $//')"
eq "a reader is never the builder, and a third reading is an ask" "same-agent ask ok" \
  "$(reading_may_start a1 a1 0) $(reading_may_start a1 b2 2) $(reading_may_start a1 b2 1)"

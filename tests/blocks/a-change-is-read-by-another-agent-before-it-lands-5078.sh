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
# The queue keeps a change out of a batch while it is being read or sent back, on Maya's frost-alert change (#42).
rb_dir=$(mktemp -d)
rb_run() ( . "$root/templates/scripts/ci/queue/batch-held.sh"
  QUEUE_RULES_LIB="$root/templates/scripts/ci/rules-lib.sh"
  pr_field() { echo sha42; }
  gh() { case "$*" in *"/comments"*) cat "$rb_dir/cm" 2>/dev/null || true ;; esac; }
  batch_reading_why 42 )
: > "$rb_dir/cm"
eq "a change nothing has read is free" "" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n' > "$rb_dir/cm"
eq "a change being read is held" "another agent is still reading it" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n' > "$rb_dir/cm"
eq "a change sent back is held" "another agent read it and sent it back with something to fix" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n<!-- sipnship-reading head=sha42 state=sound findings=0 -->\n' > "$rb_dir/cm"
eq "a change read again and sound is free" "" "$(rb_run)"
printf '<!-- sipnship-reading head=old11 state=sent-back findings=2 -->\n' > "$rb_dir/cm"
eq "a reading of an earlier commit holds nothing" "" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n' > "$rb_dir/cm"
eq "the hold is off when the rule is" "" "$(QUEUE_READING_HOLD=off rb_run)"
printf 'change-read 2026-12-28\n' > "$rb_dir/off"
eq "with the rule turned off on Rules the queue holds nothing, and the drive starts no reading" " no yes" \
  "$(RULES_OFF_FILE="$rb_dir/off" rb_run) $(RULES_OFF_FILE="$rb_dir/off" reading_rule_on && echo yes || echo no) $(RULES_OFF_FILE="$rb_dir/none" reading_rule_on && echo yes || echo no)"
# The step of the checks job holds it for an agent without hooks: only a change sent back fails.
rb_check() { ( cd "$rb_dir" && printf '#!/bin/sh\ncase "$*" in *pulls/42*) echo sha42 ;; *) cat "%s" ;; esac\n' "$rb_dir/cm" > gh && chmod +x gh && PATH="$rb_dir:$PATH" RULES_OFF_FILE="${1:-$rb_dir/none}" sh "$root/templates/scripts/ci/reading-check.sh" 42 >/dev/null 2>&1 ); echo $?; }
printf '<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n' > "$rb_dir/cm"
eq "the check fails a change sent back, and passes it with the rule off" "1 0" "$(rb_check) $(rb_check "$rb_dir/off")"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n' > "$rb_dir/cm"
eq "a change still being read does not fail the check" "0" "$(rb_check)"
rm -rf "$rb_dir"

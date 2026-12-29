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
# The gh stand-in answers a comments read as GitHub's read answers it: author, kind, tie, what its app may do, mark.
rb_by() { while IFS= read -r rb_l; do printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$rb_l"; done; }
rb_own() { rb_by maya User OWNER none; }
rb_run() ( . "$root/templates/scripts/ci/queue/batch-held.sh"
  QUEUE_RULES_LIB="$root/templates/scripts/ci/rules-lib.sh"
  pr_field() { echo sha42; }
  gh() { case "$*" in *"/comments"*) cat "$rb_dir/cm" 2>/dev/null || true ;; *collaborators/sam/*) echo write ;; *collaborators/*) echo read ;; esac; }
  batch_reading_why 42 )
: > "$rb_dir/cm"
eq "a change nothing has read is free" "" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n' | rb_own > "$rb_dir/cm"
eq "a change being read is held" "another agent is still reading it" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n' | rb_own > "$rb_dir/cm"
eq "a change sent back is held" "another agent read it and sent it back with something to fix" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n<!-- sipnship-reading head=sha42 state=sound findings=0 -->\n' | rb_own > "$rb_dir/cm"
eq "a change read again and sound is free" "" "$(rb_run)"
printf '<!-- sipnship-reading head=old11 state=sent-back findings=2 -->\n' | rb_own > "$rb_dir/cm"
eq "a reading of an earlier commit holds nothing" "" "$(rb_run)"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n' | rb_own > "$rb_dir/cm"
eq "the hold is off when the rule is" "" "$(QUEUE_READING_HOLD=off rb_run)"
printf 'change-read 2026-12-28\n' > "$rb_dir/off"
eq "with the rule turned off on Rules the queue holds nothing, and the drive starts no reading" " no yes" \
  "$(RULES_OFF_FILE="$rb_dir/off" rb_run) $(RULES_OFF_FILE="$rb_dir/off" reading_rule_on && echo yes || echo no) $(RULES_OFF_FILE="$rb_dir/none" reading_rule_on && echo yes || echo no)"
# What the builder chose on Rules to have read: changes agents build unless they said otherwise.
rb_wants() ( RULES_OFF_FILE="$rb_dir/$1" QUEUE_RULES_LIB="$root/templates/scripts/ci/rules-lib.sh"; export RULES_OFF_FILE
  cd "$rb_dir" && reading_wanted "$2" "$3" && echo yes || echo no )
printf 'reads-every-change 2026-12-28\n' > "$rb_dir/every"
printf 'reads-shared-only 2026-12-28\n' > "$rb_dir/shared"
eq "with no choice made, a change an agent built is read and a person's is not" "yes no" "$(rb_wants none agent src/garden.ts) $(rb_wants none person src/garden.ts)"
eq "every change reads a person's too, and the rule stays on" "yes yes" "$(rb_wants every person src/garden.ts) $(RULES_OFF_FILE="$rb_dir/every" reading_rule_on && echo yes || echo no)"
eq "narrowed to shared code, sign-in, money or data, a change elsewhere is not read" "no yes yes yes no" \
  "$(rb_wants shared agent src/garden.ts) $(rb_wants shared agent src/sign-in.ts) $(rb_wants shared agent src/billing/plan.ts) $(rb_wants shared agent migrations/0002_beds.sql) $(rb_wants shared person src/sign-in.ts)"
rb_narrow() ( . "$root/templates/scripts/ci/queue/batch-held.sh"
  QUEUE_RULES_LIB="$root/templates/scripts/ci/rules-lib.sh" RULES_OFF_FILE="$rb_dir/shared"
  pr_field() { echo sha42; }
  gh() { case "$*" in *"/files"*) printf '%s\n' "$1" >/dev/null; cat "$rb_dir/files" ;; *"/comments"*) cat "$rb_dir/cm" ;; *) echo read ;; esac; }
  batch_reading_why 42 )
printf '<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n' | rb_own > "$rb_dir/cm"
printf 'src/garden.ts\n' > "$rb_dir/files"
eq "narrowed, the queue holds no change that touches none of them" "" "$(rb_narrow)"
printf 'src/sign-in.ts\n' > "$rb_dir/files"
eq "and still holds one that does" "another agent read it and sent it back with something to fix" "$(rb_narrow)"
# The step of the checks job holds it for an agent without hooks: only a change sent back fails.
rb_check() { ( cd "$rb_dir" && printf '#!/bin/sh\ncase "$*" in *pulls/42*) echo sha42 ;; *collaborators/sam/*) echo write ;; *collaborators/*) echo read ;; *) cat "%s" ;; esac\n' "$rb_dir/cm" > gh && chmod +x gh && PATH="$rb_dir:$PATH" RULES_OFF_FILE="${1:-$rb_dir/none}" sh "$root/templates/scripts/ci/reading-check.sh" 42 >/dev/null 2>&1 ); echo $?; }
printf '<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n' | rb_own > "$rb_dir/cm"
eq "the check fails a change sent back, and passes it with the rule off" "1 0" "$(rb_check) $(rb_check "$rb_dir/off")"
printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n' | rb_own > "$rb_dir/cm"
eq "a change still being read does not fail the check" "0" "$(rb_check)"
# Anyone may be able to comment: only a mark from someone who may write to the repository counts.
rb_back='<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->'
rb_ok='<!-- sipnship-reading head=sha42 state=sound findings=0 -->'
for rb_who in "stranger User NONE none" "reader User COLLABORATOR none" "helper[bot] Bot NONE none"; do
  set -f; set -- $rb_who; set +f
  printf '%s\n' "$rb_back" | rb_by "$@" > "$rb_dir/cm"
  eq "$1: a sent-back mark holds nothing and fails no check" " 0" "$(rb_run) $(rb_check)"
  { printf '%s\n' "$rb_back" | rb_own; printf '%s\n' "$rb_ok" | rb_by "$@"; } > "$rb_dir/cm"
  eq "$1: a sound mark releases nothing" "another agent read it and sent it back with something to fix 1" "$(rb_run) $(rb_check)"
done
for rb_who in "sam User COLLABORATOR none" "sipnship[bot] Bot NONE write" "builder[bot] Bot NONE write"; do
  set -f; set -- $rb_who; set +f
  printf '%s\n' "$rb_back" | rb_by "$@" > "$rb_dir/cm"
  eq "$1 may write: its sent-back mark holds and fails the check" "another agent read it and sent it back with something to fix 1" "$(rb_run) $(rb_check)"
done
{ printf '%s\n' "$rb_back" | rb_own; printf '%s\n' "$rb_ok" | rb_by stranger User NONE none; } > "$rb_dir/cm"
eq "the drive reads the same marks, so a stranger's changes nothing there either" "sent-back" \
  "$(gh() { case "$*" in *"/comments"*) cat "$rb_dir/cm" ;; *) echo read ;; esac; }
     reading_state "$(QUEUE_RULES_LIB="$root/templates/scripts/ci/rules-lib.sh" reading_comments 42)" sha42)"
rm -rf "$rb_dir"

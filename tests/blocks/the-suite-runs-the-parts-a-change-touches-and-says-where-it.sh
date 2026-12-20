section 'the suite runs the parts a change touches, and says where it is'
# A small suite of its own: two parts, one block each naming a file.
pt=$(mktemp -d); pt_c=console
printf '# parts\nalpha the watering block\nbeta the beds block\n' > "$pt/parts.txt"
printf "section 'the watering block'\neq a 1 1 # scripts/sync/sync-lib.sh\nsection 'the beds block'\neq b 1 1 # hooks/scripts/lib.sh\n" > "$pt/suite.sh"
pt_of() { (unset SUITE_BLOCKS SUITE_DEALT_PART; PARTS_FILE="$pt/parts.txt"; part_names >/dev/null; parts_touching "$@" < "$pt/suite.sh" | tr '\n' ' ' | sed 's/ $//'); }
eq "a file a block names selects that block's part, as git prints the path" "alpha" "$(pt_of plugin/scripts/sync/sync-lib.sh)"
eq "two files select both parts, in the parts file's order" "alpha beta" "$(pt_of plugin/hooks/scripts/lib.sh plugin/scripts/sync/sync-lib.sh)"
eq "a file nothing names selects nothing" "" "$(pt_of plugin/scripts/queue/other.sh)"
eq "the real suite: a sync file selects the template refresh part, and the console's files only the console" "yes yes" "$(suite_text "$root/tests/run.sh" | parts_touching plugin/scripts/sync/sync-lib.sh | grep -qx shell-1 && echo yes) $([ "$(suite_text "$root/tests/run.sh" | parts_touching plugin/$pt_c/connect.js)" = console ] && echo yes)"
pt_out=$(cd "$root" && RUN_PART= RUN_ROOT=$root sh tests/run.sh --touching nothing/names/$pt_c.sh 2>&1)
eq "--touching with nothing named says so and runs nothing" "touching: no part of the suite names those files; nothing to run (sh tests/run.sh --part NAME runs one part)" "$pt_out"
eq "each block's name and time are printed as it goes, a total at the end, and a block over two minutes is named slow" "1 yes 1" "$(grep -c "time  %s: %ss (limit" "$root/tests/parts-lib.sh") $([ "$(grep -c "total  %ss over" "$root/tests/run.sh")" -ge 1 ] && echo yes) $(grep -c "slow  %s: %ss (over two minutes)" "$root/tests/parts-lib.sh")"


section 'a change to shared code joins the batch, and a failed batch names its culprit'
. "$root/templates/scripts/ci/queue/shared-batch.sh"
. "$root/templates/scripts/ci/queue/halve.sh"
sb_globs='src/lib/*
# a comment
scripts/build/*'
sb_rows=$(printf '601\tsrc/beds.ts\n602\tsrc/lib/water.ts\n603\tsrc/shed.ts\n')
eq "a change to shared code joins the batch when no one else edits its files" "" "$(shared_defer "$sb_rows" "$sb_globs")"
sb_rows=$(printf '601\tsrc/lib/water.ts\n602\tsrc/lib/water.ts\n603\tsrc/shed.ts\n')
eq "a change to shared code waits for the next batch when an earlier member edits one of its files" "602" "$(shared_defer "$sb_rows" "$sb_globs")"
eq "the later change is the one that waits, even when the earlier is not shared code of its own" "602" "$(shared_defer "$(printf '601\tsrc/water.ts\n602\tsrc/lib/pump.ts\n602\tsrc/water.ts\n')" "$sb_globs")"
eq "two changes outside shared code that share a file are left to the batch itself" "" "$(shared_defer "$(printf '601\tsrc/water.ts\n602\tsrc/water.ts\n')" "$sb_globs")"
eq "a change that waits does not hold the files of the ones after it" "602" "$(shared_defer "$(printf '601\tsrc/lib/a.ts\n602\tsrc/lib/a.ts\n602\tsrc/lib/b.ts\n603\tsrc/lib/b.ts\n')" "$sb_globs")"
eq "an empty list of shared code defers nothing" "" "$(shared_defer "$sb_rows" "")"
eq "the line a waiting change carries says why, in words" "#602 not tried: it edits shared code that another change in this batch also edits, so it waits for the next batch." "$(shared_hold_said 602)"
eq "the dropped card says what happened and that the rest are landing" "Its tests failed when tested with the others, so it was taken out and its agent is fixing it. The rest are landing." "$(culprit_say 701 '')"
cu=$(mktemp -d); mkdir -p "$cu/bin"
printf '#!/bin/sh\ncase "$*" in\n  *pulls/701/files*) echo "src/beds.ts src/beds.test.ts" ;;\n  *pulls/702/files*) echo "src/shed.ts" ;;\n  *pulls/703/files*) echo "src/water.ts" ;;\nesac\n' > "$cu/bin/gh"; chmod +x "$cu/bin/gh"
eq "the failed test file names the one member whose files it follows" "701" "$(PATH="$cu/bin:$PATH" batch_culprit "701 702 703" "src/beds.test.ts > a bed keeps its count")"
eq "a failure that follows no member's files names nobody, so the batch halves" "" "$(PATH="$cu/bin:$PATH" batch_culprit "701 702 703" "packages/other/thing.test.ts > x")"
eq "a failure that follows two members' files names nobody either" "" "$(PATH="$cu/bin:$PATH" batch_culprit "701 702 703" "src/beds.test.ts > a
src/shed.ts > b")"
eq "no failed test names nobody" "" "$(PATH="$cu/bin:$PATH" batch_culprit "701 702" "")"
eq "the queue runs the shared hold ahead of a round's landing, and names the culprit before halving" "1 1" "$(grep -c 'shared_hold "\$2"' "$root/templates/scripts/ci/queue/lone.sh") $(grep -c 'batch_culprit "\$br_members"' "$root/templates/scripts/ci/queue/halve.sh")"
eq "the copies under the templates are the queue's own" "yes" "$(for f in queue/shared-batch queue/halve queue/lone merge-queue; do cmp -s "$root/../scripts/ci/$f.sh" "$root/templates/scripts/ci/$f.sh" || { echo "no $f"; exit; }; done; echo yes)"


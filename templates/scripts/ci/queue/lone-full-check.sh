#!/bin/sh
# Full check before landing (#6880), part of queue/serial.sh. A lone code change does not merge on its own checks, which
# run only the parts its files call for and left main to a second, full run after it. It goes into a batch, whose one
# full run tests it before it lands, and main is then exactly that code.
#
# The two kinds of lone change that keep landing at once under "!prove-once" (the owner's answers of 29 December 2026,
# 9:53 PM). Each rule is one line, to switch by itself.
# lone_release BASE HEAD: a release of only its own version files (#4805, queue/release-alone.sh).
lone_release() { command -v release_files_only >/dev/null 2>&1 && [ "$(release_files_only "$(gitb diff --name-only "$1" "$2" 2>/dev/null)")" = yes ] && [ "$(release_version_only "$1" "$2")" = yes ]; }
# lone_docs CLASSES RULES: a change whose files call for no test part, app or screens job: docs alone.
lone_docs() { [ -z "$(proof_missing "$1" "$2" '')" ]; }
# lone_batched: as serial_one asks it, with its values (po_on, merge_base, head, pr_classes, rules, because, pr). True when
# the change is left for a batch of its own. A rush one proven on its test head (QUEUE_CHAIN_PROVEN) lands as before. A
# member a batch dropped keeps the reason it was dropped: no second line.
lone_batched() {
  [ "$po_on" = yes ] && [ "${QUEUE_CHAIN_PROVEN:-}" != yes ] && ! lone_release "$merge_base" "$head" && ! lone_docs "$pr_classes" "$rules" || return 1
  [ "${because:-}" = "dropped from batch" ] || batch_line "$pr" "batched" "it lands as a batch of its own, whose one full run tests it before it lands"
  serial_unproven="${serial_unproven:-} $pr"
}

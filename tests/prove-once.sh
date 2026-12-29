# Proven once (#3863), sourced by its own block: every path that can land a change, as a small scenario with stubbed
# gh and git (tests/prove-once-queue.sh), run in the queue's own call form under set -e. The landing paths through
# the real merge-queue.sh and batch.sh in a git sandbox are tests/prove-once-landings.sh, a block of their own. The
# rule they hold: under "!prove-once" nothing lands on its quick checks alone; it lands where the tests its files need
# passed on exactly its content, its batch's run or its own full run. A project without the line keeps the older rule.
. "$root/templates/scripts/ci/required-parts-lib.sh"; . "$root/templates/scripts/ci/queue/gather.sh"
po_base=$(pwd)/.scratch/prove-once.$$
po_rules='!rerun-free docs
!prove-once
!parts app web=npx vitest run packages/web
!parts ci queue=sh tests/run.sh --part queue
ci     .github/* scripts/ci/*
app    src/*
docs   docs/* *.md'
po_tab=$(printf '\t')
po_quick=$(printf 'checks\tsuccess\nclassify\tsuccess\napp\tskipped\ntests\tskipped\nscreens\tskipped\nCI passed\tsuccess')
po_full=$(printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\ntests (queue)\tsuccess\nCI passed\tsuccess')
po_said_refusal="#12 not merged: its tests have not run on this exact version yet, and a change lands only where they passed; it goes into a batch, whose one full run tests it (checks not yet passed: tests (web), app, screens)"
# po_case NAME FILES CHECKS [RULES]: a fresh scenario folder, named in PO_DIR.
po_case() {
  PO_DIR=$po_base/$1; mkdir -p "$PO_DIR"; : > "$PO_DIR/calls"
  printf '%s\n' "$2" > "$PO_DIR/files"; printf '%s\n' "$3" > "$PO_DIR/checks"; printf '%s\n' "${4:-$po_rules}" > "$PO_DIR/rules"
}
# po_serial_one PR [BECAUSE]: serial_one as the queue calls it (a drain's landing by default; "dropped from batch" as
# batch.sh and halve.sh call it for a dropped member), in a subshell with set -e; prints what it said, then "rc N".
po_serial_one() {
  ( unset here; PO_ROOT=$root; export PO_DIR; QUEUE_IN_DRAIN=1; because=${2:-drain}
    set -e; . "$root/tests/prove-once-queue.sh"; serial_one "$1"; echo "unproven:${serial_unproven:-}" ) 2>&1; echo "rc $?"
}
# po_queue BECAUSE PR [IN_DRAIN]: the queue as it calls itself for one change: a drain's landing (land_child --serial),
# Land now (requests.sh) or a by-hand --serial.
po_queue() {
  PO_ROOT=$root PO_DIR=$PO_DIR PO_MODE=1 QUEUE_IN_DRAIN=${3:-} sh "$root/tests/prove-once-queue.sh" --serial "$1" "$2" 2>&1; echo "rc $?"
}
# po_request WHERE: requests_tick_body at a drain's tick ("drain") or during a batch's run ("batch").
po_request() { PO_ROOT=$root PO_DIR=$PO_DIR PO_MODE=1 sh "$root/tests/prove-once-queue.sh" --request "$1" 2>&1; echo "rc $?"; }
po_merged() { grep -c "pulls/$1/merge" "$PO_DIR/calls" || true; }

# serial_one called directly on a change whose test jobs were skipped: refused, whatever called it.
po_case skipped 'src/beds.ts' "$po_quick"
po_out=$(po_serial_one 12)
eq "serial_one refuses a change whose test jobs were skipped, in plain words, the checks named last" "$po_said_refusal" "$(printf '%s\n' "$po_out" | grep '^#12 ')"
eq "and merges nothing, ending 0 under set -e" "0 rc 0" "$(po_merged 12) $(printf '%s\n' "$po_out" | tail -n 1)"
# The same change after its tests passed on its head (its own full run, asked for with ci:full): merged at that head.
po_case passed 'src/beds.ts' "$po_full"
po_out=$(po_serial_one 12)
eq "serial_one merges a change whose test parts, app and screens passed on its head" "1 #12 merged serially: main moved only outside its classes" "$(po_merged 12) $(printf '%s\n' "$po_out" | grep '^#12 ')"
eq "and the merge is pinned to the head whose proof it read, so a later push cannot ride along" "1" "$(grep -c 'pulls/12/merge -f merge_method=squash -f sha=head0 ' "$PO_DIR/calls")"
# Main moved in its classes since that run, in none of the change's own files (#5628): under !prove-once it is never merged on the older
# proof, and its own checks are not run again either (2026-12-23: a lone green change was brought up to date and run for an hour, then
# another, then a batch of one for a third): it goes into a batch, whose one full run on main's newest code is the proof, and the log says the rule.
po_case moved 'src/beds.ts' "$po_full"; printf 'src/pots.ts\n' > "$PO_DIR/main-files"
po_out=$(po_serial_one 12)
eq "a proven change whose main moved in its classes is not merged, not brought up to date, and goes to a batch" "0 0 unproven: 12" "$(po_merged 12) $(grep -c 'pulls/12/update-branch' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^unproven:' | tr -s ' ')"
eq "and the log names the rule that sent it round" "yes" "$(printf '%s\n' "$po_out" | grep -q '^#12 batched: main moved in its classes .* in no file this change changes; a batch.s full run on main.s newest code proves it, so its own checks are not run again (rule: proven once, #5628)' && echo yes)"
po_case moved-lone 'src/beds.ts' "$po_full"; printf 'src/pots.ts\n' > "$PO_DIR/main-files"
po_out=$(po_queue drain 12 1)
eq "a drain's lone green change behind main goes to a batch of one at once, and is never updated" "0 0 batch 12 only= held-ok=" "$(po_merged 12) $(grep -c 'pulls/12/update-branch' "$PO_DIR/calls") $(grep '^batch ' "$PO_DIR/calls")"
# The one re-run that stays: main changed a file the change changes too, where a batch's run could be red for it.
po_case moved-own 'src/beds.ts' "$po_full"; printf 'src/beds.ts\nsrc/pots.ts\n' > "$PO_DIR/main-files"
po_out=$(po_serial_one 12)
eq "a change whose own file main changed is brought up to date and tested again, as before, and the log names that rule" "0 1 yes" "$(po_merged 12) $(grep -c 'pulls/12/update-branch' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep -q '^#12 updated: .*(rule: main changed a file this change also changes; #5628)' && echo yes)"
eq "the paths two lists share, none when they share none" "src/beds.ts|" "$(. "$root/templates/scripts/ci/queue/rules-serial.sh"; echo "$(serial_overlap "$(printf 'src/beds.ts\nsrc/a.ts')" "$(printf 'src/pots.ts\nsrc/beds.ts')")|$(serial_overlap 'src/a.ts' 'src/b.ts')")"
# A change to the gate itself needs the gate's own tests.
po_case gate 'scripts/ci/merge-queue.sh' "$po_quick"
po_out=$(po_serial_one 12)
eq "a change to the gate itself is refused until its own tests passed" "0 yes" "$(po_merged 12) $(printf '%s\n' "$po_out" | grep -q '(checks not yet passed: tests (queue))' && echo yes)"
# A change whose files call for no test merges on its checks: there is nothing to run.
po_case docs 'docs/beds.md' "$po_quick"
eq "a change of docs alone needs no test and merges" "1" "$(po_serial_one 12 >/dev/null; po_merged 12)"
# GitHub refusing the read of its checks never merges an unproven change, and never stops the queue.
po_case ghfail 'src/beds.ts' "$po_quick"; echo 2 > "$PO_DIR/gh-fail-from"
po_out=$(po_serial_one 12)
eq "with GitHub failing at the proof read, nothing merges and the landing ends 0" "0 rc 0 yes" "$(po_merged 12) $(printf '%s\n' "$po_out" | tail -n 1) $(printf '%s\n' "$po_out" | grep -q '^#12 not merged' && echo yes)"

# A dropped member (batch.sh and halve.sh call serial_one for it): refused, no batch run for it there, and no second
# line, so the reason it was dropped is the one kept.
po_case dropped 'src/beds.ts' "$po_quick"
po_out=$(po_serial_one 12 'dropped from batch')
eq "a member a batch dropped is not merged, not batched on the spot, and keeps its own reason" "0 0 0 unproven: 12" "$(po_merged 12) $(grep -c '^batch ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep -c '^#12 ') $(printf '%s\n' "$po_out" | grep '^unproven:')"
eq "halving's dropped members are told the same way" "2" "$(grep -c 'because="dropped from batch"; for pr in \$br_dropped; do serial_one' "$root/templates/scripts/ci/queue/halve.sh")"
# The last member left in a batch opens a batch of one under !prove-once, never a serial merge.
eq "the last member left in a batch opens a batch of one under !prove-once" "no" "$(rules=$po_rules; batch_one_serial "12${po_tab}Water the rooftop beds on a timer")"
eq "without the line it is merged serially, as before" "yes" "$(rules='!rerun-free docs'; batch_one_serial "12${po_tab}Water the rooftop beds on a timer")"
eq "inside a red batch's halving it gets its own full run, as before" "no" "$(rules='!rerun-free docs'; QUEUE_HALVING=yes; batch_one_serial "12${po_tab}Water the rooftop beds on a timer")"

# Who a batch of one takes in: only a drain's own lone pick gathers others.
eq "a drain's lone pick may gather; one asked for by name, a rushed one and a red main's fix take no one" "|yes|yes|yes|yes" \
  "$( . "$root/templates/scripts/ci/queue/serial.sh"; echo "$(serial_unproven_alone drain 12 '' '')|$(serial_unproven_alone 'landing now at the request of maya' 12 '' '')|$(serial_unproven_alone drain 12 '' "$(printf '9\n12')")|$(serial_unproven_alone drain 12 77 '')|$(serial_unproven_alone must-land-alone 12 '' '')" )"
po_case lone 'src/beds.ts' "$po_quick"
po_out=$(po_queue drain 12 1)
eq "a drain's lone green change goes to a batch of one, not a serial merge" "0 batch 12 only= held-ok= rc 0" "$(po_merged 12) $(grep '^batch ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | tail -n 1)"
po_case redfix 'src/beds.ts' "$po_quick"; echo 77 > "$PO_DIR/red-main"
po_queue drain 12 1 >/dev/null
eq "the fix for a red main is a batch of exactly that change" "batch 12 only=yes held-ok=" "$(grep '^batch ' "$PO_DIR/calls")"
po_case rushed 'src/beds.ts' "$po_quick"; mkdir -p "$PO_DIR/q"; printf '12\n' > "$PO_DIR/q/rush.list"
po_queue drain 12 1 >/dev/null
eq "a rushed change the drain lands alone takes no one else" "batch 12 only=yes held-ok=" "$(grep '^batch ' "$PO_DIR/calls")"
po_case byhand 'scripts/ci/merge-queue.sh' "$po_quick"; : > "$PO_DIR/held"
po_queue "the owner read it" 12 >/dev/null
eq "a by-hand --serial with a reason carries it past a hold into its batch of only it" "0 batch 12 only=yes held-ok=12" "$(po_merged 12) $(grep '^batch ' "$PO_DIR/calls")"
po_case proven 'src/beds.ts' "$po_full"
po_queue "landing now at the request of maya" 12 1 >/dev/null
eq "a change proven on its own full run lands serially, with no batch" "1 0" "$(po_merged 12) $(grep -c '^batch ' "$PO_DIR/calls")"
# No batch of one opens while another batch is in its run, or while the open batches cannot be read.
po_unproven() { PO_ROOT=$root PO_DIR=$PO_DIR PO_MODE=1 QUEUE_IN_DRAIN=1 sh "$root/tests/prove-once-queue.sh" --unproven "$@" 2>&1; }
po_case gate-open 'src/beds.ts' "$po_quick"; : > "$PO_DIR/batch-in-run"
po_out=$(po_unproven drain 12)
eq "no batch of one opens while a batch is in its run: it waits, and says so in plain words" "0 #12 waiting: another batch is being tested or could not be read, and two are never tested at once; this lands as a batch of its own after it rc 0" "$(grep -c '^batch ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | tr '\n' ' ' | sed 's/ $//')"
eq "the queue's own call to the look is made for real, never only when some function happens to exist" "0 1" "$(grep -c 'command -v batch_open_gate' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c '^  if ! batch_open_gate cut >/dev/null 2>&1; then' "$root/templates/scripts/ci/queue/serial.sh")"
po_case red-unread 'src/beds.ts' "$po_quick"; echo 1 > "$PO_DIR/gh-fail-from"
po_unproven drain 12 >/dev/null
eq "a red-main read that fails is taken as red: the lone change takes no one else" "batch 12 only=yes held-ok=" "$(grep '^batch ' "$PO_DIR/calls")"
po_case default 'src/beds.ts' "$po_quick" '!rerun-free docs
!parts app web=npx vitest run packages/web
app    src/*'
eq "a project without !prove-once keeps the older rule: its quick checks land it" "1" "$(po_serial_one 12 >/dev/null; po_merged 12)"

# Land now, read by the request tick.
po_case req-batch 'src/beds.ts' "$po_quick"; printf 'r1\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; mkdir -p "$PO_DIR/q"; printf '40\n42\n' > "$PO_DIR/q/batch.members"
po_out=$(po_request batch)
eq "Land now during a batch's run is told it lands after that batch, and opens nothing" "0 after: r1 done:  rc 0" "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:') $(printf '%s\n' "$po_out" | tail -n 1)"
po_case req-red 'src/beds.ts' "$po_quick"; printf 'r1\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; printf 'The batch run is not green; nothing merged. Fix it on batch-x or drop a PR and run again.\n' > "$PO_DIR/serial-out"
po_out=$(po_request drain)
eq "it is told its batch went red, never that its own checks are red" "request: land-now #12: batch-red" "$(printf '%s\n' "$po_out" | grep '^request: land-now')"
eq "Land now whose batch of one went red is answered red, once" "1 after: done: r1 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_out=$(po_request drain)
eq "and the next look starts nothing again" "1" "$(grep -c '^serial ' "$PO_DIR/calls")"
po_case req-suspect 'src/beds.ts' "$po_quick"; printf 'r2\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; mkdir -p "$PO_DIR/q"; printf '12\thead0\n' > "$PO_DIR/q/suspects.tsv"
po_out=$(po_request drain)
eq "Land now on a commit a batch already found red is answered red with no new run" "0 after: done: r2 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_case req-drain-batch 'src/beds.ts' "$po_quick"; printf 'r3\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; : > "$PO_DIR/batch-in-run"
po_out=$(po_request drain)
eq "one that shares no files with that batch is told it goes in a batch of its own" "request: land-now #12: own-batch" "$(printf '%s\n' "$po_out" | grep '^request: land-now')"
eq "Land now read at a drain's start while an earlier batch is in its run waits for it, and opens nothing" "0 after: r3 done: " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_case req-redmain 'src/beds.ts' "$po_quick"; printf 'r4\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; printf 'The batch run is not green while main is red (issue #77); nothing merged.\n#12 dropped: its own test run went red while main is also red, so the failure may be mains own; it waits for a new push\n' > "$PO_DIR/serial-out"
po_out=$(po_request drain); po_out=$(po_request drain)
eq "Land now whose batch of one went red while main is red is answered red once, and not started again" "1 after: done: r4 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_case req-base 'src/beds.ts' "$po_quick"; printf 'r5\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; printf 'origin/main is red here before any merge: TS2304\nNothing was dropped for it. Fix the checkout at wt and run the batch again.\n' > "$PO_DIR/serial-out"
po_out=$(po_request drain)
eq "it is not told to do a step its card does not have" "request: land-now #12: queue-stopped" "$(printf '%s\n' "$po_out" | grep '^request: land-now')"
eq "Land now whose batch stopped on the checkout's type-check is answered once, not every tick" "1 after: done: r5 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"

# A batch of one that goes red while main is red is recorded and told once (the fix for a red main that did not fix it).
po_case red-on-red 'src/beds.ts' "$po_quick"; echo 77 > "$PO_DIR/red-main"
po_out=$(PO_ROOT=$root PO_DIR=$PO_DIR PO_MODE=1 QUEUE_IN_DRAIN=1 sh "$root/tests/prove-once-queue.sh" --red 2>&1); po_rc=$?
eq "a red batch of one on a red main is recorded, so it is not tried again until a new push" "12${po_tab}head0" "$(cut -f1,2 "$PO_DIR/q/suspects.tsv" 2>/dev/null)"
eq "and its change is told, in a line its request reads as red" "#12 dropped: its own test run went red while main is also red, so the failure may be main's; it waits for a new push|1" "$(printf '%s\n' "$po_out" | grep '^#12 ')|$po_rc"
po_case red-on-red-two 'src/beds.ts' "$po_quick"; echo 77 > "$PO_DIR/red-main"
eq "a red batch of several on a red main still blames nobody, as before" "1 0" "$( (PO_ROOT=$root; export PO_DIR; QUEUE_IN_DRAIN=1; . "$root/tests/prove-once-queue.sh"; batch_failed_test() { :; }; batch_failed_why() { :; }; batch_red b "$(printf '12\ta\n14\tb')" '' ) 2>&1 | grep -c 'no member is blamed') $( [ -s "$PO_DIR/q/suspects.tsv" ] && echo 1 || echo 0)"

# With the switch off, as on main.
po_case off-proof 'scripts/ci/classes.txt' "$(printf 'tests (queue)\tskipped\nCI passed\tsuccess')" '!rerun-free docs
!parts ci queue=sh tests/run.sh --part queue
ci     .github/* scripts/ci/*
app    src/*'
eq "without the line, a batch's first wait reads no proof: batch_proof_ok and batch_proof_or_hold give 0" "0 0" "$( (unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; batch_sha=batch0; a=0; batch_proof_ok >/dev/null || a=$?; b=0; batch_proof_or_hold >/dev/null || b=$?; echo "$a $b") 2>&1)"
po_case off-red 'src/beds.ts' "$po_quick" '!rerun-free docs
!parts ci queue=sh tests/run.sh --part queue
ci     .github/* scripts/ci/*
app    src/*'
po_out=$(PO_ROOT=$root PO_DIR=$PO_DIR PO_MODE=1 QUEUE_IN_DRAIN=1 sh "$root/tests/prove-once-queue.sh" --red 2>&1); po_rc=$?
eq "without the line and with main green, a red batch of one ends 1 and its change is told it waits for a new push" "1 #12 waits for a new push: its batch of one went red; it goes into a later batch when a fix is pushed" "$po_rc $(printf '%s\n' "$po_out" | grep '^#12 ')"
eq "and the row it writes is one the suspects filter matches, so the change is left out of the next round" "" "$(. "$root/templates/scripts/ci/queue/rules-serial.sh"; drop_suspects "$(printf '12\tfalse\thead0\tmain')" "$(cat "$PO_DIR/q/suspects.tsv" 2>/dev/null)")"
eq "while a change not in the list stays in" "14" "$(. "$root/templates/scripts/ci/queue/rules-serial.sh"; drop_suspects "$(printf '14\tfalse\thead4\tmain')" "$(cat "$PO_DIR/q/suspects.tsv" 2>/dev/null)" | cut -f1)"

# A batch that changes the gate itself is read with main's own rules too (batch_proof_ok).
po_bpo() { ( unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; batch_sha=batch0; QUEUE_PROOF_RETRY_SECONDS=0; po_rc=0; batch_proof_ok >/dev/null || po_rc=$?; echo "rc $po_rc${bpo_said:+: $bpo_said}" ) 2>&1; }
po_case bpo 'scripts/ci/classes.txt
src/beds.ts' "$(printf 'tests (web)\tsuccess\ntests (queue)\tskipped\nCI passed\tsuccess')"
eq "a gate change whose batch skipped a part main's rules call for is refused" "rc 1: The batch changes the checks themselves, so every test part main's own rules call for must have passed on it, and these did not: tests (queue) (skipped). Nothing merged; the changes are tested again in smaller groups, and those that pass land." "$(po_bpo)"
printf '%s\n' "$po_rules" | grep -v 'queue=' > "$PO_DIR/batch-rules"
eq "a part the batch's own rules no longer name is not asked for" "rc 0" "$(po_bpo)"
po_case bpo-ok 'scripts/ci/classes.txt' "$po_full"
eq "a gate change whose batch ran every part passes" "rc 0" "$(po_bpo)"
po_case bpo-app 'src/beds.ts' "$(printf 'CI passed\tsuccess')"
eq "a batch with no change to the gate is left to its own run" "rc 0" "$(po_bpo)"
po_case bpo-gh 'scripts/ci/classes.txt' "$po_quick"; echo 1 > "$PO_DIR/gh-fail-from"
eq "checks that cannot be read are never proven" "rc 2" "$(po_bpo)"
po_case bpo-diff 'scripts/ci/classes.txt' "$po_full"; : > "$PO_DIR/diff-fails"
eq "nor are files that cannot be read" "rc 2" "$(po_bpo)"
eq "the batch reads it on its re-run too, and holds an unreadable one open: both waits end in the one reading" "1 1 2 1" "$(grep -c '^if batch_first_wait; then batch_ok=yes' "$root/templates/scripts/ci/queue/batch.sh") $(grep -c 'if batch_again_wait; then batch_ok=yes' "$root/templates/scripts/ci/queue/batch-land.sh") $(grep -c '^  batch_wait_rest$' "$root/templates/scripts/ci/queue/rescue.sh") $(grep -c '^  batch_proof_or_hold$' "$root/templates/scripts/ci/queue/rescue.sh")"
po_hold=$( (unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; batch_sha=batch0; batch_pr=41; carried="12${po_tab}Water the rooftop beds on a timer"; batch_proof_or_hold; echo "went on") 2>&1; echo "rc $?")
eq "an unreadable proof leaves the batch open, tells its members, and ends the run without closing it" "#12 waiting: its batch passed, but whether its tests ran could not be read yet; the batch stays open and is landed once that can be read|rc 0" "$(printf '%s\n' "$po_hold" | grep -v '^went on' | tr '\n' '|' | sed 's/|$//')"
# A batch the line decided (its own run's checks skipped by design, "CI passed" handed over) has no "tests (NAME)" runs:
# main's rules still say which parts it needs, and each shows "CI part: NAME" as success on that exact head (4590).
po_line_checks=$(printf 'classify\tskipped\nchecks\tskipped\nCI passed\tsuccess')
po_line() { po_case "$1" 'scripts/ci/classes.txt
src/beds.ts' "$po_line_checks"; printf 'success\tEvery check that ran is green.\n' > "$PO_DIR/ci-passed-states"; printf '%s\n' "$2" > "$PO_DIR/states"; }
po_line line-ok "$(printf 'CI part: web\tsuccess\nCI part: queue\tsuccess')"
eq "a gate change the line passed, every part main's rules call for passed on its head, is proven" "rc 0" "$(po_bpo)"
po_line line-missing "$(printf 'CI part: web\tsuccess')"
eq "one needed part with no word on the head refuses, named as the page shows it" "rc 1: The batch changes the checks themselves, so every test part main's own rules call for must have passed on it, and these did not: CI part: queue (never ran). Nothing merged; the changes are tested again in smaller groups, and those that pass land." "$(po_bpo)"
po_line line-red "$(printf 'CI part: queue\tfailure\nCI part: web\tsuccess\nCI part: queue\tsuccess')"
eq "one whose newest word is red refuses too, an older pass never standing in" "rc 1: The batch changes the checks themselves, so every test part main's own rules call for must have passed on it, and these did not: CI part: queue (red). Nothing merged; the changes are tested again in smaller groups, and those that pass land." "$(po_bpo)"
po_line line-pending "$(printf 'CI part: web\tsuccess\nCI part: queue\tpending')"
eq "one still pending refuses, not passed" "rc 1" "$(po_bpo | cut -d: -f1)"
# A part the line sent twice (GitHub held the first run): the second passed, then the first started and wrote over it (#6709).
po_u=https://github.com/maya/rooftop-garden/actions/runs
po_late() { printf 'CI part: queue\t%s\t%s\nCI part: web\tsuccess\t%s\nCI part: queue\t%s\t%s' "$1" "$po_u/801#on-$2" "$po_u/802#on-base1" "${3:-success}" "$po_u/803#on-base1"; }
po_line line-late "$(po_late pending base1)"
eq "a pass stands under a later pending of the same base" "rc 0" "$(po_bpo)"
po_line line-late-error "$(po_late error base1)"
eq "and under a later run that ended with no result" "rc 0" "$(po_bpo)"
po_line line-late-base "$(po_late pending base2)"
eq "a part being checked against another base is not taken as passed" "rc 1: The batch changes the checks themselves, so every test part main's own rules call for must have passed on it, and these did not: CI part: queue (not finished). Nothing merged; the changes are tested again in smaller groups, and those that pass land." "$(po_bpo)"
po_line line-late-red "$(po_late pending base1 failure)"
eq "a pending over a red part passes nothing" "rc 1" "$(po_bpo | cut -d: -f1)"
po_line line-late-obl "$(po_late pending base1)"; printf 'batch-2026-12-04-020000\thead0\tmarked\n' > "$PO_DIR/batch-head"
eq "and that batch lands" "landed 1" "$( ( unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; QUEUE_PROOF_RETRY_SECONDS=0; if old_batch_land 41 12 >/dev/null 2>&1; then echo landed; else echo held; fi ) 2>&1) $(po_merged 41)"
po_line line-unread "$(printf 'CI part: web\tsuccess\nCI part: queue\tsuccess')"; echo 2 > "$PO_DIR/gh-fail-from"
eq "words that cannot be read leave the batch open: cannot tell, never failed" "rc 2" "$(po_bpo)"
po_line line-own "$(printf 'CI part: web\tsuccess')"; printf '%s\n' "$po_rules" | grep -v 'queue=' > "$PO_DIR/batch-rules"
eq "a part the batch's own rules no longer name is not asked of the line either" "rc 0" "$(po_bpo)"

# An open batch left by an earlier drain (old_batch_land) lands only from a batch branch, proven, at that head.
po_obl() { ( unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; QUEUE_PROOF_RETRY_SECONDS=0; if old_batch_land 41 12 >/dev/null 2>&1; then echo landed; else echo "held: $(old_batch_refused)"; fi ) 2>&1; }
po_case obl-branch 'src/beds.ts' "$po_full"; printf 'maya/beds-timer\thead0\tplain\n' > "$PO_DIR/batch-head"
eq "a marker pull request on an ordinary branch is never landed as a batch" "held: the queue held it: an open batch lands only when the queue marked it as a batch, and it is not marked or could not be read 0" "$(po_obl) $(po_merged 41)"
po_case obl-gate 'scripts/ci/classes.txt' "$(printf 'tests (queue)\tskipped\nCI passed\tsuccess')"
eq "an open gate-changing batch that skipped main's parts is held" "held 0" "$(po_obl | cut -d: -f1) $(po_merged 41)"
# Settled by a later drain (old_batch_land): it lands at that head.
po_line line-obl "$(printf 'CI part: web\tsuccess\nCI part: queue\tsuccess')"; printf 'batch-2026-12-04-020000\thead0\tmarked\n' > "$PO_DIR/batch-head"
eq "a gate-changing batch the line passed, settled by a later drain, lands at its head" "landed 1" "$(po_obl) $(po_merged 41)"
po_line line-obl-missing "$(printf 'CI part: web\tsuccess')"; printf 'batch-2026-12-04-020000\thead0\tmarked\n' > "$PO_DIR/batch-head"
eq "and with a needed part's word missing it is held, nothing merged" "held 0" "$(po_obl | cut -d: -f1) $(po_merged 41)"
# #4317: a batch whose checks cannot be read is held, but not for ever: past the time set, it is closed once, with
# one note, and its changes go into a new batch.
po_case obl-young 'scripts/ci/classes.txt' "$po_full"; : > "$PO_DIR/diff-fails"; date -u +%Y-%m-%dT%H:%M:%SZ > "$PO_DIR/created-at"
eq "an unreadable batch younger than the limit is held and not closed" "held: the queue held it: its checks could not be read to prove it 0" "$(po_obl) $(grep -c 'pulls/41 -f state=closed' "$PO_DIR/calls" 2>/dev/null || true)"
po_case obl-old 'scripts/ci/classes.txt' "$po_full"; : > "$PO_DIR/diff-fails"; printf '2026-12-01T00:00:00Z\n' > "$PO_DIR/created-at"
eq "one older than the limit is closed once, so its changes go into a new batch, and nothing is merged" "held: the queue closed it: its checks could not be read for more than 180 minutes 1 0" "$(po_obl) $(grep -c 'pulls/41 -f state=closed' "$PO_DIR/calls" 2>/dev/null || true) $(po_merged 41)"
po_buo() { ( . "$root/templates/scripts/ci/queue/old-batch.sh"; batch_unread_over "$@" ); }
eq "the age is read as a number of minutes, and anything unreadable is never old" "yes no no no no no" "$(po_buo 1000 5000 60) $(po_buo 1000 2000 60) $(po_buo '' 5000 60) $(po_buo 1000 abc 60) $(po_buo 1000 5000 '') $(po_buo '' '' '')"
# #4346: the made-at date, with a fixed "now" (no test reads the clock): empty or garbled is never old.
po_bum() { ( . "$root/templates/scripts/ci/queue/old-batch.sh"; batch_unread_made "$@" ); }
po_now=$(date -u -d 2026-12-11T05:00:00Z +%s)
eq "a batch made over the limit ago is old, one made inside it is not, and an empty or garbled date is never old" "yes no no no" "$(po_bum 2026-12-11T01:00:00Z "$po_now" 180) $(po_bum 2026-12-11T03:00:00Z "$po_now" 180) $(po_bum '' "$po_now" 180) $(po_bum 'not a date' "$po_now" 180)"
po_case obl-nodate 'scripts/ci/classes.txt' "$po_full"; : > "$PO_DIR/diff-fails"; : > "$PO_DIR/created-at"
eq "an unreadable batch whose made-at cannot be read is held, not closed" "held: the queue held it: its checks could not be read to prove it 0" "$(po_obl) $(grep -c 'pulls/41 -f state=closed' "$PO_DIR/calls" 2>/dev/null || true)"
# #4318: the next batch to open settles the batch it finds open as old_batch_land answered. A failed proof was closed
# once already, with its own note, and is not closed again with another; one held for a read that could not be made keeps
# its green run and is not closed as replaced; any other is superseded, as before.
po_sup() { ( unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; QUEUE_PROOF_RETRY_SECONDS=0; say() { echo "said: $*"; }
  : > "$gh_err"; [ "$1" = none ] || old_batch_land 41 12 >/dev/null 2>&1 || true; batch_close_superseded 41; echo "closes=$(grep -c 'pulls/41 -f state=closed' "$PO_DIR/calls" 2>/dev/null || true)" ) 2>&1 | tr '\n' ' '; }
po_case sup-failed 'scripts/ci/classes.txt' "$(printf 'tests (queue)\tskipped\nCI passed\tsuccess')"; : > "$PO_DIR/calls"
eq "a failed proof is closed once, with its own note, and not again as replaced" "closes=1 " "$(po_sup old)"
po_case sup-held 'scripts/ci/classes.txt' "$po_full"; : > "$PO_DIR/diff-fails"; : > "$PO_DIR/calls"
eq "a batch held for a read that could not be made is kept, with its green run, and is not closed as replaced" "said: Batch #41 is held, not replaced: its checks passed, and it lands once its tests can be read. closes=0 " "$(po_sup old)"
po_case sup-other 'src/beds.ts' "$po_full"; : > "$PO_DIR/calls"
eq "any other open batch is closed as replaced, once, as before" "closed batch PR #41: Superseded by a new batch from the queue; its members are carried there if still green. closes=1 " "$(po_sup none)"
po_case obl-ok 'src/beds.ts' "$po_full"; printf 'abc\n' > "$PO_DIR/merge-sha"
eq "a proven open batch lands at the head that was read" "landed 1" "$(po_obl) $(grep -c 'pulls/41/merge -f merge_method=merge -f sha=batch0' "$PO_DIR/calls")"

# #4607: with the line on, a change that lands alone must show the line's own words for every part its files call for. The line's
# sign-off covers only the parts its run carried, which for a change that is not a full run is "checks" alone, so its green said nothing
# of the tests. po_lined NAME FILES WORDS: a head whose checks were left to the line, its sign-off passed, and these words on it.
po_lined() { po_case "$1" "$2" "$po_line_checks"; printf 'success\tEvery check that ran is green.\n' > "$PO_DIR/ci-passed-states"; printf '%s\n' "$3" > "$PO_DIR/states"; }
po_lined_all=$(printf 'CI part: checks\tsuccess\nCI part: web\tsuccess\nCI part: app\tsuccess\nCI part: screens\tsuccess')
po_lined 4607-quick 'src/beds.ts' "$(printf 'CI part: checks\tsuccess')"
po_out=$(po_serial_one 12)
eq "a change the line passed on its quick checks alone is refused, its parts named as the page shows them" "#12 not merged: its tests have not run on this exact version yet, and a change lands only where they passed; it goes into a batch, whose one full run tests it (checks not yet passed: CI part: web, CI part: app, CI part: screens)" "$(printf '%s\n' "$po_out" | grep '^#12 ')"
eq "and merges nothing, and is left for the batch of one, ending 0" "0 unproven: 12 rc 0" "$(po_merged 12) $(printf '%s\n' "$po_out" | grep '^unproven:') $(printf '%s\n' "$po_out" | tail -n 1)"
po_out=$(po_queue drain 12 1)
eq "run as the queue runs it, that refusal ends in a batch of one for it, which takes no one else only when main is red" "1 batch 12 only= held-ok=" "$(grep -c '^batch ' "$PO_DIR/calls") $(grep '^batch ' "$PO_DIR/calls")"
echo 77 > "$PO_DIR/red-main"; : > "$PO_DIR/calls"; po_out=$(po_queue drain 12 1)
eq "and with main red, it is a batch of one that takes no one else, still never merged on its quick checks" "0 batch 12 only=yes held-ok=" "$(po_merged 12) $(grep '^batch ' "$PO_DIR/calls")"
po_lined 4607-full 'src/beds.ts' "$po_lined_all"
po_out=$(po_serial_one 12)
eq "a change whose own full run passed on that head still lands alone, with no second run" "1 #12 merged serially: main moved only outside its classes" "$(po_merged 12) $(printf '%s\n' "$po_out" | grep '^#12 ')"
po_lined 4607-red 'src/beds.ts' "$(printf 'CI part: checks\tsuccess\nCI part: web\tsuccess\nCI part: app\tfailure\nCI part: screens\tsuccess')"
po_out=$(po_serial_one 12)
eq "a part whose word is not a pass refuses, whatever the others say" "0 yes" "$(po_merged 12) $(printf '%s\n' "$po_out" | grep -q 'checks not yet passed: CI part: app)' && echo yes)"
po_lined 4607-old 'src/beds.ts' "$(printf 'CI part: checks\tsuccess\nCI part: web\tsuccess\nCI part: app\tsuccess\nCI part: screens\tsuccess\nCI part: app\tfailure')"
eq "the newest word of a part decides, as the statuses list them" "1" "$(po_serial_one 12 >/dev/null; po_merged 12)"
po_lined 4607-docs 'docs/beds.md' "$(printf 'CI part: checks\tsuccess')"
eq "a change of docs alone still lands alone, as it does now" "1" "$(po_serial_one 12 >/dev/null; po_merged 12)"
po_lined 4607-unread 'src/beds.ts' "$po_lined_all"; : > "$PO_DIR/statuses-fail"
po_out=$(po_serial_one 12)
eq "words that cannot be read are no pass: nothing merges, every part is said as not read, and the landing ends 0" "0 rc 0 yes" "$(po_merged 12) $(printf '%s\n' "$po_out" | tail -n 1) $(printf '%s\n' "$po_out" | grep -q 'checks not yet passed: CI part: web, CI part: app, CI part: screens)' && echo yes)"
po_lined 4607-gate 'scripts/ci/merge-queue.sh' "$(printf 'CI part: checks\tsuccess')"
po_out=$(po_serial_one 12)
eq "a change to the gate itself, read by the line, is refused until its own test part passed on that head" "0 yes" "$(po_merged 12) $(printf '%s\n' "$po_out" | grep -q 'checks not yet passed: CI part: queue)' && echo yes)"
# The other readers of the line's green (#4607): the audit of a part skipped says it from the same words, for a change that must
# prove its own parts (a full run, or a class on the own-run line).
po_lps() { ( unset here; PO_ROOT=$root; export PO_DIR; . "$root/tests/prove-once-queue.sh"; line_parts_say "$1" "$po_rules" "$(check_lines head0)" head0 ) 2>&1 | cut -d: -f1 | tr '\n' ' '; }
po_lined 4607-say 'src/beds.ts' "$(printf 'CI part: checks\tsuccess')"
eq "a full run's audit names a test part the line never ran, instead of reading the sign-off as proof" "web " "$(po_lps app)"
po_lined 4607-say-ok 'src/beds.ts' "$po_lined_all"
eq "and says nothing when the line's words show it passed" "" "$(po_lps app)"
po_lined 4607-say-unread 'src/beds.ts' "$po_lined_all"; : > "$PO_DIR/statuses-fail"
eq "and when the words cannot be read it says so, never reading it as a pass" "tests " "$(po_lps app)"

# Every new helper ends 0 on an empty or failed read, called as the queue calls it.
eq "the new helpers end 0 on empty input under set -e" "ok no yes" "$( ( set -e; a=$(prove_once_on ''); b=$(proof_missing '' '' ''); c=$(proof_refusal_say ''); d=$(rules=''; batch_one_serial ''); e=$(. "$root/templates/scripts/ci/queue/serial.sh"; serial_unproven_alone '' '' '' ''); echo "ok $d $e" ) 2>&1)"
eq "proof_missing reads an unreadable check list as nothing passed" "web: its class (app) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests (web)\" has not run on this commit" "$(proof_missing 'app' "$po_rules" '' | head -n 1)"
rm -rf "$po_base"

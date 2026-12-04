# Proven once (#3863), sourced by the "batch helpers" block: every path that can land a change, as a small scenario
# with stubbed gh and git (tests/prove-once-queue.sh), run in the queue's own call form under set -e, and the new
# landing paths through the real merge-queue.sh and batch.sh in a git sandbox (tests/prove-once-sandbox.sh). The rule
# they hold: under "!prove-once" nothing lands on its quick checks alone; it lands where the tests its files need passed
# on exactly its content, its batch's run or its own full run. A project without the line keeps the older rule.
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
# Main moved in its classes since that run: under !prove-once it is tested again, never merged on the older proof.
po_case moved 'src/beds.ts' "$po_full"; printf 'src/pots.ts\n' > "$PO_DIR/main-files"
po_out=$(po_serial_one 12)
eq "a proven change whose main moved in its classes is brought up to date and tested again, not merged" "0 1" "$(po_merged 12) $(grep -c 'pulls/12/update-branch' "$PO_DIR/calls")"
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
eq "Land now whose batch of one went red is answered red, once" "1 after: done: r1 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_out=$(po_request drain)
eq "and the next look starts nothing again" "1" "$(grep -c '^serial ' "$PO_DIR/calls")"
po_case req-suspect 'src/beds.ts' "$po_quick"; printf 'r2\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; mkdir -p "$PO_DIR/q"; printf '12\thead0\n' > "$PO_DIR/q/suspects.tsv"
po_out=$(po_request drain)
eq "Land now on a commit a batch already found red is answered red with no new run" "0 after: done: r2 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_case req-drain-batch 'src/beds.ts' "$po_quick"; printf 'r3\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; : > "$PO_DIR/batch-in-run"
po_out=$(po_request drain)
eq "Land now read at a drain's start while an earlier batch is in its run waits for it, and opens nothing" "0 after: r3 done: " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_case req-redmain 'src/beds.ts' "$po_quick"; printf 'r4\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; printf 'The batch run is not green while main is red (issue #77); nothing merged.\n#12 dropped: its own test run went red while main is red, so it did not repair main; it waits for a new push\n' > "$PO_DIR/serial-out"
po_out=$(po_request drain); po_out=$(po_request drain)
eq "Land now whose batch of one went red while main is red is answered red once, and not started again" "1 after: done: r4 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"
po_case req-base 'src/beds.ts' "$po_quick"; printf 'r5\tland-now\t12\tmaya\t\n' > "$PO_DIR/requests"; printf 'origin/main is red here before any merge: TS2304\nNothing was dropped for it. Fix the checkout at wt and run the batch again.\n' > "$PO_DIR/serial-out"
po_out=$(po_request drain)
eq "Land now whose batch stopped on the checkout's type-check is answered once, not every tick" "1 after: done: r5 " "$(grep -c '^serial ' "$PO_DIR/calls") $(printf '%s\n' "$po_out" | grep '^after:')"

# A batch of one that goes red while main is red is recorded and told once (the fix for a red main that did not fix it).
po_case red-on-red 'src/beds.ts' "$po_quick"; echo 77 > "$PO_DIR/red-main"
po_out=$(PO_ROOT=$root PO_DIR=$PO_DIR PO_MODE=1 QUEUE_IN_DRAIN=1 sh "$root/tests/prove-once-queue.sh" --red 2>&1); po_rc=$?
eq "a red batch of one on a red main is recorded, so it is not tried again until a new push" "12${po_tab}head0" "$(cut -f1,2 "$PO_DIR/q/suspects.tsv" 2>/dev/null)"
eq "and its change is told, in a line its request reads as red" "#12 dropped: its own test run went red while main is red, so it did not repair main; it waits for a new push|1" "$(printf '%s\n' "$po_out" | grep '^#12 ')|$po_rc"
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
eq "a gate change whose batch skipped a part main's rules call for is refused" "rc 1: The batch changes the checks themselves, and main's own rules call for test parts its run did not pass (tests (queue)). Nothing merged; the change that made them skip is found by testing the changes in smaller groups, and the rest land." "$(po_bpo)"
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
eq "the batch reads it on its re-run too, and holds an unreadable one open" "1 1" "$(grep -c 'wait_required "\$batch_sha" && batch_proof_or_hold; then batch_ok=yes' "$root/templates/scripts/ci/queue/batch.sh") $(grep -c 'wait_required "\$batch_sha" && batch_proof_or_hold$' "$root/templates/scripts/ci/queue/rescue.sh")"
po_hold=$( (unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; batch_sha=batch0; batch_pr=41; carried="12${po_tab}Water the rooftop beds on a timer"; batch_proof_or_hold; echo "went on") 2>&1; echo "rc $?")
eq "an unreadable proof leaves the batch open, tells its members, and ends the run without closing it" "#12 waiting: its batch passed, but whether its tests ran could not be read yet; the batch stays open and is landed once that can be read|rc 0" "$(printf '%s\n' "$po_hold" | grep -v '^went on' | tr '\n' '|' | sed 's/|$//')"

# An open batch left by an earlier drain (old_batch_land) lands only from a batch branch, proven, at that head.
po_obl() { ( unset here; PO_ROOT=$root; export PO_DIR; set -e; . "$root/tests/prove-once-queue.sh"; QUEUE_PROOF_RETRY_SECONDS=0; if old_batch_land 41 12 >/dev/null 2>&1; then echo landed; else echo "held: $(old_batch_refused)"; fi ) 2>&1; }
po_case obl-branch 'src/beds.ts' "$po_full"; printf 'maya/beds-timer\thead0\n' > "$PO_DIR/batch-head"
eq "a marker pull request on an ordinary branch is never landed as a batch" "held: the queue held it: an open batch lands only from a batch branch, and its branch is not one or could not be read 0" "$(po_obl) $(po_merged 41)"
po_case obl-gate 'scripts/ci/classes.txt' "$(printf 'tests (queue)\tskipped\nCI passed\tsuccess')"
eq "an open gate-changing batch that skipped main's parts is held" "held 0" "$(po_obl | cut -d: -f1) $(po_merged 41)"
po_case obl-ok 'src/beds.ts' "$po_full"; printf 'abc\n' > "$PO_DIR/merge-sha"
eq "a proven open batch lands at the head that was read" "landed 1" "$(po_obl) $(grep -c 'pulls/41/merge -f merge_method=merge -f sha=batch0' "$PO_DIR/calls")"

# Every new helper ends 0 on an empty or failed read, called as the queue calls it.
eq "the new helpers end 0 on empty input under set -e" "ok no yes" "$( ( set -e; a=$(prove_once_on ''); b=$(proof_missing '' '' ''); c=$(proof_refusal_say ''); d=$(rules=''; batch_one_serial ''); e=$(. "$root/templates/scripts/ci/queue/serial.sh"; serial_unproven_alone '' '' '' ''); echo "ok $d $e" ) 2>&1)"
eq "proof_missing reads an unreadable check list as nothing passed" "web: its class (app) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests (web)\" has not run on this commit" "$(proof_missing 'app' "$po_rules" '' | head -n 1)"
rm -rf "$po_base"

# The new landing paths through the real queue and the real batch.sh, in a git sandbox: each opens a batch of one,
# waits on its run and lands it, under set -e, with a gh that can fail.
. "$root/tests/prove-once-sandbox.sh"
po_sbx() {
  po_sd=$po_base-sbx-$1; shift; pos_setup "$po_sd" >/dev/null 2>&1
  pos_pr "$po_sd" 12 src/beds.ts 'export const beds = 4;' 'Water the rooftop beds on a timer' >/dev/null
  printf '14:%s\n' "$(pos_pr "$po_sd" 14 docs/beds.md 'The beds, watered.' 'Say how the beds are watered')" > "$po_sd/gh/open-list"
  pos_pr "$po_sd" 16 src/beds.ts 'export const beds = 5;' 'Add a fifth bed' >/dev/null
  printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\nCI passed\tsuccess\n' > "$po_sd/gh/checks-batch"
}
po_sbx_said() { echo "12=$(pos_landed "$po_sd" 12) 14=$(pos_landed "$po_sd" 14) 16=$(pos_landed "$po_sd" 16) alone=$(pos_serial_merges "$po_sd") $(printf '%s\n' "$1" | tail -n 1)"; }
po_sbx lone; po_out=$(QUEUE_IN_DRAIN=1 pos_queue "$po_sd" --serial 12)
eq "for real: a drain's lone change lands as a batch, with what finished meanwhile, none on its quick checks" "12=yes 14=yes 16=no alone=0 rc 0" "$(po_sbx_said "$po_out")"
po_sbx landnow; po_out=$(QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 pos_queue "$po_sd" --serial --because "landing now at the request of maya" 12)
eq "for real: Land now on one change lands it as a batch of only it" "12=yes 14=no 16=no alone=0 rc 0" "$(po_sbx_said "$po_out")"
po_sbx redfix; echo 77 > "$po_sd/gh/red-main"; po_out=$(QUEUE_IN_DRAIN=1 pos_queue "$po_sd" --serial 12)
eq "for real: the fix for a red main lands as a batch of exactly it" "12=yes 14=no 16=no alone=0 rc 0" "$(po_sbx_said "$po_out")"
po_sbx last; : > "$po_sd/gh/open-list"; po_out=$(QUEUE_IN_DRAIN=1 pos_queue "$po_sd" --batch 12 16)
eq "for real: the last change left in a batch opens a batch of one and lands" "12=yes 14=no 16=no alone=0 rc 0" "$(po_sbx_said "$po_out")"
po_sbx red; printf 'checks\tsuccess\ntests (web)\tfailure\nCI passed\tfailure\n' > "$po_sd/gh/checks-batch"; echo failure > "$po_sd/gh/batch-conclusion"
po_out=$(QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 pos_queue "$po_sd" --serial --because "landing now at the request of maya" 12)
eq "for real: a batch of one whose run went red lands nothing and says so" "12=no 14=no 16=no alone=0 rc 0 1" "$(po_sbx_said "$po_out") $(printf '%s\n' "$po_out" | grep -c '^The batch run is not green')"
eq "for real: and it is recorded by its bare number, so the suspects filter and a Land now both match it" "1" "$(cut -f1 "$po_sd/work/.scratch/queue/suspects.tsv" 2>/dev/null | grep -cx 12)"
po_sbx ghfail; printf 'check-runs\n' > "$po_sd/gh/fail.txt"; po_out=$(QUEUE_IN_DRAIN=1 pos_queue "$po_sd" --serial 12)
eq "for real: with GitHub failing every check read, nothing lands and the queue ends without an error" "12=no 14=no 16=no alone=0 rc 0" "$(po_sbx_said "$po_out")"
po_sbx redfix-red; echo 77 > "$po_sd/gh/red-main"; printf 'checks\tsuccess\ntests (web)\tfailure\nCI passed\tfailure\n' > "$po_sd/gh/checks-batch"; echo failure > "$po_sd/gh/batch-conclusion"
po_out=$(QUEUE_IN_DRAIN=1 pos_queue "$po_sd" --serial 12)
eq "for real: a red main's fix whose own run goes red is recorded and told, so the next drain does not run it again" "12=no 14=no 16=no alone=0 rc 0 1 1" "$(po_sbx_said "$po_out") $(cut -f1 "$po_sd/work/.scratch/queue/suspects.tsv" 2>/dev/null | grep -cx 12) $(printf '%s\n' "$po_out" | grep -c '^#12 dropped: its own test run went red while main is red')"
po_sbx redfix-base; echo 77 > "$po_sd/gh/red-main"
po_out=$(QUEUE_IN_DRAIN=1 QUEUE_TYPECHECK_COMMAND='grep -q "beds = 4" src/beds.ts' pos_queue "$po_sd" --serial 12)
eq "for real: a red main's fix lands though main's own type-check is red, its own full run the proof" "12=yes 14=no 16=no alone=0 rc 0 1" "$(po_sbx_said "$po_out") $(printf '%s\n' "$po_out" | grep -c 'this batch is the fix for the red main, taken alone, so it goes on')"
po_sbx base-stop
po_out=$(QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 QUEUE_TYPECHECK_COMMAND='grep -q "beds = 4" src/beds.ts' pos_queue "$po_sd" --serial --because "landing now at the request of maya" 12)
eq "for real: with main green, a red base type-check still stops a batch before it merges anything, as before" "12=no 14=no 16=no alone=0 rc 0 1" "$(po_sbx_said "$po_out") $(printf '%s\n' "$po_out" | grep -c '^Nothing was dropped for it')"
po_sbx in-run; printf '900\n' > "$po_sd/gh/open-batches"; echo in_progress > "$po_sd/gh/runs-900"
po_out=$(QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 pos_queue "$po_sd" --serial --because "landing now at the request of maya" 12)
eq "for real: Land now while another batch is in its run opens no second batch and closes nothing" "12=no 14=no 16=no alone=0 rc 0 0 0 1" "$(po_sbx_said "$po_out") $(grep -c 'X POST repos/{owner}/{repo}/pulls ' "$po_sd/gh/calls") $(grep -c 'pulls/900 -f state=closed' "$po_sd/gh/calls") $(printf '%s\n' "$po_out" | grep -c '^#12 waiting: another batch is being tested')"
rm -rf "$po_base"-sbx-*

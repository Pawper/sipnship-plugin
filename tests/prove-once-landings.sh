# Proven once (#3863), the landing paths through the real merge-queue.sh and batch.sh, in a git sandbox
# (tests/prove-once-sandbox.sh): each opens a batch of one, waits on its run and lands it, or refuses, under set -e,
# with a gh that can fail. Sourced by its own block. The sandbox is built once (main, and pull requests #12, #14 and
# #16) and copied for each case; the cases do not share anything, so they run side by side, PROVE_ONCE_JOBS (10) at a
# time, each in its own folder, and their results are read in the order written here, so a failure names its case.
. "$root/tests/prove-once-sandbox.sh"
po_l_base=$(pwd)/.scratch/prove-once-landings.$$
mkdir -p "$po_l_base"
# The one sandbox every case copies.
pos_setup "$po_l_base/seed" >/dev/null 2>&1
pos_pr "$po_l_base/seed" 12 src/beds.ts 'export const beds = 4;' 'Water the rooftop beds on a timer' >/dev/null
printf '14:%s\n' "$(pos_pr "$po_l_base/seed" 14 docs/beds.md 'The beds, watered.' 'Say how the beds are watered')" > "$po_l_base/seed/gh/open-list"
pos_pr "$po_l_base/seed" 16 src/beds.ts 'export const beds = 5;' 'Add a fifth bed' >/dev/null
printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\nCI passed\tsuccess\n' > "$po_l_base/seed/gh/checks-batch"
: > "$po_l_base/seed/gh/calls"

# po_l_copy CASE: the case's own copy of the sandbox, its main checkout pointed at its own origin.
po_l_copy() { cp -R "$po_l_base/seed" "$po_l_base/$1" && git -C "$po_l_base/$1/work" remote set-url origin "$po_l_base/$1/origin.git"; }
# po_l_said DIR OUT: which of the three landed, how many landed on their own, and the queue's exit status.
po_l_said() { echo "12=$(pos_landed "$1" 12) 14=$(pos_landed "$1" 14) 16=$(pos_landed "$1" 16) alone=$(pos_serial_merges "$1") $(printf '%s\n' "$2" | tail -n 1)"; }
po_l_red_batch() { printf 'checks\tsuccess\ntests (web)\tfailure\nCI passed\tfailure\n' > "$1/gh/checks-batch"; echo failure > "$1/gh/batch-conclusion"; }
po_l_now() { QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 pos_queue "$1" --serial --because "landing now at the request of maya" 12; }

# One function a case: DIR is its sandbox; it writes what it found to DIR/actual (and DIR/actual2 for a second look).
po_l_lone() { o=$(QUEUE_IN_DRAIN=1 pos_queue "$1" --serial 12); po_l_said "$1" "$o" > "$1/actual"; }
po_l_landnow() { o=$(po_l_now "$1"); po_l_said "$1" "$o" > "$1/actual"; }
po_l_redfix() { echo 77 > "$1/gh/red-main"; o=$(QUEUE_IN_DRAIN=1 pos_queue "$1" --serial 12); po_l_said "$1" "$o" > "$1/actual"; }
po_l_last() { : > "$1/gh/open-list"; o=$(QUEUE_IN_DRAIN=1 pos_queue "$1" --batch 12 16); po_l_said "$1" "$o" > "$1/actual"; }
po_l_red() {
  po_l_red_batch "$1"; o=$(po_l_now "$1")
  echo "$(po_l_said "$1" "$o") $(printf '%s\n' "$o" | grep -c '^The batch run is not green')" > "$1/actual"
  cut -f1 "$1/work/.scratch/queue/suspects.tsv" 2>/dev/null | grep -cx 12 > "$1/actual2"
}
po_l_ghfail() { printf 'check-runs\n' > "$1/gh/fail.txt"; o=$(QUEUE_IN_DRAIN=1 pos_queue "$1" --serial 12); po_l_said "$1" "$o" > "$1/actual"; }
po_l_redfix_red() {
  echo 77 > "$1/gh/red-main"; po_l_red_batch "$1"; o=$(QUEUE_IN_DRAIN=1 pos_queue "$1" --serial 12)
  echo "$(po_l_said "$1" "$o") $(cut -f1 "$1/work/.scratch/queue/suspects.tsv" 2>/dev/null | grep -cx 12) $(printf '%s\n' "$o" | grep -c '^#12 dropped: its own test run went red while main is red')" > "$1/actual"
}
po_l_redfix_base() {
  echo 77 > "$1/gh/red-main"; o=$(QUEUE_IN_DRAIN=1 QUEUE_TYPECHECK_COMMAND='grep -q "beds = 4" src/beds.ts' pos_queue "$1" --serial 12)
  echo "$(po_l_said "$1" "$o") $(printf '%s\n' "$o" | grep -c 'this batch is the fix for the red main, taken alone, so it goes on')" > "$1/actual"
}
po_l_base_stop() {
  o=$(QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 QUEUE_TYPECHECK_COMMAND='grep -q "beds = 4" src/beds.ts' pos_queue "$1" --serial --because "landing now at the request of maya" 12)
  echo "$(po_l_said "$1" "$o") $(printf '%s\n' "$o" | grep -c '^Nothing was dropped for it')" > "$1/actual"
}
po_l_in_run() {
  printf '900\n' > "$1/gh/open-batches"; echo in_progress > "$1/gh/runs-900"; o=$(po_l_now "$1")
  echo "$(po_l_said "$1" "$o") $(grep -c 'X POST repos/{owner}/{repo}/pulls ' "$1/gh/calls") $(grep -c 'pulls/900 -f state=closed' "$1/gh/calls") $(printf '%s\n' "$o" | grep -c '^#12 waiting: another batch is being tested')" > "$1/actual"
}

# Side by side, a bounded number at a time; each waited for by its own process number, never "wait" for all.
po_l_cases="lone landnow redfix last red ghfail redfix_red redfix_base base_stop in_run"
po_l_pids=""; po_l_n=0
for po_l_c in $po_l_cases; do
  po_l_copy "$po_l_c"
  ( set +e; "po_l_$po_l_c" "$po_l_base/$po_l_c" ) > "$po_l_base/$po_l_c.log" 2>&1 &
  po_l_pids="$po_l_pids $!"; po_l_n=$((po_l_n + 1))
  if [ "$po_l_n" -ge "${PROVE_ONCE_JOBS:-10}" ]; then for po_l_p in $po_l_pids; do wait "$po_l_p" || true; done; po_l_pids=""; po_l_n=0; fi
done
for po_l_p in $po_l_pids; do wait "$po_l_p" || true; done
po_l_got() { cat "$po_l_base/$1/$2" 2>/dev/null || echo "(no result: see $po_l_base/$1.log)"; }

eq "for real: a drain's lone change lands as a batch, with what finished meanwhile, none on its quick checks" "12=yes 14=yes 16=no alone=0 rc 0" "$(po_l_got lone actual)"
eq "for real: Land now on one change lands it as a batch of only it" "12=yes 14=no 16=no alone=0 rc 0" "$(po_l_got landnow actual)"
eq "for real: the fix for a red main lands as a batch of exactly it" "12=yes 14=no 16=no alone=0 rc 0" "$(po_l_got redfix actual)"
eq "for real: the last change left in a batch opens a batch of one and lands" "12=yes 14=no 16=no alone=0 rc 0" "$(po_l_got last actual)"
eq "for real: a batch of one whose run went red lands nothing and says so" "12=no 14=no 16=no alone=0 rc 0 1" "$(po_l_got red actual)"
eq "for real: and it is recorded by its bare number, so the suspects filter and a Land now both match it" "1" "$(po_l_got red actual2)"
eq "for real: with GitHub failing every check read, nothing lands and the queue ends without an error" "12=no 14=no 16=no alone=0 rc 0" "$(po_l_got ghfail actual)"
eq "for real: a red main's fix whose own run goes red is recorded and told, so the next drain does not run it again" "12=no 14=no 16=no alone=0 rc 0 1 1" "$(po_l_got redfix_red actual)"
eq "for real: a red main's fix lands though main's own type-check is red, its own full run the proof" "12=yes 14=no 16=no alone=0 rc 0 1" "$(po_l_got redfix_base actual)"
eq "for real: with main green, a red base type-check still stops a batch before it merges anything, as before" "12=no 14=no 16=no alone=0 rc 0 1" "$(po_l_got base_stop actual)"
eq "for real: Land now while another batch is in its run opens no second batch and closes nothing" "12=no 14=no 16=no alone=0 rc 0 0 0 1" "$(po_l_got in_run actual)"
rm -rf "$po_l_base"

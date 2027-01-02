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
po_l_s18=$(pos_pr "$po_l_base/seed" 18 docs/rota.md 'The watering rota.' 'Write down the watering rota')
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
# The workflow's own token is refused when the batch's pull request is opened (#6971): both changes land on their own.
po_l_refused() {
  printf '14:%s\n18:%s\n' "$(cut -f2 "$1/gh/pr-14")" "$(cut -f2 "$1/gh/pr-18")" > "$1/gh/open-list"
  printf 'X POST repos/{owner}/{repo}/pulls -f base\n' > "$1/gh/fail.txt"
  printf 'gh: GitHub Actions is not permitted to create or approve pull requests. (HTTP 403)\n' > "$1/gh/fail-msg"
  o=$(QUEUE_IN_DRAIN=1 QUEUE_OWN_TOKEN=yes pos_queue "$1" --batch 14 18)
  echo "squashed=$(pos_serial_merges "$1") said=$(printf '%s\n' "$o" | grep -c 'landing the changes one at a time') asked=$(po_l_calls "$1" 'X POST repos/{owner}/{repo}/pulls -f base') $(printf '%s\n' "$o" | tail -n 1)" > "$1/actual"
}
po_l_ghfail() { printf 'check-runs\n' > "$1/gh/fail.txt"; o=$(QUEUE_IN_DRAIN=1 pos_queue "$1" --serial 12); po_l_said "$1" "$o" > "$1/actual"; }
po_l_redfix_red() {
  echo 77 > "$1/gh/red-main"; po_l_red_batch "$1"; o=$(QUEUE_IN_DRAIN=1 pos_queue "$1" --serial 12)
  echo "$(po_l_said "$1" "$o") $(cut -f1 "$1/work/.scratch/queue/suspects.tsv" 2>/dev/null | grep -cx 12) $(printf '%s\n' "$o" | grep -c '^#12 dropped: its own test run went red while main is also red')" > "$1/actual"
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

# A batch left for a wake (#4379): the run that opened it ends at once (QUEUE_BATCH_WAKE=end), and a later drain, another
# process, lands it, halves it or leaves it alone. po_l_leave DIR: the leaving run, whose output is DIR/leave.out. Batch
# #41 is then open with its note, its run finished (the stand-in's checks-batch) unless the case says it is still going.
po_l_leave() { QUEUE_IN_DRAIN=1 QUEUE_IN_REQUEST=1 QUEUE_BATCH_WAKE=end pos_queue "$1" --serial --because "landing now at the request of maya" 12 > "$1/leave.out"; }
po_l_drain() { printf '41\n' > "$1/gh/open-batches"; QUEUE_ROUND=off QUEUE_BATCH_WAKE=end POS_TRACE="${po_l_trace:-}" pos_queue "$1" --drain; }
po_l_calls() { grep -c -- "$2" "$1/gh/calls" || true; }
po_l_left() {
  po_l_leave "$1"
  echo "$(po_l_said "$1" "$(cat "$1/leave.out")") opened=$(po_l_calls "$1" 'X POST repos/{owner}/{repo}/pulls ') merged=$(po_l_calls "$1" 'pulls/41/merge') note=$(grep -c 'merge-queue:wake -->' "$1/gh/comments-41" 2>/dev/null || echo 0) began=$(grep -c 'merge-queue:started [0-9]' "$1/gh/comments-41" 2>/dev/null || echo 0) said=$(grep -c 'stepped aside\|holds no machine' "$1/leave.out")" > "$1/actual"
}
# po_l_tail FILE: the last 80 lines of a trace, then the last 30 of the queue's own process (the first line's number).
po_l_tail() { printf ' trace: '; tail -n 80 "$1" 2>/dev/null | tr '\n' '|'; printf ' main: '; tail -n 3000 "$1" 2>/dev/null | grep "^+$(sed -n '1s/^+\([0-9]*\) .*/\1/p' "$1" 2>/dev/null) " | tail -n 30 | tr '\n' '|'; }
po_l_woken() {
  po_l_leave "$1"; echo $(( $(date +%s) - 900 )) > "$1/gh/created-41"; po_l_trace="$1/trace.txt"; o=$(po_l_drain "$1"); po_l_trace=
  echo "$(po_l_said "$1" "$o") merged=$(po_l_calls "$1" 'pulls/41/merge') second=$(po_l_calls "$1" 'X POST repos/{owner}/{repo}/pulls ') said=$(printf '%s\n' "$o" | grep -c 'merged batch #41')" > "$1/actual"
  [ -z "${PO_KEEP_TRACE:-}" ] || cp "$1/trace.txt" "$PO_KEEP_TRACE.$(basename "$1")" 2>/dev/null
  printf '%s\n' "$o" | tail -n 1 | grep -q 'rc 0$' || { printf 'trail: '; printf '%s\n' "$o" | tail -n 6 | tr '\n' '|'; cat "$1/work/.scratch/queue/pipe.step" 2>/dev/null; po_l_tail "$1/trace.txt"; } >> "$1/actual"
  if [ -s "$1/work/.scratch/queue/batch-run.seconds" ]; then echo run=set; else echo run=unset; fi > "$1/actual2"
}
po_l_woken_red() {
  po_l_leave "$1"; echo $(( $(date +%s) - 900 )) > "$1/gh/created-41"; po_l_red_batch "$1"; po_l_trace="$1/trace.txt"; o=$(po_l_drain "$1"); po_l_trace=
  echo "$(po_l_said "$1" "$o") closed=$(po_l_calls "$1" 'pulls/41 -f state=closed') halved=$(printf '%s\n' "$o" | grep -c 'went red; finding the change')" > "$1/actual"
  [ -z "${PO_KEEP_TRACE:-}" ] || cp "$1/trace.txt" "$PO_KEEP_TRACE.$(basename "$1")" 2>/dev/null
  printf '%s\n' "$o" | tail -n 1 | grep -q 'rc 0$' || { printf 'trail: '; printf '%s\n' "$o" | tail -n 6 | tr '\n' '|'; cat "$1/work/.scratch/queue/pipe.step" 2>/dev/null; po_l_tail "$1/trace.txt"; } >> "$1/actual"
}
po_l_woken_live() {
  po_l_leave "$1"; rm -f "$1/gh/runs-done"; echo in_progress > "$1/gh/runs-41"; po_l_trace="$1/trace.txt"; o=$(po_l_drain "$1"); po_l_trace=
  echo "$(po_l_said "$1" "$o") second=$(po_l_calls "$1" 'X POST repos/{owner}/{repo}/pulls ') closed=$(po_l_calls "$1" 'state=closed') cancelled=$(po_l_calls "$1" 'X POST.*cancel\|X POST.*rerun') said=$(printf '%s\n' "$o" | grep -c 'a batch is in its full run')" > "$1/actual"
}

# Side by side, a bounded number at a time; each waited for by its own process number, never "wait" for all.
po_l_cases="refused lone landnow redfix last red ghfail redfix_red redfix_base base_stop in_run left woken woken_red woken_live"
# Fewer at a time on Windows, where every process start is slow and a busy machine is shared with other checks (#7332).
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) po_l_jobs=${PROVE_ONCE_JOBS:-4} ;; *) po_l_jobs=${PROVE_ONCE_JOBS:-10} ;; esac
po_l_pids=""; po_l_n=0
for po_l_c in $po_l_cases; do
  po_l_copy "$po_l_c"
  ( set +e; "po_l_$po_l_c" "$po_l_base/$po_l_c" ) > "$po_l_base/$po_l_c.log" 2>&1 &
  po_l_pids="$po_l_pids $!"; po_l_n=$((po_l_n + 1))
  if [ "$po_l_n" -ge "$po_l_jobs" ]; then for po_l_p in $po_l_pids; do wait "$po_l_p" || true; done; po_l_pids=""; po_l_n=0; fi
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
eq "for real: a run on a runner opens the batch, asks for its run, notes it and ends without merging" "12=no 14=no 16=no alone=0 rc 0 opened=1 merged=0 note=1 began=1 said=1" "$(po_l_got left actual)"
eq "for real: the next drain, another process, lands the green batch and opens no second one" "12=yes 14=no 16=no alone=0 rc 0 merged=1 second=1 said=1" "$(po_l_got woken actual)"
eq "for real: and it writes the run's length for Cost from the batch's own note" "run=set" "$(po_l_got woken actual2)"
eq "for real: the next drain finds a red batch closed and halves it" "12=no 14=no 16=no alone=0 rc 0 closed=1 halved=1" "$(po_l_got woken_red actual)"
eq "for real: a drain that starts while the left batch is in its run makes no second batch, closes nothing, restarts nothing" "12=no 14=no 16=no alone=0 rc 0 second=1 closed=0 cancelled=0 said=1" "$(po_l_got woken_live actual)"
eq "for real: with the workflow's token refused the batch's pull request, two green changes land one at a time, with one line saying why" "squashed=2 said=1 asked=1 rc 0" "$(po_l_got refused actual)"
rm -rf "$po_l_base"

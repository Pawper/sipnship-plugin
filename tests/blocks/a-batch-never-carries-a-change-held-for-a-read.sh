section 'a batch never carries a change held for a read, is never held itself, and closes at the first failed check (queue)'
# The queue's own functions, run under set -e with a small stand-in for GitHub. The sample project is Maya's
# rooftop-garden app: batch 900 carries 40 "Water the beds" and 42 "Shade the seedlings".
hb_q="$root/templates/scripts/ci/queue"
hb_dir=$(mktemp -d)
hb_gh_src() {
  . "$root/templates/scripts/ci/batch-lib.sh"; . "$hb_q/rules-serial.sh"; . "$hb_q/held.sh"; . "$hb_q/batch-held.sh"; . "$hb_q/old-batch.sh"
  . "$root/templates/scripts/ci/waiting-hold-lib.sh"
  tab=$(printf '\t'); flaky_dir=$hb_dir/q; mkdir -p "$flaky_dir"; round=1; here=$root/templates/scripts/ci
  say() { printf '%s\n' "$*" >> "$hb_dir/said"; }
  gh_write() { printf '%s\n' "$*" >> "$hb_dir/write.calls"; }
  queue_note_post() { printf '%s: %s\n' "$1" "$2" >> "$hb_dir/notes"; }
  settle_held() { printf '%s\n' "$1" >> "$hb_dir/settled-held"; }
  cancel_branch_runs() { printf '%s\n' "$1" >> "$hb_dir/cancelled"; }
  gh() {
    printf '%s\n' "$*" >> "$hb_dir/gh.calls"
    [ ! -f "$hb_dir/down" ] || { echo "HTTP 502" >&2; return 1; }
    hb_n=$(printf '%s' "$*" | sed -n 's#.*/\(pulls\|issues\)/\([0-9]*\)[ /?].*#\2#p')
    case "$*" in
      *"issues?state=open"*) cat "$hb_dir/waiting" 2>/dev/null || true ;;
      *"/pulls/"*"/files"*) cat "$hb_dir/files-$hb_n" 2>/dev/null || printf 'packages/service/src/water.ts\n\036\n' ;;
      *"/pulls/"*"/commits"*) : ;;
      *"/issues/"*"/comments"*) cat "$hb_dir/cm-$hb_n" 2>/dev/null || true ;;
      *"/pulls/"*".state + "*) printf '%s\036%s\036%s' "$(cat "$hb_dir/st-$hb_n" 2>/dev/null || echo open)" "$(cat "$hb_dir/lb-$hb_n" 2>/dev/null || true)" "$(cat "$hb_dir/bd-$hb_n" 2>/dev/null || true)" ;;
      *"/pulls/"*'.head.sha)\n'*) echo "sha$hb_n"; cat "$hb_dir/bd-$hb_n" 2>/dev/null || true ;; # head, then body, in one read
      *"/pulls/"*".body"*) cat "$hb_dir/bd-$hb_n" 2>/dev/null || true ;;
      *"/pulls/"*"head.ref"*) echo "batch-$hb_n" ;;
      *"pulls?state=open"*) cat "$hb_dir/open" 2>/dev/null || true ;;
      *"/pulls/"*"-X PATCH"*) : ;;
    esac
    return 0
  }
}
hb_reset() { rm -rf "$hb_dir"/*; mkdir -p "$hb_dir"; printf -- '- #40 Water the beds\n- #42 Shade the seedlings\n' > "$hb_dir/bd-900"; }
# hb_run CODE: CODE in a subshell with set -e; prints what it printed, then rc=.
hb_run() { mkdir -p "$hb_dir/q"; : > "$hb_dir/q/waiting-issues.cache"; (set -e; hb_gh_src; eval "$1") 2>&1; echo "rc=$?"; }
hb_has() { printf '%s\n' "$2" | grep -c -F -- "$1" || true; }
hb_wc() { if [ -f "$hb_dir/$2" ]; then grep -c -F -- "$1" "$hb_dir/$2" || true; else echo 0; fi; }
hb_design() { printf 'specs/012-planting/spec.md\n\036\n+## Open decisions\n+- Which beds go first?\n' > "$hb_dir/files-$1"; }

# 2. A change held for a read is left out wherever its hold is written.
hb_reset; hb_design 42
eq "a design with an open decision is a hold, and the words say it waits for a read" "1 1" "$(hb_has 'open decision' "$(hb_run 'batch_member_hold_why 42')") $(hb_has 'waits for your read' "$(hb_run 'batch_member_hold_why 42')")"
eq "a change that builds something is free" "rc=0" "$(hb_run 'batch_member_hold_why 40')"
hb_reset; printf 'queue:hold' > "$hb_dir/lb-42"
eq "the hold label is a hold" "held by its label|rc=0" "$(hb_run 'batch_member_hold_why 42' | tr '\n' '|' | sed 's/|$//')"
hb_reset; printf 'Water the shaded beds.\nQueue: hold\n' > "$hb_dir/bd-42"
eq "a Queue: hold line in its body is a hold" "1" "$(hb_has 'Queue: hold' "$(hb_run 'batch_member_hold_why 42')")"
hb_reset; printf 'Shade the seedlings.\n\nCloses #77\n' > "$hb_dir/bd-42"; printf '77\n' > "$hb_dir/waiting"
eq "a change whose closing issue waits on the owner is a hold, with no label at all" "1" "$(hb_has 'waits for your answer' "$(hb_run 'batch_member_hold_why 42')")"
printf '78\n' > "$hb_dir/waiting"
eq "an issue that waits is only the one it closes" "rc=0" "$(hb_run 'batch_member_hold_why 42')"
hb_reset; hb_design 42; printf '2026-12-01T00:00:00Z\tapproved\n' > "$hb_dir/cm-42"
eq "a design the owner has read, and no commit has changed since, is free" "rc=0" "$(hb_run 'batch_member_hold_why 42')"
hb_reset; hb_design 42; printf 'closed\n' > "$hb_dir/st-42"
eq "a change already closed is not asked about" "rc=0" "$(hb_run 'batch_member_hold_why 42')"
hb_reset; hb_design 42; : > "$hb_dir/down"
eq "a read that fails holds nothing" "rc=0" "$(hb_run 'batch_member_hold_why 42')"
# A hold is never taken off by this code: nothing but reads and the batch's close are ever written.
hb_reset; hb_design 42; printf 'queue:hold' > "$hb_dir/lb-42"; hb_run 'batch_member_hold_why 42; batch_close_held 900' >/dev/null
eq "no label is removed and none is added by it" "0 0" "$(hb_wc 'DELETE' write.calls) $(hb_wc 'labels' write.calls)"
eq "the batch's cut asks it of every change, after the label and line reads" "1" "$(grep -c 'hw=$(pr_held "$pr"); \[ -n "$hw" \] || hw=$(batch_member_hold_why "$pr")' "$hb_q/batch.sh")"
eq "just before it merges, the batch asks it too (a change let past a hold by hand stays)" "1" "$(grep -c 'batch_member_hold_why "$bo_pr"' "$hb_q/lock.sh")"

# A project that does not hold its designs (QUEUE_HOLD_DESIGNS=off) has none of them left out; its waits and holds still count.
hb_reset; hb_design 42
eq "with designs not held, a design is free in a batch" "rc=0 rc=1" "$(hb_run 'QUEUE_HOLD_DESIGNS=off; batch_member_hold_why 42') $(hb_run 'QUEUE_HOLD_DESIGNS=off; batch_close_held 900' | tail -n 1)"
hb_reset; printf 'Shade the seedlings.\n\nCloses #77\n' > "$hb_dir/bd-42"; printf '77\n' > "$hb_dir/waiting"
eq "and a change whose issue waits is still left out" "1" "$(hb_has 'waits for your answer' "$(hb_run 'QUEUE_HOLD_DESIGNS=off; batch_member_hold_why 42')")"
# The owner's press wins: a change they asked to land now or next is never left out, read from the queue's own request lists.
hb_reset; hb_design 42
eq "a Land now on a design nothing had held lands: it is on the rush list the queue keeps" "rc=0" "$(hb_run 'printf "42\n" > "$flaky_dir/rush.list"; batch_member_hold_why 42')"
eq "and its batch is not closed for it" "rc=1 0" "$(hb_run 'printf "42\n" > "$flaky_dir/rush.list"; batch_close_held 900' | tail -n 1) $(hb_wc 'state=closed' write.calls)"
eq "a Land next, noted by the queue's own rush_asked_note from its open requests, wins the same way" "rc=0" "$(hb_run '. "$hb_q/rush-levels.sh"; rush_asked_note "$(printf "r1\tland-next\t42\tmaya\n")"; batch_member_hold_why 42')"
hb_reset; hb_design 42
eq "a request already answered no longer wins" "1" "$(hb_has 'waits for your read' "$(hb_run '. "$hb_q/rush-levels.sh"; printf "r1\n" > "$flaky_dir/requests.done"; rush_asked_note "$(printf "r1\tland-next\t42\tmaya\n")"; batch_member_hold_why 42')")"
eq "a held label is still a hold for a press: a land request is refused for it by the requests' own guard" "1" "$(grep -c 'never past a hold\|Never past a hold' "$hb_q/requests.sh")"
# The waiting list is read once, not once a change.
hb_reset; hb_design 42; printf 'Shade.\nCloses #77\n' > "$hb_dir/bd-42"; printf 'Water.\nCloses #78\n' > "$hb_dir/bd-40"
hb_run 'batch_close_held 900' >/dev/null
eq "the issues waiting on the owner are read once for every change of a batch" "1" "$(hb_wc 'issues?state=open' gh.calls)"

# 3. A batch found to carry one is closed at once, with the reason, its checks stopped; the others are put together again.
hb_reset; hb_design 42
hb_out=$(hb_run 'settled=""; batch_close_held 900; echo "settled=[$settled]"')
eq "closed: the batch is closed, its run cancelled, the reason and the change named" "rc=0 1 1 1 1" "$(printf '%s' "$(printf '%s\n' "$hb_out" | tail -n 1)") $(hb_wc 'state=closed' write.calls) $(hb_wc 'batch-900' cancelled) $(hb_wc 'is held (its spec carries an open decision' notes) $(hb_has 'settled=[ 900]' "$hb_out")"
eq "and it says so in the round's own words" "1" "$(hb_wc 'closed batch #900' said)"
hb_reset
eq "a batch whose changes are all free is left alone" "rc=1 0" "$(hb_run 'batch_close_held 900' | tail -n 1) $(hb_wc 'state=closed' write.calls)"
hb_reset; hb_design 42
eq "a change let past its hold by hand does not close its batch" "rc=1 0" "$(hb_run 'QUEUE_HELD_OK=42; batch_close_held 900' | tail -n 1) $(hb_wc 'state=closed' write.calls)"
hb_reset; hb_design 42; : > "$hb_dir/down"
eq "a batch that cannot be read is never closed" "rc=1 0" "$(hb_run 'batch_close_held 900' | tail -n 1) $(hb_wc 'state=closed' write.calls)"
hb_reset; hb_design 42
eq "the drain's settling asks it first, and settles by the old rule when it left the batch" "1" "$(grep -c 'batch_close_held "$bp" || old_batch_settle "$bp"' "$root/templates/scripts/ci/merge-queue.sh")"
# The hold is asked for the batch's changes, whatever marks the batch itself carries (a hold, a pause, a label of any kind).
hb_reset; hb_design 42; printf 'queue:hold,queue:paused,state:blocked' > "$hb_dir/lb-900"
eq "a batch carrying marks of its own is still read and still closed" "rc=0 1" "$(hb_run 'batch_close_held 900' | tail -n 1) $(hb_wc 'state=closed' write.calls)"
# A change another agent is reading, or sent back, is taken out of a batch that already carries it (#5078).
# The comments read answers author, kind, tie, what its app may do, mark: here the owner's own.
hb_own() { while IFS= read -r hb_l; do printf 'maya\tUser\tOWNER\tnone\t%s\n' "$hb_l"; done; }
hb_reset; printf '<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n' | hb_own > "$hb_dir/cm-42"
hb_out=$(hb_run 'pr_field() { echo "sha$1"; }; settled=""; batch_close_held 900; echo "settled=[$settled]"')
eq "a batch carrying a change sent back is closed, its run cancelled, the reason named, the others put together again" "rc=0 1 1 1 1" "$(printf '%s\n' "$hb_out" | tail -n 1) $(hb_wc 'state=closed' write.calls) $(hb_wc 'batch-900' cancelled) $(hb_wc 'sent it back with something to fix' notes) $(hb_has 'settled=[ 900]' "$hb_out")"
hb_reset; printf '<!-- sipnship-reading head=sha42 state=reading findings=0 -->\n' | hb_own > "$hb_dir/cm-42"
eq "one whose reading has not ended is taken out the same way" "rc=0 1" "$(hb_run 'pr_field() { echo "sha$1"; }; batch_close_held 900' | tail -n 1) $(hb_wc 'state=closed' write.calls)"
hb_reset; printf '<!-- sipnship-reading head=sha42 state=sent-back findings=2 -->\n<!-- sipnship-reading head=sha42 state=sound findings=0 -->\n' | hb_own > "$hb_dir/cm-42"
eq "one read again and sound stays in its batch" "rc=1 0" "$(hb_run 'pr_field() { echo "sha$1"; }; batch_close_held 900' | tail -n 1) $(hb_wc 'state=closed' write.calls)"
eq "and is found by its body's mark, never by its labels, so a run never leaves it behind" "1" "$(grep -c 'select(is_batch)' "$hb_q/turn.sh")"
eq "turn_open_batches never reads labels" "0" "$(sed -n '/^turn_open_batches() {/,/^}/p' "$hb_q/turn.sh" | grep -c 'labels')"

# 1. The batch's own pull request is never held for a read.
hb_reset; hb_design 900; printf '7:false\n900:true\n' > "$hb_dir/open"; hb_design 7
hb_run 'QUEUE_HOLD_DESIGNS=on; pr_approval_state() { echo none; }; hold_designs' >/dev/null
eq "a batch's pull request, known by its mark, is neither labelled nor written on, and its design is held" "0 1" "$(hb_wc '/issues/900/labels' write.calls) $(hb_wc '/issues/7/labels' write.calls)"
eq "no note is left on it" "0" "$(hb_wc '900:' notes)"

# 5. A batch with a failed check is closed as soon as the failure is known: the verdict is failed with other checks pending.
hb_real() { (set -e; . "$root/templates/scripts/ci/run-lib.sh"; run_verdict "$(printf "$1")" 100 0 5); }
eq "a failed part with others still running reads as failed now" "failed: tests (web)" "$(hb_real 'tests (web)\tcompleted\tfailure\t0\t\ntests (shell)\tin_progress\t\t0\t\nlint\tqueued\t\t0\t\n')"
eq "a cancelled or skipped part with others running is not a failure" "pending" "$(hb_real 'tests (web)\tcompleted\tcancelled\t0\t\ntests (shell)\tin_progress\t\t0\t\nlint\tcompleted\tskipped\t0\t\n')"
eq "a run with only cancelled parts is stopped, never failed" "canceled: tests (web)" "$(hb_real 'tests (web)\tcompleted\tcancelled\t0\t\nlint\tcompleted\tskipped\t0\t\n')"
eq "and a run that is all skipped or passed is green" "green" "$(hb_real 'lint\tcompleted\tskipped\t0\t\ntests\tcompleted\tsuccess\t0\t\n')"
eq "wait_for_run returns at the first failed read, before the rest end" "1" "$(sed -n '/^wait_for_run() {/,/^}/p' "$hb_q/runs.sh" | grep -c '1) record_flaky "$1" "$run_id" failed; return 1 ;;')"
eq "batch.sh closes the batch with its run cancelled and keeps the record the next run reads (batch_red)" "1 1" "$(grep -c 'close_pr "$batch_pr" "${bpo_said' "$hb_q/batch.sh") $(grep -c 'batch_red "$branch" "$carried" "$dropped"' "$hb_q/batch.sh")"
rm -rf "$hb_dir"

# Sourced by run.sh's "batch helpers" block: the batch step looks at the open batches again just before its branch is
# cut and just before it is opened (queue/open-batches.sh). Each stop is run as batch.sh's own line runs it (the line
# is read from batch.sh), inside a subshell with set -e on, and the subshell's exit status is checked. GitHub is a stub
# that writes down each call and answers a 5xx (a non-zero end) for any call matching a line of fail.txt, so every read
# is also tried failing. The sample project is Maya's rooftop-garden app: batch #900 is open; #40 and #42 are changes.
bo_q=${BO_Q:-"$root/templates/scripts/ci/queue"}
bo_b="$bo_q/batch.sh"
bo_dir=$(mktemp -d)
bo_src() { . "$root/templates/scripts/ci/batch-lib.sh"; . "$bo_q/turn.sh"; . "$bo_q/rules-serial.sh"; . "$bo_q/open-batches.sh"; . "$bo_q/lock.sh"; . "$bo_q/old-batch.sh"; . "$bo_q/batch-refusals.sh"; }
bo_stub() {
  flaky_dir=$bo_dir/q; mkdir -p "$flaky_dir"; tab=$(printf '\t')
  gh() {
    printf '%s\n' "$*" >> "$bo_dir/gh.calls"
    if [ -s "$bo_dir/fail.txt" ]; then while IFS= read -r bo_p; do case "$*" in *"$bo_p"*) echo "HTTP 502: Bad Gateway" >&2; return 1 ;; esac; done < "$bo_dir/fail.txt"; fi
    case "$*" in
      *"pulls?state=open"*) cat "$bo_dir/open.txt" 2>/dev/null || true ;;
      *"/pulls/"*".state + "*) bo_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); cat "$bo_dir/state-$bo_n" 2>/dev/null || printf 'open false\t\tfalse\n' ;;
      *"/pulls/"*"--jq .head.sha"*) bo_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); echo "sha$bo_n" ;;
      *"/git/matching-refs/queue/mergeno/"*) awk 'END { print NR + 0 }' "$bo_dir/mergeno.refs" 2>/dev/null || echo 0 ;;
      *"/commits/"*"/check-runs"*) cat "$bo_dir/checks" 2>/dev/null || true ;;
      *"/pulls/"*"/files"*) printf 'specs/009-queue-requests/spec.md\n\036\n+## Open decisions\n' ;;
      *"/pulls/"*'.head.sha)\n'*) bo_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); echo "sha$bo_n"; cat "$bo_dir/body-$bo_n" 2>/dev/null || true ;; # head, then body, in one read
      *"/pulls/"*".body"*) bo_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); cat "$bo_dir/body-$bo_n" 2>/dev/null || true ;;
      *"/issues/"*"labels"*) bo_n=$(printf '%s' "$*" | sed -n 's#.*/issues/\([0-9]*\) .*#\1#p'); cat "$bo_dir/labels-$bo_n" 2>/dev/null || true ;;
      *"/pulls/"*"created_at"*) bo_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); printf '%s\tbatch-%s\n' "$(cat "$bo_dir/created-$bo_n" 2>/dev/null || echo $(( $(date +%s) - 600 )))" "$bo_n" ;;
      *"/actions/runs/"*"/jobs"*) bo_n=$(printf '%s' "$*" | sed -n 's#.*/actions/runs/\([0-9]*\)/jobs.*#\1#p'); cat "$bo_dir/jobs-$bo_n" 2>/dev/null || true ;;
      *"runs?branch=batch-"*) bo_n=$(printf '%s' "$*" | sed -n 's#.*branch=batch-\([0-9]*\).*#\1#p'); cat "$bo_dir/runs-$bo_n" 2>/dev/null || true ;;
      *"runs?branch=branch-"*) bo_n=$(printf '%s' "$*" | sed -n 's#.*branch=branch-\([0-9]*\).*#\1#p'); printf '7%s\tcancelled\n' "$bo_n" ;;
    esac
    return 0
  }
  gh_write() { printf '%s\n' "$*" >> "$bo_dir/write.calls"; case "$*" in *git/refs*) echo ref >> "$bo_dir/mergeno.refs" ;; esac; if [ -s "$bo_dir/wfail.txt" ]; then case "$*" in *"$(sed -n 1p "$bo_dir/wfail.txt")"*) sed -n 2p "$bo_dir/wfail.txt" >&2; return 1 ;; esac; fi; return 0; }
  pr_field() { echo "branch-$1"; }
  required_on() { cat "$bo_dir/required" 2>/dev/null || echo pending; }
}
bo_reset() { rm -rf "$bo_dir/q" "$bo_dir"/*.calls "$bo_dir/fail.txt" "$bo_dir/open.txt" "$bo_dir"/created-* "$bo_dir"/runs-* "$bo_dir"/jobs-* "$bo_dir/required" "$bo_dir"/state-* "$bo_dir/checks" "$bo_dir/wfail.txt" "$bo_dir/gh.err" "$bo_dir"/body-* "$bo_dir"/labels-* "$bo_dir/out"; mkdir -p "$bo_dir/q"; }
# bo_run CODE: CODE inside a subshell with set -e, the queue's way; prints what it said and, last, "rc=" its exit status.
bo_run() { (set -e; bo_src; bo_stub; prs="40 42"; carried=""; eval "$1") > "$bo_dir/out" 2>"$bo_dir/stderr"; bo_rc=$?; cat "$bo_dir/out"; echo "rc=$bo_rc"; }
bo_live() { printf '900\n' > "$bo_dir/open.txt"; echo $(( $(date +%s) - 60 )) > "$bo_dir/created-900"; }
bo_writes() { if [ -f "$bo_dir/write.calls" ]; then awk 'END { print NR + 0 }' "$bo_dir/write.calls"; else echo 0; fi; }
bo_has() { printf '%s\n' "$2" | grep -c -F -- "$1" || true; }
bo_line() { printf '%s\n' "$2" | grep -c -x -F -- "$1" || true; }
bo_wc() { if [ -f "$bo_dir/$2" ]; then grep -c -- "$1" "$bo_dir/$2" || true; else echo 0; fi; }
# batch.sh's own three stops, as written there.
bo_cut=$(grep '^batch_open_gate cut ' "$bo_b" | sed 's/ #.*//')
bo_opn=$(grep '^batch_open_gate open ' "$bo_b" | sed 's/ #.*//')
bo_kn=$(grep '^  batch_open_known ' "$bo_b" | sed 's/; if .*//')
bo_two=$(printf '40\tWater the beds\n42\tShade the seedlings\n')

# The rule, pure, and when a batch counts as in its run (the batch-first wait's rule and settings).
eq "the rule: none open goes on; a failed read, of the list or of one batch, is never none open" "go|unread|unread 901|run 900|go" \
  "$( (set -e; bo_src; echo "$(batch_open_step yes '')|$(batch_open_step no '')|$(batch_open_step yes "$(printf '900\tlive\n901\tunread')")|$(batch_open_step yes "$(printf '900\tlive\n903\tno-run')")|$(batch_open_step yes "$(printf '900\tover\n903\tno-run')")") )"
bo_reset; bo_live
eq "a batch opened a minute ago is in its run before its check is even listed" "live" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; echo in_progress > "$bo_dir/runs-900"
eq "a batch ten minutes old is in its run while a run of its check is going" "live" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; echo completed > "$bo_dir/runs-900"
eq "and not once its runs have ended, so it is landed or closed as before" "ended" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; echo $(( $(date +%s) - 3600 )) > "$bo_dir/created-900"; echo in_progress > "$bo_dir/runs-900"
eq "never past QUEUE_TURN_BATCH_MINUTES (30): it holds nobody for ever" "over|live" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)|$(bo_run 'QUEUE_TURN_BATCH_MINUTES=90; echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; echo completed > "$bo_dir/runs-900"
eq "QUEUE_TURN_START_MINUTES sets the first minutes" "live" "$(bo_run 'QUEUE_TURN_START_MINUTES=20; echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; printf 'pulls/900 --jq\n' > "$bo_dir/fail.txt"
eq "a batch whose own record cannot be read is unread, never in its run" "unread" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; printf 'runs?branch=batch-900\n' > "$bo_dir/fail.txt"
eq "nor one whose runs cannot be read" "unread" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"

# Before the cut.
bo_reset
eq "no batch open: the batch goes on" "built|rc=0" "$(bo_run "$bo_cut; echo built" | tr '\n' '|' | sed 's/|$//')"
bo_reset; bo_live
bo_said=$(bo_run "$bo_cut; echo built")
eq "a batch in its run before the cut: nothing is built, and the drain is not ended by an error" "rc=0 0" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_line built "$bo_said")"
eq "it says the line the queue says for a batch in its run" "1" "$(bo_has 'A batch is in its full run (#900); nothing else is merged or batched until it lands, so it is never superseded.' "$bo_said")"
eq "and nothing is closed or written" "0" "$(bo_writes)"
bo_reset; bo_live; printf 'pulls?state=open\n' > "$bo_dir/fail.txt"
bo_said=$(bo_run "$bo_cut; echo built")
eq "a list of open batches that fails is not none open: nothing is built, and it says so" "rc=0 1 0" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_has 'could not be read just before this batch was built, and a failed read is never taken as none open' "$bo_said") $(bo_line built "$bo_said")"
bo_reset; bo_live; printf 'pulls/900 --jq\n' > "$bo_dir/fail.txt"
bo_said=$(bo_run "$bo_cut; echo built")
eq "one batch that cannot be read is said to be unread, not in its run" "1 0 0" "$(bo_has 'could not be read just before this batch was built (batch #900)' "$bo_said") $(bo_has 'full run' "$bo_said") $(bo_line built "$bo_said")"
bo_reset; printf '900\n' > "$bo_dir/open.txt"; echo $(( $(date +%s) - 3600 )) > "$bo_dir/created-900"
eq "a batch past its time does not hold the batch back" "built|rc=0" "$(bo_run "$bo_cut; echo built" | tr '\n' '|' | sed 's/|$//')"

# Before the opening: the batch has merged its members and said so. A stop tells the truth about each.
bo_reset; printf 'stage\tbuilding\n' > "$bo_dir/q/batch.state"; printf '40\n42\n' > "$bo_dir/q/batch.members"; printf 'building 2 2\n' > "$bo_dir/q/now"
bo_said=$(bo_run "carried=\"\$bo_two\"; $bo_cut; echo '#40 merged into the batch'; echo '#42 merged into the batch'; bo_live; $bo_opn; echo opened")
eq "a batch opened after the cut is seen before the opening: nothing opened, nothing closed" "rc=0 0 1" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_line opened "$bo_said") $(bo_has 'This batch is not opened (its branch is never pushed), and nothing is closed' "$bo_said")"
eq "each change it had merged is left for later, never merged" "2" "$(bo_has 'left for later: another batch opened while this one was being built; it is tried again once that one lands' "$bo_said")"
eq "so the round's account says the truth for each" "  #40 did not land: another batch opened while this one was being built; it is tried again once that one lands|  #42 did not land: another batch opened while this one was being built; it is tried again once that one lands" \
  "$( (. "$root/templates/scripts/ci/queue/passed.sh"; round_fates "40 42" "$bo_said") | tr '\n' '|' | sed 's/|$//')"
eq "each one's own check, cancelled for the batch, starts again" "2 2" "$(bo_has 'is started again' "$bo_said") $(bo_wc "actions/runs/7[0-9]*/rerun-failed-jobs" write.calls)"
eq "and the Queue tab's batch being built is cleared" "0 0 0" "$(wc -c < "$bo_dir/q/batch.state" | tr -d ' ') $(wc -c < "$bo_dir/q/batch.members" | tr -d ' ') $(wc -c < "$bo_dir/q/now" | tr -d ' ')"
bo_reset; printf 'stage\tbuilding\n' > "$bo_dir/q/batch.state"; printf 'pulls?state=open\n' > "$bo_dir/fail.txt"
bo_said=$(bo_run "carried=\"\$bo_two\"; $bo_opn; echo opened")
eq "a failed read before the opening opens nothing and clears the batch being built" "rc=0 0 2 0" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_line opened "$bo_said") $(bo_has 'left for later: the open batches could not be read just before this batch opened' "$bo_said") $(wc -c < "$bo_dir/q/batch.state" | tr -d ' ')"
bo_reset
bo_said=$(bo_run "carried=\"\$bo_two\"; $bo_opn; bo_live; for old in 900; do $bo_kn; echo \"closed #\$old\"; done")
eq "one opened after even the second look is never closed, and this batch opens nothing" "rc=0 1 0 2" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_has 'Batch #900 opened after this batch' "$bo_said") $(bo_has 'closed #900' "$bo_said") $(bo_has 'left for later' "$bo_said")"
bo_reset; printf '900\n' > "$bo_dir/open.txt"; echo completed > "$bo_dir/runs-900"
eq "a batch the second look read and found out of its run may still be superseded, as before" "rc=0 1" "$(bo_said=$(bo_run "$bo_opn; for old in 900; do $bo_kn; echo \"closed #\$old\"; done"); echo "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_has 'closed #900' "$bo_said")")"

# Inside a red batch's halving a stop is never a green half: no change is blamed for a half that tested nothing.
bo_reset; bo_live
eq "a stop inside a halving ends non-zero" "rc=4" "$(bo_run "QUEUE_HALVING=yes; $bo_cut; echo built" | tail -n 1)"
bo_said=$(bo_run ". \"\$bo_q/halve.sh\"; batch_failed_test() { :; }; batch_failed_why() { echo 'the beds test failed'; }; main_red_issue() { :; }
  batch_culprit() { :; }; batch_failed_all() { :; }; red_batch_main_cause() { :; }; serial_one() { :; }; halving_say() { echo said; }
  batch_suspect() { echo \"suspect \$1\" >> \"\$bo_dir/suspects\"; }; QUEUE_IN_DRAIN=1; QUEUE_NO_HALVING=''
  batch_half_run() { (QUEUE_HALVING=yes; prs=\$1; carried=''; $bo_cut; echo \"half \$1 tested\"); }
  batch_red batch-2026-12-04-000000 \"\$bo_two\" ''")
eq "a halving whose first half the gate stopped blames nobody: no note, no suspect, no change dropped" "0 0 0 0" \
  "$(bo_has 'half 40 tested' "$bo_said") $(bo_has '#42 dropped' "$bo_said") $( [ -f "$bo_dir/suspects" ] && wc -l < "$bo_dir/suspects" | tr -d ' ' || echo 0) $(bo_wc issues/42/comments write.calls)"

# A stop before the batch was cut carried nothing; it still names every change it was asked for (#3952).
bo_reset; bo_live
bo_said=$(bo_run "$bo_cut; echo built")
eq "a stop before the cut says each change it was asked for is left for later, and why" "1 1 0" "$(bo_has '#40 left for later: another batch opened while this one was being built' "$bo_said") $(bo_has '#42 left for later: another batch opened while this one was being built' "$bo_said") $(bo_line built "$bo_said")"
# A change that is a member of the batch behind the stop, or paused or held, is not started again.
bo_reset; printf -- '- #40 Water the beds\n' > "$bo_dir/body-900"
bo_said=$(bo_run "carried=\"\$bo_two\"; $bo_cut; bo_live; $bo_opn; echo opened")
eq "a member of the batch that caused the stop is not started again, the other one is" "1 1 1" "$(bo_has '#40: its own check is not started again; it belongs to batch #900' "$bo_said") $(bo_has '#42: its own check, cancelled for this batch, is started again' "$bo_said") $(bo_wc "actions/runs/7[0-9]*/rerun-failed-jobs" write.calls)"
bo_reset; printf 'queue:paused\n' > "$bo_dir/labels-42"
bo_said=$(bo_run "carried=\"\$bo_two\"; $bo_cut; bo_live; $bo_opn; echo opened")
eq "a change paused since is not started again" "1 1" "$(bo_has '#42: its own check is not started again while it is paused or held' "$bo_said") $(bo_wc "actions/runs/7[0-9]*/rerun-failed-jobs" write.calls)"
# One time limit (#3997): counted from the batch's run, and never past it for a batch with a job on a machine.
bo_ago() { echo $(( $(date +%s) - $1 )); }
bo_reset; bo_ago 7200 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bo_ago 600)" > "$bo_dir/runs-900"
eq "a batch opened two hours ago whose run began ten minutes ago is in its run: the limit counts from the run" "live" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; bo_ago 3600 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bo_ago 1900)" > "$bo_dir/runs-900"; printf 'completed\tsuccess\t\nin_progress\t\tmachine-1\n' > "$bo_dir/jobs-501"
eq "a batch thirty-one minutes into its run with a job on a machine is still in its run" "live" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; bo_ago 3600 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bo_ago 1900)" > "$bo_dir/runs-900"; printf 'queued\t\t\nqueued\t\t\n' > "$bo_dir/jobs-501"
eq "but one whose jobs have all waited for a machine that long is over" "over" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; bo_ago 3600 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bo_ago 1900)" > "$bo_dir/runs-900"; printf 'runs/501/jobs\n' > "$bo_dir/fail.txt"
eq "and one whose jobs cannot be read is unread, never over" "unread" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
eq "the rule, pure: a started job is never over; the run's age decides the limit" "live over live over" "$( (set -e; bo_src; echo $(turn_live_step 3600 in_progress 1800 180 yes 1900) $(turn_live_step 3600 in_progress 1800 180 '' 1900) $(turn_live_step 3600 in_progress 1800 180 '' 600) $(turn_live_step 3600 - 1800 180)) )"
# The settling in the drain, as merge-queue.sh's own lines run it, on a batch past its limit.
bo_settle=$(awk '/^    for bp in \$turn_batches; do$/ { f = 1 } f { print } f && /^    done$/ { exit }' "$root/templates/scripts/ci/merge-queue.sh")
eq "the drain's settling loop was found in the queue's own script" "yes" "$( [ -n "$bo_settle" ] && echo yes)"
bo_settle_run() { bo_run "round=1; members=''; settled=''; say() { echo \"$*\"; }; queue_note_post() { :; }; old_batch_land() { return 1; }; old_batch_refused() { echo no; }; turn_batches='900'; in_run=''; $bo_settle; echo \"settled=[\$settled] members=[\$members] in_run=[\$in_run]\""; }
bo_reset; bo_ago 7200 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bo_ago 7200)" > "$bo_dir/runs-900"; printf 'queued\t\t\n' > "$bo_dir/jobs-501"; printf -- '- #40 Water the beds\n' > "$bo_dir/body-900"
bo_said=$(bo_settle_run)
eq "a batch past its limit is settled out of the round: its stopped run is never started again nor the batch named for attention" "rc=0 1 0 0" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_has 'settled=[ 900]' "$bo_said") $(bo_has 'in_run=[ 900]' "$bo_said") $(bo_writes)"
bo_reset; bo_ago 7200 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bo_ago 600)" > "$bo_dir/runs-900"; printf -- '- #40 Water the beds\n' > "$bo_dir/body-900"
bo_said=$(bo_settle_run)
eq "one whose run began ten minutes ago is in its run, and holds its members" "1 1" "$(bo_has 'in_run=[ 900]' "$bo_said") $(bo_has 'members=[ 40 900]' "$bo_said")"
bo_reset; bo_ago 7200 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bo_ago 7200)" > "$bo_dir/runs-900"; printf 'pulls/900 --jq\n' > "$bo_dir/fail.txt"
bo_said=$(bo_settle_run)
eq "a read that fails is never a batch past its limit: nothing is settled out, nothing closed, the run ends 0" "rc=0 0 0" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_has 'settled=[ 900]' "$bo_said") $(bo_writes)"
# The queue run's own time up (#3997).
bo_reset; bo_ago 100 > "$bo_dir/created-900"; printf 'stage\ttesting\n' > "$bo_dir/q/batch.state"; printf '40\n42\n' > "$bo_dir/q/batch.members"
bo_said=$(bo_run "carried=\"\$bo_two\"; batch_pr=900; batch_sha=abc; bw_up=yes; batch_time_up_leave; echo went-on")
eq "a run whose time is up leaves its batch open with its checks going: nothing is closed, the run ends 0" "rc=0 0 0 1" "$(printf '%s\n' "$bo_said" | tail -n 1) $(bo_line went-on "$bo_said") $(bo_writes) $(bo_has "batch #900's checks are still going" "$bo_said")"
eq "it names each change as waiting, never failed, and clears the batch being built" "1 1 0" "$(bo_has '#40 waiting: its batch' "$bo_said") $(bo_has '#42 waiting: its batch' "$bo_said") $(wc -c < "$bo_dir/q/batch.state" | tr -d ' ')"
eq "inside a halving that is a stop, never a green half" "rc=4" "$(bo_run "carried=\"\$bo_two\"; batch_pr=900; batch_sha=abc; bw_up=yes; QUEUE_HALVING=yes; batch_time_up_leave; echo went-on" | tail -n 1)"
bo_reset; printf 'failed\n' > "$bo_dir/required"
eq "a batch whose required check failed is not left: the run goes on to close it" "went-on|rc=0" "$(bo_run "carried=\"\$bo_two\"; batch_pr=900; batch_sha=abc; bw_up=yes; batch_time_up_leave || true; echo went-on" | tr '\n' '|' | sed 's/|$//')"
bo_reset
eq "a wait that ended some other way is not a time-up" "went-on|rc=0" "$(bo_run "carried=\"\$bo_two\"; batch_pr=900; batch_sha=abc; bw_up=''; batch_time_up_leave || true; echo went-on" | tr '\n' '|' | sed 's/|$//')"
eq "the wait says the run's own time was up (3) and the batch step leaves it open" "2 2" "$(grep -c 'bw_up=yes' "$bo_q/rescue.sh" | tr -d ' ') $(cat "$bo_b" "$bo_q/batch-land.sh" | grep -c 'batch_time_up_leave')"
# A stop for a batch is no failed try.
eq "a change that only waited for a batch gains no try; one that did not land for its own reason does" "40	1	2" "$( (. "$root/templates/scripts/ci/queue/passed.sh"; tries_merge "$(printf '40\t1\t2\n')" "$(printf '40\tanother batch opened while this one was being built; it is tried again once that one lands\n41\tits batch'"'"'s checks were still running when this run'"'"'s time was up; the next run lands it when they pass\n')" 120; ) | awk -F'\t' '$1 == 40')"
eq "and a stop's words for a change never put it in tries at all" "0" "$( (. "$root/templates/scripts/ci/queue/passed.sh"; tries_merge '' "$(printf '41\tits batch'"'"'s checks were still running when this run'"'"'s time was up\n')" 60) | grep -c . || true)"
eq "a change whose own check failed gets its try" "41	1	1" "$( (. "$root/templates/scripts/ci/queue/passed.sh"; tries_merge '' "$(printf '41\ttests went red after merging it\n')" 60) )"
# A change's stopped check, the two cases still missed (#3997).
bo_reset; printf -- '- #40 Water the beds\n' > "$bo_dir/body-900"
bo_said=$(bo_run "carried=\"\$bo_two\"; $bo_cut; for old in 900; do $bo_kn; done; echo opened")
eq "a stop for a batch that opened since the last look names its members as its own, and starts neither again" "1 0" "$(bo_has '#40: its own check is not started again; it belongs to batch #900' "$bo_said") $(bo_wc "actions/runs/740/rerun-failed-jobs" write.calls)"
bo_reset; printf '\ttrue\n' > "$bo_dir/labels-42"
bo_said=$(bo_run "carried=\"\$bo_two\"; batch_open_rerun 42")
eq "a change held by a line in its description, not a label, is not started again" "1 0" "$(bo_has '#42: its own check is not started again while it is paused or held' "$bo_said") $(bo_wc "actions/runs/7[0-9]*/rerun-failed-jobs" write.calls)"
bo_reset; printf '900\n' > "$bo_dir/open.txt"; printf '' > "$bo_dir/body-900"
bo_said=$(bo_run "carried=\"\$bo_two\"; ob_seen=900; batch_open_rerun 40")
eq "a change that belonged to a batch already closed is started again at once" "1 1" "$(bo_has '#40: its own check, cancelled for this batch, is started again' "$bo_said") $(bo_wc "actions/runs/7[0-9]*/rerun-failed-jobs" write.calls)"
# A batch left open: every way it ends, through the queue's own lines (tests/batch-left-open.sh).
. "$root/tests/batch-left-open.sh"

# Where batch.sh looks: after main is fetched and before the branch is cut; before any batch is closed or the branch
# pushed; and each batch it would close was read by that look.
bo_at() { grep -n -F -- "$1" "$bo_b" | head -n 1 | cut -d: -f1; }
eq "batch.sh looks before the cut and before the opening, and closes only what it read" "1 1 1" "$(grep -c '^batch_open_gate cut || batch_open_end' "$bo_b") $(grep -c '^batch_open_gate open || batch_open_end' "$bo_b") $(grep -c '^  batch_open_known "\$old" || batch_open_end; if' "$bo_b")"
eq "the first look comes before the branch is cut, the second before the closing and the push" "yes yes" "$( [ "$(bo_at 'batch_open_gate cut')" -lt "$(bo_at 'checkout -q -B "$branch"')" ] && echo yes) $( [ "$(bo_at 'batch_open_gate open')" -lt "$(bo_at 'for old in ')" ] && [ "$(bo_at 'for old in ')" -lt "$(bo_at 'push -q -u origin')" ] && echo yes)"
eq "one rule for a batch in its run: the batch step reads the list and the rule from the batch-first wait, with no copy" "1 1 0 0" "$(grep -c '^  ob_seen=""; ob_stop=""; in_run=""; turn_open_batches' "$bo_q/open-batches.sh") $(grep -c 'turn_batch_live "\$bog_n"' "$bo_q/open-batches.sh") $(grep -c 'QUEUE_TURN_BATCH_MINUTES:-\|pulls?state=open' "$bo_q/open-batches.sh") $(grep -c 'batch_open_live' "$bo_q/open-batches.sh")"
eq "the plugin's copy and this project's are the same" "same" "$(cmp -s "$bo_b" "$root/../scripts/ci/queue/batch.sh" && cmp -s "$bo_q/open-batches.sh" "$root/../scripts/ci/queue/open-batches.sh" && echo same)"

# The queue's workflow runs main as it is when the run starts, and its first line says which, and the wait truthfully.
for bo_wf in "plugin's copy:$root/templates/.github/workflows/queue-drain.yml" "this project's copy:$root/../.github/workflows/queue-drain.yml"; do
  eq "the drain's checkout names the branch, not the commit it was asked for at (${bo_wf%%:*})" "1" "$(sed '/^  rehearse:/,$d' "${bo_wf#*:}" | grep -c "^          ref: \${{ github.event.repository.default_branch || github.ref_name }}$")"
done
cmp -s "$root/templates/.github/workflows/queue-drain.yml" "$root/../.github/workflows/queue-drain.yml" && bo_same=same || bo_same=differ
eq "and the two copies are the same" "same" "$bo_same"
mkdir -p "$bo_dir/bin"
awk '/name: Say which rules this run uses/ { f = 1 } f && /run: \|/ { r = 1; next } r { if ($0 ~ /^          /) { sub(/^          /, ""); print } else exit }' "$root/templates/.github/workflows/queue-drain.yml" \
  | sed 's/\${{ github.repository }}/garden\/rooftop/; s/\${{ github.run_id }}/1/' > "$bo_dir/step.sh"
printf '#!/bin/sh\n[ -z "$BO_GH_FAIL" ] || { echo "HTTP 502" >&2; exit 1; }\nprintf "%%s\\n" "$BO_GH_OUT"\n' > "$bo_dir/bin/gh"; chmod +x "$bo_dir/bin/gh"
bo_head=$(git rev-parse HEAD 2>/dev/null || true)
bo_step() { (PATH="$bo_dir/bin:$PATH"; ASKED_AT=${3:-$bo_head}; BO_GH_FAIL=$1; BO_GH_OUT=$2; export ASKED_AT BO_GH_FAIL BO_GH_OUT; sh -e "$bo_dir/step.sh") 2>/dev/null | tail -n 1; }
bo_ago=$(date -u -d "@$(( $(date +%s) - 300 ))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)
bo_ahead=$(date -u -d "@$(( $(date +%s) + 300 ))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)
eq "the first line names main's commit as a short hash, and the wait of this attempt" "This run uses the queue's rules from main at $(printf '%s' "$bo_head" | cut -c1-8); it waited 5 minute(s) to start." "$(bo_step '' "$bo_ago")"
eq "a start that cannot be read is said so, never a made-up wait of hours" "1 0" "$(bo_has 'how long it waited to start could not be read' "$(bo_step yes '')") $(bo_has 'minute(s)' "$(bo_step '' '')")"
eq "a runner clock behind never says a negative wait" "1" "$(bo_has 'it waited 0 minute(s) to start' "$(bo_step '' "$bo_ahead")")"
eq "when main moved while it waited, it says it uses main as it is now" "1" "$(bo_has 'Main moved while it waited (it was asked for at 0123abcd); it uses main as it is now.' "$(bo_step '' "$bo_ago" 0123abcd99)")"
rm -rf "$bo_dir"

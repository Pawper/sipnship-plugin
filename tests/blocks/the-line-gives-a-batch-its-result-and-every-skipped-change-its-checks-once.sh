section 'the line gives a batch its result and every skipped change its checks once'
# scripts/ci/queue/line-batch.sh and the give-back of scripts/ci/queue/line-lease.sh
# (spec 009, "The line for runners"). While SipNShip keeps the order of the
# checks, a batch's own run skips its checks and the line checks the batch
# ahead of every ordinary change: the queue waits for the line's result on the
# batch's head instead of reading the skipped run as a failed batch. When the
# switch goes off, no change is left without its checks, whichever way GitHub
# reads the switch in a run started again. A fake gh stands for GitHub
# (tests/line-lease-lib.sh); every queue line runs as the real line under sh -e.
. "$root/tests/line-lease-lib.sh"
ll_setup
. "$root/templates/scripts/ci/queue/rules-line.sh"
. "$root/templates/scripts/ci/queue/line-batch.sh"
lb_tab=$(printf '\t')
ll_past=$(date -u -d "@$(( $(date -u +%s) - 600 ))" +%Y-%m-%dT%H:%M:%SZ)

# No change left without its checks running: each queue run as the step makes
# it, until the lease is cleared, under both ways GitHub may read the switch
# in a run started again. Afterwards every stranded change either ran its
# checks in its own run or had them started by dispatch, and none twice.
ll_series() {
  rm -f "$ll_dir/gh/status-aaaa41" "$ll_dir/gh/status-bbbb42" "$ll_dir/vars/CI_LINE_GIVEN"; ll_keep_given=yes
  printf '501\tcompleted\t1\n' > "$ll_dir/gh/run-aaaa41"
  printf 'classify\tskipped\nchecks\tskipped\nCI passed\tfailure\n' > "$ll_dir/gh/jobs-501"
  ls_all=""; ls_until=$ll_past; ls_sw=on; ls_pass=0
  while [ "$ls_until" != none ] && [ "$ls_pass" -lt 4 ]; do
    ls_pass=$((ls_pass + 1))
    ls_all="$ls_all$(ll_run "$ls_sw" "$ls_until" | ll_first)"
    ls_sw=$(cat "$ll_dir/vars/CI_LINE" 2>/dev/null); ls_until=$(cat "$ll_dir/vars/CI_LINE_UNTIL" 2>/dev/null)
    # GitHub between queue runs: the run started again ends, as $1 has it; a dispatched run posts its first status.
    if grep -q "^rerun 501$" "$ll_dir/log"; then printf '501\tcompleted\t2\n' > "$ll_dir/gh/run-aaaa41"; printf 'classify\t%s\nchecks\t%s\n' "$1" "$1" > "$ll_dir/gh/jobs-501"; fi
    for ls_h in aaaa41 bbbb42; do ! grep -q "^dispatch [0-9]* $ls_h$" "$ll_dir/log" || printf '1\n' > "$ll_dir/gh/status-$ls_h"; done
  done
  ll_keep_given=""
  printf '%s|%s' "$ls_all" "$ls_until"
}
eq "a run started again that read the switch afresh runs its checks itself: nothing is started another way for it, and the lease is cleared once it has ended" "set CI_LINE off;rerun 501;dispatch 42 bbbb42;set CI_LINE_GIVEN $ll_past bbbb42;set CI_LINE_UNTIL none;|none" "$(ll_series success)"
eq "a run started again that read the switch as it was has its checks started by dispatch, once, and then the lease is cleared" "set CI_LINE off;rerun 501;dispatch 42 bbbb42;set CI_LINE_GIVEN $ll_past bbbb42;dispatch 41 aaaa41;set CI_LINE_GIVEN $ll_past bbbb42 aaaa41;set CI_LINE_UNTIL none;|none" "$(ll_series skipped)"
eq "the give-back's every case: started again, waited for, by dispatch, and nothing" "rerun wait wait wait dispatch none none none none" "$(line_give_back completed 1 "classify${lb_tab}skipped") $(line_give_back in_progress 1 "classify${lb_tab}skipped") $(line_give_back in_progress 2 "classify${lb_tab}") $(line_give_back in_progress 2 "checks${lb_tab}skipped") $(line_give_back completed 2 "checks${lb_tab}skipped" no) $(line_give_back completed 2 "checks${lb_tab}skipped" yes) $(line_give_back completed 2 "classify${lb_tab}success") $(line_give_back in_progress 2 "classify${lb_tab}success") $(line_give_back completed 1 "classify${lb_tab}success")"

eq "a run whose classify or checks job was skipped left its checks to the line" "yes yes no no" "$(line_left_jobs "classify${lb_tab}completed${lb_tab}skipped
CI passed${lb_tab}completed${lb_tab}failure") $(line_left_jobs "classify${lb_tab}completed${lb_tab}success
checks${lb_tab}completed${lb_tab}skipped") $(line_left_jobs "classify${lb_tab}completed${lb_tab}success
checks${lb_tab}completed${lb_tab}failure") $(line_left_jobs "")"
eq "the line's word from the newest status: green, red, still going (an error is sent again), or none yet" "green red pending pending none" "$(line_status_word success) $(line_status_word "failure${lb_tab}Failed: water schedule
success") $(line_status_word pending) $(line_status_word error) $(line_status_word "")"
eq "only a check that really failed reads red: every other failure the line writes is a refusal, so no change is blamed for it" "refused refused refused refused refused red red" "$(line_status_word "failure${lb_tab}Needs what a dispatched run cannot do yet: app screens. Nothing was run.") $(line_status_word "failure${lb_tab}Never ran: tests-web. Passed: core.") $(line_status_word "failure${lb_tab}Did not finish: tests-web. Passed: core.") $(line_status_word "failure${lb_tab}Could not be run in a run like this: screens. Passed: core.") $(line_status_word failure) $(line_status_word "failure${lb_tab}Failed: water schedule. Passed: core.") $(line_status_word "failure${lb_tab}Failed: water schedule. Never ran: tests-web. Passed: none.")"
eq "the switch's word: on while it is on or SipNShip holds a time, off with neither" "on on on off off" "$(line_switch_word on "") $(line_switch_word On none) $(line_switch_word off "$ll_past") $(line_switch_word off none) $(line_switch_word "" "")"

# lb_take CODE EVENT JOBS SWITCH [VAR=VALUE ...]: batch_line_take as the batch's
# wait calls it right after its run's wait (run 77), the run read as EVENT with
# JOBS and the switch live as SWITCH (empty: not set), under sh -e: "CODE LINE|LOG".
lb_take() {
  : > "$ll_dir/log"
  rm -f "$ll_dir/vars/CI_LINE" "$ll_dir/vars/CI_LINE_UNTIL"
  [ -z "$4" ] || printf '%s' "$4" > "$ll_dir/vars/CI_LINE"
  printf '%s\n%s\n' "$2" "$3" > "$ll_dir/gh/view-77"
  (
    export PATH="$ll_dir/bin:$PATH" LL_LOG="$ll_dir/log" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow QUEUE_LINE_POLL_SECONDS=1
    lb_code=$1; shift 4
    for kv in "$@"; do export "$kv"; done
    out=$(sh -e -c '. "$1"; say() { :; }; wait_minutes=${LB_WAIT:-30}; batch_sha=c50; run_id=77; bw_code=$2; batch_line_take; echo "$bw_code ${bw_line:-no}"' sh "$root/templates/scripts/ci/queue/line-batch.sh" "$lb_code" 2>&1)
    printf '%s|%s' "$out" "$(tr '\n' ';' < "$ll_dir/log")"
  )
}
lb_skipped="classify${lb_tab}completed${lb_tab}skipped
checks${lb_tab}completed${lb_tab}skipped
CI passed${lb_tab}completed${lb_tab}failure"
printf 'success\n' > "$ll_dir/gh/states-c50"
eq "a batch whose own run left its checks to the line takes the line's pass" "0 yes|view 77;statuses c50;" "$(lb_take 1 pull_request "$lb_skipped" on)"
printf 'failure\tFailed: water schedule. Passed: core.\npending\n' > "$ll_dir/gh/states-c50"
eq "and the line's failure, from its newest status" "1 yes|view 77;statuses c50;" "$(lb_take 1 pull_request "$lb_skipped" on)"
printf 'pending\n' > "$ll_dir/gh/states-c50"
eq "with no result in the queue's time the batch stays open, as a run still going does" "3 yes" "$(lb_take 1 pull_request "$lb_skipped" on LB_WAIT=0 | sed 's/|.*//')"
printf 'failure\tNeeds what a dispatched run cannot do yet: app screens. Nothing was run.\n' > "$ll_dir/gh/states-c50"
eq "a batch the line's run could not check stays open, and none of its changes is blamed" "3 yes|view 77;statuses c50;" "$(lb_take 1 pull_request "$lb_skipped" on)"
printf 'pending\n' > "$ll_dir/gh/states-c50"
eq "a batch whose checks were handed back to GitHub while it waited stays open at once, for the next run of the queue" "3 yes|view 77;statuses c50;" "$(lb_take 1 pull_request "$lb_skipped" off)"
printf 'success\n' > "$ll_dir/gh/states-c50"
eq "and takes the result its handed-back checks already gave" "0 yes|view 77;statuses c50;" "$(lb_take 1 pull_request "$lb_skipped" "")"
eq "a red run the queue started by dispatch (no queue App) is the batch's own red, with the switch off: no status is read" "1 no|view 77;" "$(lb_take 1 workflow_dispatch "$lb_skipped" "")"
eq "and with the switch on" "1 no|view 77;" "$(lb_take 1 workflow_dispatch "$lb_skipped" on)"
eq "with the switch off a red run is the batch's own red: nothing changes and only the run is read" "1 no|view 77;" "$(lb_take 1 pull_request "classify${lb_tab}completed${lb_tab}success
checks${lb_tab}completed${lb_tab}failure" "")"
printf 'pending\tWaiting for SipNShip'"'"'s line to check this change\n' > "$ll_dir/gh/states-c50"
eq "a green run whose sign-off handed over to the line takes the line's word, never its own pass: a waiting status holds the batch" "3 yes" "$(lb_take 0 pull_request "$lb_skipped" on LB_WAIT=0 | sed 's/|.*//')"
eq "a green run that really ran its checks is left green, and only the run is read" "0 no|view 77;" "$(lb_take 0 pull_request "classify${lb_tab}completed${lb_tab}success
checks${lb_tab}completed${lb_tab}success" on)"
eq "a run that ended any other way is left as it was, with nothing read" "3 no|" "$(lb_take 3 pull_request "$lb_skipped" on)"

# The real lines of the batch's wait (rescue.sh) and its re-run loop (batch-land.sh), under sh -e.
lb_rest() {
  sh -e -c '. "$1"; wait_required() { echo required; }; batch_proof_or_hold() { echo proof; }; bw_code=$2; bw_line=$3; batch_sha=c50; if batch_wait_rest; then echo green; else echo not; fi' sh "$root/templates/scripts/ci/queue/rescue.sh" "$1" "$2" 2>&1 | tr '\n' ' ' | sed 's/ $//'
}
eq "the line's pass is the batch's required check: it is not read again from the skipped run" "green" "$(lb_rest 0 yes)"
eq "without the line the required check and the proof are read as before" "required proof green" "$(lb_rest 0 "")"
eq "the line's failure is the batch's failure" "not" "$(lb_rest 1 yes)"
lb_loop=$(grep -F "never the line's red" "$root/templates/scripts/ci/queue/batch-land.sh")
eq "the batch's re-run loop has its line for the line's red" "1" "$(printf '%s\n' "$lb_loop" | grep -c .)"
lb_retry() {
  sh -e -c 'batch_rerun_wanted() { return 0; }; bc_roll=red; bw_line=$1; while :; do eval "$2"; echo "run again"; break; done; echo done' sh "$1" "$lb_loop" 2>&1 | tr '\n' ' ' | sed 's/ $//'
}
eq "a batch the line found red is never re-run by the queue: its own run would only skip its checks again" "done" "$(lb_retry yes)"
eq "a stopped run of the batch's own is re-run as before" "run again done" "$(lb_retry "")"
eq "the rescue loads it only from the queue's own folder" "1" "$(grep -c '^\[ -z "\${here:-}" \] || \[ ! -f "\$here/queue/line-batch.sh" \] || \. "\$here/queue/line-batch.sh"$' "$root/templates/scripts/ci/queue/rescue.sh")"
eq "the repository's copies are the template's" "same same same same" "$(for f in line-batch.sh rescue.sh batch.sh batch-land.sh; do if [ ! -f "$root/../scripts/ci/queue/$f" ] || cmp -s "$root/templates/scripts/ci/queue/$f" "$root/../scripts/ci/queue/$f"; then printf 'same '; fi; done | sed 's/ $//')"
mv "$ll_dir" "$ll_dir.done"

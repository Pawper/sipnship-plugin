# Sourced by tests/batch-open.sh, with its stub of GitHub and its helpers (bo_run, bo_reset, bo_has): a batch left open
# by a queue run whose time was up, and every way such a batch ends (#3997). Each case runs the queue's own lines
# (read from batch.sh and merge-queue.sh) or its own functions under set -e, with a GitHub that can fail. The sample
# project is Maya's rooftop-garden app: batch #900 carries #40 "Water the beds" and #42 "Shade the seedlings".
bl_ago() { echo $(( $(date +%s) - $1 )); }
bl_members() { printf -- '- #40 Water the beds\n- #42 Shade the seedlings\n' > "$bo_dir/body-900"; }

# batch.sh's own wait, first and after a stopped part is started again, from its first line to the end of its if.
bl_wait=$(awk '/^batch_cancel_tries=0$/ { f = 1 } f { print } f && /^fi$/ { exit }' "$bo_b")
eq "batch.sh's wait was found in the queue's own script" "yes" "$(printf '%s\n' "$bl_wait" | grep -q 'batch_try_again' && echo yes)"
# bl_wait_run CODES WHYS: the wait's lines, each wait_for_run answering the next of CODES (with w_why the next of WHYS,
# "-" for none); a stopped part is started again once. What follows the wait in batch.sh would close the batch.
bl_wait_run() {
  bo_run "bl_codes='$1'; bl_whys='$2'; . \"\$bo_q/rescue.sh\"; . \"\$bo_q/batch-land.sh\"
    wait_for_run() { bl_i=\$((\${bl_i:-0} + 1)); w_why=\$(printf '%s\n' \$bl_whys | sed -n \"\${bl_i}p\" | sed 's/^-\$//'); return \$(printf '%s\n' \$bl_codes | sed -n \"\${bl_i}p\"); }
    wait_required() { return 0; }; batch_proof_or_hold() { return 0; }; check_lines() { :; }; rest_rollup_named() { echo cancelled; }
    batch_rerun_wanted() { [ \"\${bl_i:-0}\" -lt 2 ]; }; latest_run() { printf '501\tin_progress\n'; }; sleep() { :; }
    batch_pr=900; branch=batch-900; batch_sha=abc; batch_ok=no; carried=\"\$bo_two\"
    eval \"\$bl_wait\"; echo went-on-to-close"
}
bo_reset; bl_said=$(bl_wait_run "1 3" "- -")
eq "a part stopped, started again, and the second wait's time is up: the batch is left open, nothing closed" "rc=0 0 0 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_has went-on-to-close "$bl_said") $(bo_wc 'state=closed' write.calls) $(bo_wc 'run rerun 501 --failed' write.calls)"
eq "and each change says it waits for its batch, never that it failed" "1 1" "$(bo_has "#40 waiting: its batch's checks were still running when this run's time was up" "$bl_said") $(bo_has "#42 waiting: its batch's checks were still running" "$bl_said")"
bo_reset; bl_said=$(bl_wait_run "3" "no-machine")
eq "a first wait that ended with no machine online says so, never that checks are running" "rc=0 1 0 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_has "batch #900 waits for a machine, and none is online" "$bl_said") $(bo_has 'still going' "$bl_said") $(bo_has "#40 waiting: its batch's checks were waiting for a machine, and none was online" "$bl_said")"
bo_reset; bl_said=$(bl_wait_run "3" "down")
eq "and one that ended while GitHub was not starting checks says that" "rc=0 1 0" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_has "batch #900 waits for GitHub, which is not starting checks just now" "$bl_said") $(bo_has 'still going' "$bl_said")"
bo_reset; bl_said=$(bl_wait_run "1 1" "- -")
eq "a second wait that ends red is not left open: the run goes on to close it" "rc=0 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_has went-on-to-close "$bl_said")"

# The real wait_for_run says why it gave up (w_why), and the batch's wait carries it to the words.
# bl_wfr DIAG RUN MINUTES: wait_for_run on a stub run whose diagnosis ends DIAG, listed as RUN, with no machine online.
bl_wfr() {
  echo 1000000 > "$bo_dir/clock"
  bo_run ". \"\$bo_q/runs.sh\"; . \"\$bo_q/rescue.sh\"; required_on() { echo pending; }
    date() { if [ \"\${1:-}\" = +%s ]; then bl_t=\$(( \$(cat \"\$bo_dir/clock\") + 400 )); echo \"\$bl_t\" > \"\$bo_dir/clock\"; echo \"\$bl_t\"; else command date \"\$@\"; fi; }
    rate_guard() { :; }; rate_stop() { :; }; sleep() { :; }; record_flaky() { :; }; online_runners() { echo 0; }
    latest_run() { printf '501\t$2\n'; }; diagnose() { return $1; }; wait_minutes=$3
    batch_pr=900; branch=batch-900-own; batch_sha=abc; carried=\"\$bo_two\"
    batch_first_wait || { echo \"why=\$bw_why up=\$bw_up\"; batch_time_up_leave; }"
}
bo_reset
eq "wait_for_run: no machine online for five minutes is told apart, outage too, and plain time is time" "why=no-machine up=yes|why=down up=yes|why=time up=yes" \
  "$(bl_wfr 2 queued 60 | grep '^why='; )|$(bl_wfr 3 in_progress 1 | grep '^why=')|$(bl_wfr 2 in_progress 1 | grep '^why=')"
eq "and the batch's words follow it" "1 1" "$(bl_wfr 2 queued 60 | grep -c 'waits for a machine, and none is online') $(bl_wfr 2 in_progress 1 | grep -c "batch #900's checks are still going")"

# A batch's time, by the one rule (turn_batch_live): a part on a machine now, never a part that finished long ago.
eq "on a machine: in progress, a runner named and not ended, or ended within the grace; never a part long finished" "yes yes yes - -" \
  "$( (set -e; bo_src; n=2000000; for j in "$(printf 'in_progress\t\t\t')" "$(printf 'queued\t\tgarden-1\t')" "$(printf 'completed\tsuccess\tgarden-1\t1999950\nqueued\t\t\t')" "$(printf 'completed\tsuccess\tgarden-1\t1998000\nqueued\t\t\t')" "$(printf 'completed\tskipped\t\t1999990')"; do x=$(turn_on_machine "$j" "$n" 180); printf '%s ' "${x:--}"; done; ) | sed 's/ $//')"
eq "the rule, pure: a part on a machine holds up to the ceiling, then the batch is over" "live over over" \
  "$( (set -e; bo_src; echo $(turn_live_step 4000 in_progress 1800 180 yes 3000 3600) $(turn_live_step 4000 in_progress 1800 180 yes 3700 3600) $(turn_live_step 4000 in_progress 1800 180 yes 3700)) )"
bo_reset; bl_ago 3600 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bl_ago 1860)" > "$bo_dir/runs-900"; printf 'completed\tsuccess\tgarden-1\t%s\nqueued\t\t\t\n' "$(bl_ago 1500)" > "$bo_dir/jobs-501"
eq "a batch thirty-one minutes into its run whose first part finished long ago and the rest wait for a machine is over" "over" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
printf 'completed\tsuccess\tgarden-1\t%s\nqueued\t\t\t\n' "$(bl_ago 60)" > "$bo_dir/jobs-501"
eq "one whose part finished a minute ago, the next not yet on a machine, is still in its run" "live" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; bl_ago 7200 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bl_ago 3700)" > "$bo_dir/runs-900"; printf 'in_progress\t\tgarden-1\t\n' > "$bo_dir/jobs-501"
eq "past its ceiling even a part on a machine holds nobody, and its jobs are not read" "over 0" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p) $(bo_wc '/jobs' gh.calls)"
eq "the ceiling as set" "live" "$(bo_run 'QUEUE_TURN_BATCH_CEILING_MINUTES=120; echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; : > "$bo_dir/runs-900"
eq "a batch ten minutes old with no run listed has none running, never the answer that asks to read again" "no-run" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"

# The drain's settling, as merge-queue.sh's own lines run it, with the real landing (old_batch_land).
bl_settle=$(awk '/^    for bp in \$turn_batches; do$/ { f = 1 } f { print } f && /^    done$/ { exit }' "$root/templates/scripts/ci/merge-queue.sh")
bl_settle_run() {
  bo_run "round=1; members=''; settled=''; in_run=''; turn_batches='900'; gh_err=\"\$bo_dir/gh.err\"; rules=''
    say() { echo \"\$*\"; }; queue_note_post() { printf '%s: %s\n' \"\$1\" \"\$2\" >> \"\$bo_dir/note.calls\"; }; prove_once_on() { echo no; }; fetch_base() { :; }; batch_proves() { return 0; }
    ci_dispatch() { echo dispatched >> \"\$bo_dir/write.calls\"; }; tidy_worktree() { :; }
    eval \"\${BL_PRE:-}\"; eval \"\$bl_settle\"; echo \"settled=[\$(echo \$settled)] members=[\$(echo \$members)] in_run=[\$(echo \$in_run)]\""
}
# The two the issue asks for, end to end.
bo_reset; bl_members; bl_ago 3600 > "$bo_dir/created-900"; printf 'in_progress\t%s\t501\n' "$(bl_ago 1860)" > "$bo_dir/runs-900"; printf 'completed\tsuccess\tgarden-1\t%s\nin_progress\t\tgarden-2\t\n' "$(bl_ago 1500)" > "$bo_dir/jobs-501"
bl_said=$(bl_settle_run)
eq "a batch thirty-one minutes into its run with a part on a machine goes through the settling and is still open" "rc=0 1 1 0" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_has 'in_run=[900]' "$bl_said") $(bo_has 'members=[40 42 900]' "$bl_said") $(bo_writes)"
bo_reset; bl_members; bl_said=$(bl_wait_run "3" "-")
eq "a run whose time is up leaves the batch open" "rc=0 0" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_writes)"
echo passed > "$bo_dir/required"; bl_said=$(bl_settle_run)
eq "and the next run lands it, without its checks starting again" "1 0 0 0 1" "$(bo_wc 'pulls/900/merge' write.calls) $(bo_wc 'rerun\|dispatched' write.calls) $(bo_wc 'state=closed' write.calls) $(bo_wc 'rerun-failed-jobs' write.calls) $(bo_has 'settled=[900 40 42]' "$bl_said")"
# A change paused, held or closed after the batch was cut never lands with it, in either run.
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'open false\tqueue:paused\tfalse\n' > "$bo_dir/state-42"
bl_said=$(bl_settle_run)
eq "a later run: a change paused since the batch was cut closes it, and nothing lands" "rc=0 0 1 1 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_wc 'pulls/900/merge' write.calls) $(bo_wc 'pulls/900 -f state=closed' write.calls) $(bo_has 'settled=[900] members=[]' "$bl_said") $(bo_has 'it was paused or held after the batch was put together' "$bl_said")"
bl_mo=$(grep '^wait_quiet_main batch; batch_members_open' "$bo_b")
bl_mo_run() { bo_run "wait_quiet_main() { :; }; batch_pr=900; carried=\"\$bo_two\"; $1 eval \"\$bl_mo\"; echo went-on-to-merge"; }
bo_reset; printf 'open false\tqueue:paused\tfalse\n' > "$bo_dir/state-42"; bl_said=$(bl_mo_run '')
eq "the run that built it: a change paused after the cut closes the batch before its merge" "rc=0 0 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_has went-on-to-merge "$bl_said") $(bo_wc 'pulls/900 -f state=closed' write.calls)"
eq "the paused change is left out in true words, the other is built into the next batch" "1 1" "$(bo_line '#42 left out: it was paused or held after the batch was put together; it joins no batch and lands only once it is let go' "$bl_said") $(bo_has '#40 left for later: the batch was closed before it could be merged' "$bl_said")"
bo_reset; printf 'open false\t\ttrue\n' > "$bo_dir/state-40"; bl_said=$(bl_mo_run '')
eq "a hold by a line in its description counts the same" "0 1 1" "$(bo_has went-on-to-merge "$bl_said") $(bo_has '#40 left out: it was paused or held' "$bl_said") $(bo_wc 'state=closed' write.calls)"
bo_reset; printf 'closed false\t\tfalse\n' > "$bo_dir/state-42"; bl_said=$(bl_mo_run '')
eq "and a change closed since" "0 1" "$(bo_has went-on-to-merge "$bl_said") $(bo_has '#42 left out: it was closed after the batch was put together' "$bl_said")"
# #4880: a batch closed because a member landed on its own is followed, in the same run, by a batch of the rest: the rest
# are named not tried, so the drain's next round gathers them, and the one that landed is not.
bo_reset; printf 'closed true\t\tfalse\n' > "$bo_dir/state-42"; : > "$bo_dir/q/untried"; bl_said=$(bl_mo_run '')
eq "a batch closed for a landed member leaves the rest untried, for the same run's next round" "40" "$(tr '\n' ' ' < "$bo_dir/q/untried" | sed 's/ $//')"
eq "and it says why the batch closed" "1" "$(bo_has '#42 left out: it landed on its own meanwhile' "$bl_said")"
bl_rows=$(printf '40\tx\n41\ty\n42\tz\n'); eq "the pure rule: all but the one that closed it, one a line" "40 41" "$(bo_run "batch_closed_untried '$bl_rows' 42" | sed '/^rc=/d' | tr '\n' ' ' | sed 's/ $//')"
bo_reset; printf 'open false\tqueue:paused\tfalse\n' > "$bo_dir/state-42"; bl_said=$(bl_mo_run 'QUEUE_HELD_OK=42;')
eq "a change let past its hold by hand, with a reason, still lands" "1 0" "$(bo_has went-on-to-merge "$bl_said") $(bo_writes)"
bo_reset; printf 'pulls/40 --jq\n' > "$bo_dir/fail.txt"; bl_said=$(bl_mo_run '')
eq "a read that fails closes nothing" "1 0" "$(bo_has went-on-to-merge "$bl_said") $(bo_writes)"
# A green batch GitHub cannot merge for a clash is closed with the reason, never left to end every drain.
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nHTTP 405: Pull Request is not mergeable\n' > "$bo_dir/wfail.txt"
bl_said=$(bl_settle_run)
eq "a merge refused for a clash closes the batch with GitHub's reason and lets its changes go" "rc=0 1 1 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_wc 'pulls/900 -f state=closed' write.calls) $(bo_has 'settled=[900] members=[]' "$bl_said") $(bo_has 'which GitHub could not merge (HTTP 405: Pull Request is not mergeable)' "$bl_said")"
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nHTTP 409: Merge conflict\n' > "$bo_dir/wfail.txt"
bl_said=$(bl_settle_run)
eq "and so is one GitHub calls a conflict" "1" "$(bo_wc 'pulls/900 -f state=closed' write.calls)"
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nHTTP 403: API rate limit exceeded\n' > "$bo_dir/wfail.txt"
bl_said=$(bl_settle_run)
eq "a refusal for the hour's limit closes nothing and is tried next round" "0 1" "$(bo_wc 'state=closed' write.calls) $(bo_has 'members=[40 42 900]' "$bl_said")"
# Any other refusal may pass: a green batch and its whole run are never thrown away for one.
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nerror connecting to api.github.com\n' > "$bo_dir/wfail.txt"
bl_said=$(bl_settle_run)
eq "a green batch refused once for a dropped connection is still open, its changes waiting for it" "rc=0 0 1 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_wc 'state=closed' write.calls) $(bo_has 'members=[40 42 900]' "$bl_said") $(bo_has "batch #900's checks passed, but it did not merge just now: error connecting to api.github.com; it stays open" "$bl_said")"
: > "$bo_dir/wfail.txt"; bl_said=$(bl_settle_run)
eq "and the next round lands it, without its checks starting again" "2 0 0 1" "$(bo_wc 'pulls/900/merge' write.calls) $(bo_wc 'state=closed' write.calls) $(bo_wc 'rerun\|dispatched' write.calls) $(bo_has 'settled=[900 40 42]' "$bl_said")"
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nHTTP 405: Base branch was modified. Review and try the merge again.\n' > "$bo_dir/wfail.txt"
bl_said=$(bl_settle_run)
eq "a base branch that moved is no clash either" "0 1" "$(bo_wc 'state=closed' write.calls) $(bo_has 'members=[40 42 900]' "$bl_said")"
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nHTTP 403: Resource not accessible by integration\n' > "$bo_dir/wfail.txt"
bl_said=$(bl_settle_run; bl_settle_run; bl_settle_run; bl_settle_run)
eq "a lasting refusal that is no clash is tried each round, never closed, and said plainly from the third, on the batch once" "0 4 1 1 1" \
  "$(bo_wc 'state=closed' write.calls) $(bo_wc 'pulls/900/merge' write.calls) $(bo_has 'GitHub has refused to merge batch #900 3 times, though its checks passed (HTTP 403: Resource not accessible by integration); it stays open' "$bl_said") $(bo_has 'GitHub has refused to merge batch #900 4 times' "$bl_said") $(bo_wc '^900: GitHub has refused to merge this batch three times, though its checks passed' note.calls)"
eq "and the first two tries say only that it did not merge just now" "2" "$(bo_has 'it did not merge just now: HTTP 403' "$bl_said")"
# A passed batch refused for an errored required status is set aside on the second refusal, never waited on for ever (#5948).
bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nHTTP 405: Required status check "CI passed" is errored.\n' > "$bo_dir/wfail.txt"
bl_said=$(bl_settle_run; bl_settle_run)
eq "an errored required status refused twice sets the batch aside, tells its members, and lets them go" "1 2 1 1" \
  "$(bo_wc 'pulls/900 -f state=closed' write.calls) $(bo_wc 'pulls/900/merge' write.calls) $(bo_has 'set aside batch #900' "$bl_said") $(bo_has 'settled=[900] members=[]' "$bl_said")"
# The count is GitHub's, not one machine's folder: two refusals seen from two fresh folders still set the batch aside (#5948).
rm -f "$bo_dir/mergeno.refs"; bo_reset; bl_members; echo passed > "$bo_dir/required"; printf 'pulls/900/merge\nHTTP 405: Required status check "CI passed" is errored.\n' > "$bo_dir/wfail.txt"
bl_said=$(BL_PRE='flaky_dir=$bo_dir/fresh1; mkdir -p $flaky_dir' bl_settle_run; BL_PRE='flaky_dir=$bo_dir/fresh2; mkdir -p $flaky_dir' bl_settle_run)
eq "an errored required status refused once on one machine and once on another sets the batch aside" "1 1 1" \
  "$(bo_wc 'pulls/900 -f state=closed' write.calls) $(bo_has 'set aside batch #900' "$bl_said") $(bo_wc 'git/refs' write.calls | sed 's/^2$/1/')"
# A batch whose runs ended some minutes ago with its sign-off never reported is closed with a note; one whose run ended
# moments ago is left for the next look, since its sign-off may be only late to show; a read that fails closes nothing.
bo_reset; bl_members; bl_ago 7200 > "$bo_dir/created-900"; printf 'completed\t%s\t501\t%s\n' "$(bl_ago 2400)" "$(bl_ago 600)" > "$bo_dir/runs-900"
bl_said=$(bl_settle_run)
eq "runs ended ten minutes ago, no sign-off ever reported: closed, its changes go free" "rc=0 1 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_wc 'pulls/900 -f state=closed' write.calls) $(bo_has 'settled=[900] members=[]' "$bl_said")"
bo_reset; bl_members; bl_ago 7200 > "$bo_dir/created-900"; printf 'completed\t%s\t501\t%s\n' "$(bl_ago 2400)" "$(bl_ago 10)" > "$bo_dir/runs-900"
bl_said=$(bl_settle_run)
eq "a run that ended ten seconds ago with no sign-off listed is left for the next look, closing nothing" "rc=0 0 1 0" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_writes) $(bo_has 'in_run=[900]' "$bl_said") $(bo_wc 'check-runs' gh.calls)"
eq "and the batch counts as in its run meanwhile, so no other check starts in its place" "live" "$(bo_run 'echo $(turn_batch_live 900)' | sed -n 1p)"
bo_reset; bl_members; bl_ago 7200 > "$bo_dir/created-900"; printf 'completed\t%s\t501\t%s\n' "$(bl_ago 2400)" "$(bl_ago 600)" > "$bo_dir/runs-900"; printf 'check-runs\n' > "$bo_dir/fail.txt"
bl_said=$(bl_settle_run)
eq "and when its checks cannot be read it waits, closing nothing" "rc=0 0 1" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_writes) $(bo_has 'in_run=[900]' "$bl_said")"

# A stop for a batch is no failed try, in each of its words.
eq "no try for a change that waited for a batch being tested, or for its batch's checks waiting for a machine" "" \
  "$( (. "$root/templates/scripts/ci/queue/passed.sh"; tries_merge '' "$(printf "40\tanother batch is being tested or could not be read, and two are never tested at once; this lands as a batch of its own after it\n42\tits batch's checks were waiting for a machine, and none was online when this run's time was up\n")" 60) )"

# A batch is never held for a read (#4080): a design inside it is asked about on its own change.
bo_reset; printf '900:true\n71:false\n' > "$bo_dir/open.txt"
bl_said=$(bo_run '. "$bo_q/held.sh"; here="$bo_dir/none"; pr_approval_state() { echo new; }; settle_held() { :; }; queue_note_post() { gh_write api -X POST "repos/{owner}/{repo}/issues/$1/comments"; }; say() { echo "$*"; }; hold_designs')
eq "the queue holds the design on its own change, and never the batch" "rc=0 1 0" "$(printf '%s\n' "$bl_said" | tail -n 1) $(bo_wc 'issues/71/labels' write.calls) $(bo_wc 'issues/900' write.calls)"

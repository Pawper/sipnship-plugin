# A run's own status reads "queued" both while a machine works through the
# line and while GitHub has simply never handed the run over. The second is
# not a run in flight: a drain whose one job sat queued for twenty hours
# held every landing for a day, while the queue's log said only "a run on
# main is in flight". How busy the machines are cannot tell the two apart —
# in the report they were busy with the very change that wanted to land —
# so the run's own jobs are asked (#2772).
section 'a run that never started is not a run in flight (#2772)'
nq_sh="$root/templates/scripts/ci/queue/quiet-main.sh"
nq_runs_sh="$root/templates/scripts/ci/queue/runs.sh"
nq_now=1793430000
nq_runs=$(printf '901\tmain\tqueued\tschedule\t%s\tQueue drain\n902\tmain\tin_progress\tpush\t%s\tCI\n' $((nq_now - 72000)) $((nq_now - 300)))
eq "a drain queued for twenty hours is a run to look into" "901|schedule|Queue drain|1200" "$(. "$nq_sh"; queued_past "$nq_runs" "$nq_now" | tr '\t' '|')"
eq "a run queued five minutes is not" "" "$(. "$nq_sh"; queued_past "$(printf '903\tmain\tqueued\tpush\t%s\tCI\n' $((nq_now - 300)))" "$nq_now")"
eq "the threshold is the ten minutes the brief and the audit already name" "904|push|CI|11" "$(. "$nq_sh"; queued_past "$(printf '904\tmain\tqueued\tpush\t%s\tCI\n' $((nq_now - 660)))" "$nq_now" | tr '\t' '|')"
eq "a run on a machine is not waiting for one, however long it has run" "" "$(. "$nq_sh"; queued_past "$(printf '905\tmain\tin_progress\tpush\t%s\tCI\n' $((nq_now - 72000)))" "$nq_now")"
eq "the longest wait comes first" "901 906" "$(. "$nq_sh"; queued_past "$(printf '906\tmain\tqueued\tpush\t%s\tCI\n%s' $((nq_now - 1200)) "$nq_runs")" "$nq_now" | cut -f1 | paste -sd ' ' -)"
eq "nothing has started while every job still sits queued" "no" "$(. "$nq_sh"; jobs_started "$(printf 'checks\tqueued\t\ntests (core)\tqueued\t\n')")"
eq "a job on a machine means the run is working" "yes" "$(. "$nq_sh"; jobs_started "$(printf 'checks\tqueued\t\ntests (core)\tin_progress\t1793429000\n')")"
eq "a job that already finished counts as started" "yes" "$(. "$nq_sh"; jobs_started "$(printf 'checks\tcompleted\t1793428000\n')")"
eq "jobs nobody could read start nothing by guess" "no" "$(. "$nq_sh"; jobs_started '')"
eq "a drain on its timer is the queue's own run to cancel" "yes" "$(. "$nq_sh"; queue_own_run schedule 'Queue drain')"
eq "so is one a person woke" "yes" "$(. "$nq_sh"; queue_own_run workflow_dispatch 'Queue wake')"
eq "a push run of the checks is never the queue's to cancel" "no" "$(. "$nq_sh"; queue_own_run push CI)"
eq "nor is another workflow on a timer" "no" "$(. "$nq_sh"; queue_own_run schedule Audit)"
nq_held=$(printf '901\tmain\tqueued\tpush\t%s\tCI\n' $((nq_now - 72000)))
eq "the run GitHub never started would hold the merge while the machines are busy" "yes" "$(. "$root/templates/scripts/ci/run-lib.sh"; main_in_flight "$nq_held" "$nq_now" no)"
eq "left out, it holds nothing" "no" "$(. "$root/templates/scripts/ci/run-lib.sh"; . "$nq_sh"; main_in_flight "$(runs_without "$nq_held" 901)" "$nq_now" no)"
eq "the run that is working stays in" "902" "$(. "$nq_sh"; runs_without "$nq_runs" 901 | cut -f1)"
eq "no id, nothing dropped" "2" "$(. "$nq_sh"; runs_without "$nq_runs" '' | grep -c .)"
# Two functions of one name in one file left the queue's own reading of the
# machines dead: the drain's wait asked for yes or no and was handed a count.
eq "the queue has one name for each reading of the machines" "1 1" "$(grep -c '^idle_runners()' "$nq_runs_sh") $(grep -c '^idle_runner_count()' "$nq_runs_sh")"
eq "the wait on main reads yes or no" "1" "$(sed -n '/^wait_quiet_main()/,/^}/p' "$nq_sh" | grep -c 'q_idle=$(idle_runners)')"
eq "a run's diagnosis counts the idle machines" "1" "$(sed -n '/^diagnose()/,/^}/p' "$nq_runs_sh" | grep -c 'idle_runner_count')"
# What a builder reads, in their own words.
eq "the builder reads why a drain never started, and that it was cancelled" "A drain has waited for a machine since 12:23 AM; your machines are online, so GitHub has not handed it over. Cancelled and started again." "$(. "$nq_sh"; stale_queued_said 'A drain' '12:23 AM' 3 cancelled)"
eq "with no machine online the line says that instead" "A drain has waited for a machine since 12:23 AM; no machine of yours is online to take it." "$(. "$nq_sh"; stale_queued_said 'A drain' '12:23 AM' 0)"
eq "a run that is not the queue's own is named, never cancelled" "A run has waited for a machine since 7:00 AM; your machines are online, so GitHub has not handed it over." "$(. "$nq_sh"; stale_queued_said "$(run_kind CI)" '7:00 AM' 2 seen)"
eq "machines nobody could read are not spoken for" "A drain has waited for a machine since 12:23 AM." "$(. "$nq_sh"; stale_queued_said 'A drain' '12:23 AM' unknown)"
eq "nothing waited, nothing said" "" "$(. "$nq_sh"; stale_queued_said 'A drain' '' 3)"
eq "a drain is named a drain, anything else a run" "A drain|A drain|A run" "$(. "$nq_sh"; printf '%s|%s|%s\n' "$(run_kind 'Queue drain')" "$(run_kind 'Queue wake')" "$(run_kind CI)")"
eq "the time a wait began reads as a clock, with no leading zero" "7:00 AM" "$(. "$nq_sh"; TZ=UTC; export TZ; clock_at "$nq_now")"
# Counted as their own thing, so a machine that keeps losing its connection
# to GitHub reads as a pattern rather than as clutter.
nq_rows=$(printf '1762800000\t2026-11-11 00:40\t801\tQueue drain\t1200\tcancelled\n1793430000\t2026-10-31 07:00\t901\tCI\t60\tseen\n')
eq "the runs GitHub never handed over are counted, with how many and since when" "2 runs have waited for a machine and never started since 2026-11-11, 1 cancelled and started again." "$(. "$nq_sh"; stale_queued_tally "$nq_rows")"
eq "one alone reads as one" "1 run has waited for a machine and never started since 2026-10-31, none cancelled and started again." "$(. "$nq_sh"; stale_queued_tally "$(printf '1793430000\t2026-10-31 07:00\t901\tCI\t60\tseen\n')")"
eq "none, nothing counted" "" "$(. "$nq_sh"; stale_queued_tally '')"
nq_file=$SUITE_TMP_ROOT/stale-runs-2772.tsv
(. "$nq_sh"; stale_queued_append "$nq_file" "$nq_now" 901 'Queue drain' 1200 cancelled; stale_queued_append "$nq_file" "$nq_now" 902 CI 61 seen)
eq "each one is kept as a row, newest last" "901 902" "$(cut -f3 "$nq_file" | paste -sd ' ' -)"
eq "and a row from over a month before is dropped on the next write" "901" "$(. "$nq_sh"; printf '%s\t%s\t%s\t%s\t%s\t%s\n' $((nq_now - 40 * 86400)) 'old' 700 CI 90 seen > "$nq_file"; stale_queued_append "$nq_file" "$nq_now" 901 'Queue drain' 1200 cancelled; cut -f3 "$nq_file" | paste -sd ' ' -)"
# The drain itself: it reads each run's workflow, says what it found, cancels
# its own and carries on, and never cancels a run with a job on a machine.
eq "the drain reads each run's workflow, to tell its own from a builder's" "1" "$(sed -n '/^wait_quiet_main()/,/^}/p' "$nq_sh" | grep -c 'workflowName')"
eq "a run is only ever judged by its jobs" "1" "$(sed -n '/^run_never_started()/,/^}/p' "$nq_sh" | grep -c 'jobs_started')"
eq "jobs that could not be read judge nothing" "1" "$(sed -n '/^run_never_started()/,/^}/p' "$nq_sh" | grep -c '\[ -n "\$rn" \] || return 0')"
eq "only the queue's own run is cancelled, and the drain carries on" "1 1" "$(sed -n '/^unstarted_pass()/,/^}/p' "$nq_sh" | grep -c 'queue_own_run "\$up_ev" "\$up_wf"') $(sed -n '/^unstarted_pass()/,/^}/p' "$nq_sh" | grep -c 'run cancel "\$up_id"')"
eq "each one is said in the log and counted" "1 1 1" "$(sed -n '/^unstarted_pass()/,/^}/p' "$nq_sh" | grep -c 'stale_queued_said') $(sed -n '/^unstarted_pass()/,/^}/p' "$nq_sh" | grep -c 'stale_queued_append') $(sed -n '/^unstarted_pass()/,/^}/p' "$nq_sh" | grep -c 'stale_queued_tally')"
eq "the lines go to the log, never to the caller reading the ids" "1 1" "$(sed -n '/^wait_quiet_main()/,/^}/p' "$nq_sh" | grep -c 'unstarted_pass "\$runs" "\$q_now" "\$q_judged"; q_judged=\$unstarted_judged') $(sed -n '/^wait_quiet_main()/,/^}/p' "$nq_sh" | grep -c 'runs_without "\$runs" "\$q_judged"')"
eq "a run already judged has its jobs read once, not every half minute" "1 1" "$(sed -n '/^never_started()/,/^}/p' "$nq_sh" | grep -c 'case "\$ns_skip" in') $(sed -n '/^unstarted_pass()/,/^}/p' "$nq_sh" | grep -c 'never_started "\$1" "\$2" "\$unstarted_judged"')"
# The count leaves the machine in the queue's own published state, so the
# Queue tab's band and the notifications say it, not only the log.
eq "the count rides the published state: how many, started again, first, latest, latest not started again" '{"neverStarted":{"count":2,"cancelled":1,"since":"2025-11-10T18:40:00Z","last":"2026-10-31T07:00:00Z","lastStuck":"2026-10-31T07:00:00Z"},"version":1}' "$(. "$nq_sh"; stale_queued_json_add '{"version":1}' "$nq_rows")"
eq "every one started again leaves nothing stuck" '"lastStuck":null' "$(. "$nq_sh"; stale_queued_json_add '{"version":1}' "$(printf '1762800000\tx\t801\tQueue drain\t1200\tcancelled\n')" | grep -o '"lastStuck":null')"
eq "none, the state carries no such field" '{"version":1}' "$(. "$nq_sh"; stale_queued_json_add '{"version":1}' '')"
eq "the published state reads the queue's own record" "1 1" "$(grep -c 'queue/quiet-main.sh"' "$root/templates/scripts/ci/publish-state.sh") $(grep -c 'stale_queued_json_add "\$json" "\$(cat "\${QUEUE_STALE_RUNS:-\$flaky_dir/stale-runs.tsv}"' "$root/templates/scripts/ci/publish-state.sh")"
# For every builder: the shipped copy and this project's own, the same file,
# and the plugin owns it, so a project's sync brings it along.
eq "the project's own copy is the one that ships" "" "$(diff "$nq_sh" "$root/../scripts/ci/queue/quiet-main.sh" 2>/dev/null || echo differs)$(diff "$nq_runs_sh" "$root/../scripts/ci/queue/runs.sh" 2>/dev/null || echo differs)"
eq "the plugin owns the file and the queue sources it" "1 1" "$(grep -cx 'scripts/ci/queue/quiet-main.sh' "$root/templates/OWNED.txt") $(grep -c 'queue/quiet-main.sh"' "$root/templates/scripts/ci/merge-queue.sh")"
block_end
eq "the published state names the runs GitHub lists as stopped, each with its attempt (#5345)" '{"endedRuns":["700:1","701:2"],"version":1}' "$(. "$nq_sh"; gh() { printf '700:1\n701:2\n'; }; ended_runs_json_add '{"version":1}')"
eq "none stopped, or a list that cannot be read, adds no field" '{"version":1} {"version":1}' "$(. "$nq_sh"; gh() { :; }; ended_runs_json_add '{"version":1}') $(. "$nq_sh"; gh() { return 1; }; ended_runs_json_add '{"version":1}')"

section 'the line lease gives the checks back to github'
# scripts/ci/queue/rules-line.sh and scripts/ci/queue/line-lease.sh: when
# SipNShip's hold on the order of a repository's checks runs out, the queue's
# own run turns the switch off and gives every change the switch left without
# its checks its own run once more. A fake gh stands for GitHub
# (tests/line-lease-lib.sh): the variables live as files, every write and
# re-run is logged.
. "$root/tests/line-lease-lib.sh"
ll_setup
. "$root/templates/scripts/ci/queue/rules-line.sh"
ll_now=$(date -u +%s)
ll_past=$(date -u -d "@$((ll_now - 600))" +%Y-%m-%dT%H:%M:%SZ)
ll_future=$(date -u -d "@$((ll_now + 600))" +%Y-%m-%dT%H:%M:%SZ)

eq "a lease at or before now has run out" "yes" "$(line_lease_lapsed "$ll_past" "$ll_now")"
eq "a lease after now holds" "no" "$(line_lease_lapsed "$ll_future" "$ll_now")"
eq "a lease that is present but cannot be read counts as run out, never as kept for ever" "yes" "$(line_lease_lapsed "when the beds are watered" "$ll_now")"
eq "a lease of digits alone is no date and time, so it counts as run out" "yes" "$(line_lease_lapsed 2359 "$ll_now")"
eq "no lease is left alone (a switch set by hand)" "leave" "$(line_lease_lapsed "" "$ll_now")"
eq "a cleared lease, the word none, is left alone" "leave" "$(line_lease_lapsed none "$ll_now")"
ll_tab=$(printf '\t')
eq "a first run whose classify was skipped is stranded" "yes" "$(line_run_stranded completed 1 "classify${ll_tab}skipped
tests${ll_tab}skipped")"
eq "a first run whose checks were skipped is stranded" "yes" "$(line_run_stranded completed 1 "classify${ll_tab}success
checks${ll_tab}skipped")"
eq "a run that is run again already is never run a third time" "no" "$(line_run_stranded completed 2 "classify${ll_tab}skipped")"
eq "a run still going is left to finish" "no" "$(line_run_stranded in_progress 1 "classify${ll_tab}skipped")"
eq "a run whose checks ran is not stranded" "no" "$(line_run_stranded completed 1 "classify${ll_tab}success
checks${ll_tab}failure")"
eq "a first run still going with its checks skipped is waited for" "yes" "$(line_run_unended in_progress 1 "classify${ll_tab}skipped")"
eq "an ended run, a run again, or one whose checks run is not waited for" "no no no" "$(line_run_unended completed 1 "classify${ll_tab}skipped") $(line_run_unended queued 2 "classify${ll_tab}skipped") $(line_run_unended queued 1 "classify${ll_tab}success")"

ll_probe='set CI_LINE_PROBE [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9:]*Z;'
ll_out=$(ll_run on "$ll_future" "CI_LINE_UNTIL_SNAPSHOT=$ll_past")
eq "a lease renewed after the run started is read live and left alone: the switch and the lease are not written" "0 $ll_future" "$(printf '%s' "$ll_out" | ll_first | grep -c 'CI_LINE \|CI_LINE_UNTIL') $(cat "$ll_dir/vars/CI_LINE_UNTIL")"
eq "it says how long SipNShip keeps the order" "1" "$(printf '%s' "$ll_out" | grep -c 'SipNShip keeps the order of your checks until')"
eq "while the switch is on, one write to a throwaway variable shows the queue may turn it off, and nothing else is written" "1" "$(printf '%s' "$ll_out" | ll_first | grep -cx "$ll_probe")"
eq "it says so in plain words" "1" "$(printf '%s' "$ll_out" | grep -c '^The queue can hand the order of your checks back to GitHub on its own when it must.$')"
ll_out=$(ll_run on "$ll_future" LL_WRITE_FAIL=1)
eq "a queue that may not write the variables says so once, plainly, naming who acts" "1 1" "$(printf '%s' "$ll_out" | grep -c '::warning') $(printf '%s' "$ll_out" | grep -c "::warning.*::.*The project's owner can fix this: give the queue's own sign-in leave to change this project's variables.$")"
eq "GitHub's own refusal goes to the log, never into the warning" "0 1" "$(printf '%s' "$ll_out" | grep '::warning' | grep -c 'HTTP') $(printf '%s' "$ll_out" | grep -c '^Why the queue could not show it: HTTP 403')"
ll_out=$(ll_run on "$ll_past")
eq "a lease run out turns the switch off, starts the stranded first run again, starts by dispatch the checks of one whose run started again skipped them again, and keeps the lease until the run started again has ended" "set CI_LINE off;rerun 501;dispatch 42 bbbb42;set CI_LINE_GIVEN $ll_past bbbb42;|$ll_past" "${ll_out%%|*}|$(cat "$ll_dir/vars/CI_LINE_UNTIL")"
eq "the switch's own write off is the proof it may: no throwaway write besides" "0" "$(printf '%s' "$ll_out" | ll_first | grep -c CI_LINE_PROBE)"
eq "it says so in plain words" "1 1 1" "$(printf '%s' "$ll_out" | grep -c "hold on the order of your checks ran out at") $(printf '%s' "$ll_out" | grep -c '^1 change had its own checks started again.$') $(printf '%s' "$ll_out" | grep -c "^1 change's run started again still skipped its checks, so they were started another way.$")"
eq "a lease that cannot be read turns the switch off the same way" "set CI_LINE off;rerun 501;dispatch 42 bbbb42;set CI_LINE_GIVEN after_the_tomatoes bbbb42;" "$(ll_run on "after the tomatoes" | ll_first)"
eq "the switch off with the lease still a time is left to SipNShip, which is turning it off or on this minute, and nothing is written, not even the throwaway" "" "$(ll_run off "$ll_future" | ll_first)"
# A head sent by dispatch says nothing until a machine takes it; a later run under the same hold, kept by another
# change still running without its checks, never sends it again (a second send would cancel the first).
printf '501\tin_progress\t1\n' > "$ll_dir/gh/run-aaaa41"
ll_keep_given=yes
eq "a change sent by dispatch is marked for this hold while another change keeps the hold" "set CI_LINE off;dispatch 42 bbbb42;set CI_LINE_GIVEN $ll_past bbbb42;" "$(ll_run on "$ll_past" | ll_first)"
eq "the next run under the same hold sends it nothing more while it waits for a machine" "" "$(ll_run off "$ll_past" | ll_first)"
eq "under another hold the mark is nothing" "dispatch 42 bbbb42;set CI_LINE_GIVEN after_the_tomatoes bbbb42;" "$(ll_run off "after the tomatoes" | ll_first)"
ll_keep_given=""
eq "the mark's heads, for its own hold only, and each head once" "bbbb42 aaaa41|$ll_past bbbb42 aaaa41|x bbbb42" "$(line_given_heads "$ll_past bbbb42 aaaa41" "$ll_past" | tr '\n' ' ' | sed 's/ $//')|$(line_given_mark "$ll_past bbbb42" "$ll_past" aaaa41 bbbb42)|$(line_given_mark "$ll_past aaaa41" x bbbb42)"
printf '501\tcompleted\t1\n' > "$ll_dir/gh/run-aaaa41"
printf '1\n' > "$ll_dir/gh/status-bbbb42"
eq "the switch off with the lease run out goes straight to giving the checks back; a head started another way already is never started twice" "rerun 501;" "$(ll_run off "$ll_past" | ll_first)"
eq "a renewal while the changes are read keeps SipNShip's hold: the lease is never cleared under it" "set CI_LINE off;renewed by SipNShip;rerun 501;" "$(ll_run on "$ll_past" LL_RENEW=1 "LL_RENEWED=$ll_future" | ll_first)"
eq "and the switch it wrote on again stays on with its lease" "on $ll_future" "$(cat "$ll_dir/vars/CI_LINE") $(cat "$ll_dir/vars/CI_LINE_UNTIL")"
printf '501\tin_progress\t1\n' > "$ll_dir/gh/run-aaaa41"
ll_out=$(ll_run on "$ll_past")
eq "a run still going without its checks keeps the lease, so a later run starts it once it ends" "set CI_LINE off;|1" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c 'still running without their checks')"
printf '501\tcompleted\t1\n' > "$ll_dir/gh/run-aaaa41"
eq "the next run, once it ended, starts it again and keeps the lease until that run has ended" "set CI_LINE off;rerun 501;|$ll_past" "$(ll_run on "$ll_past" | ll_first)|$(cat "$ll_dir/vars/CI_LINE_UNTIL")"
eq "a QUEUE_TOKEN that may not change variables gives way to the sign-in the drain uses" "set CI_LINE off;rerun 501;" "$(ll_run on "$ll_past" LL_VARS_TOKEN=drain QUEUE_SIGNIN_TOKEN=drain | ll_first)"
eq "with no QUEUE_TOKEN at all, the drain's sign-in turns it off" "set CI_LINE off;rerun 501;" "$(ll_run on "$ll_past" LL_VARS_TOKEN=drain QUEUE_MERGE_TOKEN= QUEUE_SIGNIN_TOKEN=drain | ll_first)"
eq "a switch set on by hand with no lease is left alone, and the queue shows it could turn it off" "1" "$(ll_run on "" | ll_first | grep -cx "$ll_probe")"
eq "a switch set on by hand with the lease cleared is left alone, and the queue shows it could turn it off" "1" "$(ll_run on none | ll_first | grep -cx "$ll_probe")"
eq "nothing is ever written empty" "0" "$(for s in "on $ll_past" "off $ll_past" "on x"; do ll_run $s >/dev/null; cat "$ll_dir/log"; done | grep -c '^set [A-Z_]* *$')"
ll_out=$(ll_run on "$ll_past" LL_WRITE_FAIL=1)
eq "a refused write warns in plain words and starts nothing" "|1" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c "::warning.*::SipNShip could not hand the order of your checks back to GitHub, so new pushes wait for their checks. The next run of the queue tries again.$")"
eq "GitHub's own refusal goes to the log, never into the warning a person sees" "1 0 1" "$(printf '%s' "$ll_out" | grep -c '::warning') $(printf '%s' "$ll_out" | grep '::warning' | grep -c 'HTTP') $(printf '%s' "$ll_out" | grep -c '^Why the switch could not be turned off: HTTP 403')"
ll_out=$(ll_run on "$ll_past" QUEUE_MERGE_TOKEN=)
eq "with no sign-in that may write variables it says so plainly" "|1" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c "could not be turned off: the queue has no sign-in here that may change the repository's variables")"
# A first sign-in that cannot see the project says "not found" to everything: that is passed over, never read as "not set".
eq "a first sign-in that sees nothing is passed over: the second reads the switch on with its lease, so the probe is written" "1 0" "$(ll_run on "$ll_future" LL_BLIND=queue QUEUE_SIGNIN_TOKEN=drain | grep -c 'set CI_LINE_PROBE') $(ll_run on "$ll_future" LL_BLIND=queue QUEUE_SIGNIN_TOKEN=drain | grep -c 'could not be read live')"
eq "a lease run out is turned off through the second sign-in" "set CI_LINE off;rerun 501;" "$(ll_run on "$ll_past" LL_BLIND=queue QUEUE_SIGNIN_TOKEN=drain | ll_first | sed 's/dispatch.*//')"
ll_out=$(ll_run on "$ll_past" LL_BLIND=queue,workflow)
eq "when no sign-in sees the project the read fails and is never taken as not set" "1" "$(printf '%s' "$ll_out" | grep -c 'The switch could not be read live')"
eq "the switch is read without regard to case, as GitHub's own expressions read it" "set CI_LINE off;rerun 501;" "$(ll_run ON "$ll_past" | ll_first)"
ll_out=$(ll_run on "$ll_past" LL_RUNS_FAIL=aaaa41)
eq "a change whose newest run cannot be read is missed, never taken as having no run: nothing is started and the lease stays" "set CI_LINE off;|1|$ll_past" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c "^1 change(s) could not be read or started, so SipNShip's hold stays")|$(cat "$ll_dir/vars/CI_LINE_UNTIL")"
eq "under sh -e it ends whole, the failed read too, as every case above does with its last line said" "exit 0" "$(printf '%s' "$ll_out" | tail -n 1)"
# The service reads a skip of these two jobs by their check names, which are
# the job ids only while neither job has a name of its own; the queue's step
# makes no call while neither variable is set.
for ll_pair in "template:$root/templates/.github" "repository:$root/../.github"; do
  ll_label=${ll_pair%%:*}; ll_gh=${ll_pair#*:}
  [ -f "$ll_gh/workflows/ci.yml" ] || continue
  for ll_job in classify checks; do
    eq "ci.yml's $ll_job job has no name of its own ($ll_label)" "0" "$(awk -v j="  $ll_job:" '$0 == j { on = 1; next } on && /^  [a-z]/ { exit } on' "$ll_gh/workflows/ci.yml" | grep -c '^    name:')"
    eq "ci.yml's $ll_job job is the one the switch skips ($ll_label)" "1" "$(awk -v j="  $ll_job:" '$0 == j { on = 1; next } on && /^  [a-z]/ { exit } on' "$ll_gh/workflows/ci.yml" | grep -cF "vars.CI_LINE != 'on'")"
  done
  eq "the queue checks the lease only while the switch is on or a lease is a time ($ll_label)" "1 1" "$(grep -cF "        if: \${{ !cancelled() && (vars.CI_LINE == 'on' || (vars.CI_LINE_UNTIL != '' && vars.CI_LINE_UNTIL != 'none')) }}" "$ll_gh/workflows/queue-drain.yml") $(grep -c 'run: sh scripts/ci/queue/line-lease.sh' "$ll_gh/workflows/queue-drain.yml")"
  eq "it runs after the queue signs in, and is handed that sign-in ($ll_label)" "yes 1" "$(awk '/id: app$/ { a = NR } /run: sh scripts\/ci\/queue\/line-lease.sh/ { l = NR } END { print (a && l > a) ? "yes" : "no" }' "$ll_gh/workflows/queue-drain.yml") $(grep -cF 'QUEUE_SIGNIN_TOKEN: ${{ steps.app.outputs.token }}' "$ll_gh/workflows/queue-drain.yml")"
done
eq "the repository's copies are the template's" "same same" "$(for f in rules-line.sh line-lease.sh; do if [ ! -f "$root/../scripts/ci/queue/$f" ] || cmp -s "$root/templates/scripts/ci/queue/$f" "$root/../scripts/ci/queue/$f"; then printf 'same '; fi; done | sed 's/ $//')"
mv "$ll_dir" "$ll_dir.done"

# The line back on: a change's own run from the time it was off, with no part
# started, is stopped and started again so it hands over to the line (#5216).
ll_setup
ll_job() { printf '%s\t%s\t%s\n' "$@"; }
ll_waits=$(ll_job classify completed success; ll_job checks queued ""; ll_job app queued "")
eq "a run that carries its own checks with only the sorting job done has started no part" "yes" "$(line_fallback_unstarted "$ll_waits")"
eq "one with a part on a machine or done, one that left its checks to the line, and one with no checks job are each left" "no no no no" "$(line_fallback_unstarted "$(ll_job checks in_progress "")") $(line_fallback_unstarted "$(ll_job classify completed success; ll_job checks completed failure)") $(line_fallback_unstarted "$(ll_job classify completed skipped; ll_job checks queued "")") $(line_fallback_unstarted "$(ll_job build queued "")")"
printf '41\taaaa41\n' > "$ll_dir/gh/pulls"
printf '501\taaaa41\n999\tdddd99\n' > "$ll_dir/gh/unended"
printf '%s\n' "$ll_waits" > "$ll_dir/gh/jobs-501"
printf "    if: vars.CI_LINE != 'on'\n" > "$ll_dir/gh/ciyml"
ll_out=$(ll_run on "$ll_future" OWN_RUN_WAIT=0)
eq "with the line on, that run is stopped and started again, and a run of no open change is left" "cancel 501;rerun 501;|1" "$(printf '%s' "$ll_out" | ll_first | sed "s/$ll_probe//")|$(printf '%s' "$ll_out" | grep -c "^#41: its own run had started no part, so it was stopped and SipNShip's line checks it instead.$")"
printf 'jobs:\n' > "$ll_dir/gh/ciyml"
eq "where the project's CI does not read the switch, nothing is stopped" "0" "$(ll_run on "$ll_future" OWN_RUN_WAIT=0 | ll_first | grep -c 'cancel\|rerun')"
printf "    if: vars.CI_LINE != 'on'\n" > "$ll_dir/gh/ciyml"
eq "a switch set on by hand with no hold stops nothing" "0" "$(ll_run on "" OWN_RUN_WAIT=0 | ll_first | grep -c cancel)"
mv "$ll_dir" "$ll_dir.done"

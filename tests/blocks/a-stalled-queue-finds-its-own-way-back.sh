section 'a stalled queue finds its own way back'
# A drain that died, a hold that ran out and a job whose runner went away each left a green or red change waiting with nothing running (a restart on Tuesday left both).
. "$root/templates/scripts/ci/batch-lib.sh"
sl_fx="$root/tests/fixtures/queue-stall"
eq "a drain that ended without finishing and left the lock is followed by another" "a drain ended without finishing and left the queue locked" "$(drain_due_reason "$(cat "$sl_fx/due-lock-left.tsv")")"
eq "a last drain that was cancelled is followed by another" "the last drain was stopped before it finished" "$(drain_due_reason "$(cat "$sl_fx/due-last-cancelled.tsv")")"
eq "a hold that ran out starts a drain" "a hold ran out and nothing started the drain that lands the change" "$(drain_due_reason "$(cat "$sl_fx/due-hold-ran-out.tsv")")"
eq "a hold still running starts none" "" "$(drain_due_reason "$(cat "$sl_fx/due-hold-still-on.tsv")")"
eq "a green change waiting twenty minutes with nothing running starts one" "1 change(s) have been green for 25 minutes with nothing running" "$(drain_due_reason "$(cat "$sl_fx/due-green-waiting.tsv")")"
eq "a drain already running or queued means none is owed" "" "$(drain_due_reason "$(cat "$sl_fx/due-drain-running.tsv")")"
eq "a drain that failed only to name what needs attention is not started again" "" "$(drain_due_reason "$(cat "$sl_fx/due-failed-needs-attention.tsv")")"
eq "no facts, no drain" "" "$(drain_due_reason "")"
eq "the real line that builds the facts puts each value in its own field, so a locked queue is read as locked" "yes|0|failure|600|drain|0|1|60|1000000|0|0 a drain ended without finishing and left the queue locked" "$(drain_due_hold() { echo 0; }; drain_due_green() { echo 1; }; lock=yes active=0 last_c=failure last_age=600 mode=drain body= since=60 now=1000000 stuck=0 bdone=0; eval "$(grep '^facts=' "$root/templates/scripts/ci/queue/due.sh")"; printf '%s ' "$(printf '%s' "$facts" | tr '\t' '|')"; drain_due_reason "$facts")"
eq "a change green and unheld per its own checks starts a drain though the state was just rewritten (#2406)" "2 change(s) have been green and unheld for over 10 minutes and did not land" "$(drain_due_reason "$(cat "$sl_fx/due-green-stuck-fresh-state.tsv")")"
eq "nothing green and unheld, nothing stuck, no drain" "" "$(drain_due_reason "$(cat "$sl_fx/due-nothing-stuck.tsv")")"
eq "due.sh reads the stuck fact from the green-stuck audit" "1" "$(grep -c 'green-stuck-audit.sh' "$root/templates/scripts/ci/queue/due.sh")"
eq "the brief names a green, unheld change that did not land" "1" "$(grep -c 'Green and unheld, not landed' "$root/hooks/scripts/session-brief-network.sh")"
eq "the hold's end is read from the published state" "1793984400" "$(drain_due_hold '{"holds":[{"number":188,"endsAt":"2026-11-06T17:00:00Z"}]}')"
eq "no hold in the state reads 0" "0" "$(drain_due_hold '{"holds":[]}')"
eq "only the open list counts green, never main" "1" "$(drain_due_green '{"main":{"state":"green"},"open":[{"number":4,"state":"green"},{"number":5,"state":"red"}],"checking":[]}')"
# A job whose runner went away mid-step is told apart from a failed test and re-run once.
tr_none=""
tr_seen=$(printf 'aaa111\t100')
eq "jobs killed by a restart are a runner that went away" "yes" "$(runner_went_away "$(cat "$sl_fx/jobs-restart-killed.tsv")")"
eq "a failed test names its step and is not that" "no" "$(runner_went_away "$(cat "$sl_fx/jobs-test-failed.tsv")")"
eq "a failed test beside a killed job is the code's" "no" "$(runner_went_away "$(cat "$sl_fx/jobs-restart-and-test.tsv")")"
eq "the killed jobs are re-run once, on a head never looked at" "rerun a runner went away mid-step, so the job is run once more" "$(red_rerun "$(cat "$sl_fx/jobs-restart-killed.tsv")" "$tr_none" aaa111 100 no)"
eq "and not again on the same head" "skip a runner went away mid-step and the job was run once more already" "$(red_rerun "$(cat "$sl_fx/jobs-restart-killed.tsv")" "$tr_seen" aaa111 100 no)"
eq "a failed test is not re-run for it" "rerun one retry of a failure on a new commit" "$(red_rerun "$(cat "$sl_fx/jobs-test-failed.tsv")" "$tr_none" aaa111 100 no)"
qd_live=$(grep -v '^ *#' "$root/templates/.github/workflows/queue-drain.yml")
eq "a round-mate going red starts a drain, so the green ones are released at once" "2" "$(printf '%s\n' "$qd_live" | grep -c "github.event.workflow_run.conclusion == 'failure' || (startsWith")"
eq "the frequent schedule asks whether a drain is owed, and the steps after it follow the answer, the kept-machines step beside them" "1 1 3" "$(printf '%s\n' "$qd_live" | grep -c 'cron: "3,13,23,33,43,53 \* \* \* \*"') $(printf '%s\n' "$qd_live" | grep -c 'run: sh scripts/ci/queue/due.sh') $(printf '%s\n' "$qd_live" | grep -c "steps.due.outputs.skip != 'yes'")"


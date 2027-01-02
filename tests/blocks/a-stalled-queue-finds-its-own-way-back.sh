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
eq "the frequent schedule asks whether a drain is owed, and the steps after it follow the answer, the kept-machines step and the drive's wake beside them" "1 1 4" "$(printf '%s\n' "$qd_live" | grep -c 'cron: "3,13,23,33,43,53 \* \* \* \*"') $(printf '%s\n' "$qd_live" | grep -c 'run: sh scripts/ci/queue/due.sh') $(printf '%s\n' "$qd_live" | grep -c "steps.due.outputs.skip != 'yes'")"

# A pause or a hold taken off, an approval, or any pull request activity starts a drain without the schedule (#4436).
wk_dir=$(mktemp -d); mkdir -p "$wk_dir/bin"
cat > "$wk_dir/bin/gh" <<'WKEOF'
#!/bin/sh
case "$*" in
  *"queue-drain.yml/dispatches"*) echo x >> "$WK_DIR/dispatches"; printf 'queued\t2026-12-13T10:00:00Z\n' > "$WK_DIR/runs" ;;
  *"queue-drain.yml/runs?"*) cat "$WK_DIR/runs" ;;
  *"/pulls?"*) printf '931\tfree\tCloses #1\n933\theld\tCloses #3\n' ;;
  *"/pulls/931"*) echo sha931 ;;
  *"sha931/check-runs"*) cat "$WK_DIR/checks" ;;
esac
WKEOF
chmod +x "$wk_dir/bin/gh"
wk_now=$(date -u +%Y-%m-%dT%H:%M:%SZ); wk_old=$(date -u -d '-40 minutes' +%Y-%m-%dT%H:%M:%SZ); wk_gap=$(date -u -d '-30 minutes' +%Y-%m-%dT%H:%M:%SZ)
wk_run() { # MODE RUNS CHECKS: runs the wake in the sandbox, prints how many drains it started
  : > "$wk_dir/dispatches"; printf '%s' "$2" > "$wk_dir/runs"; printf '%s' "$3" > "$wk_dir/checks"
  WK_DIR=$wk_dir PATH="$wk_dir/bin:$PATH" GH_REPO=o/r REF=main sh "$root/templates/scripts/ci/queue/wake.sh" "$1" >/dev/null 2>&1
  grep -c x "$wk_dir/dispatches" || true
}
wk_done=$(printf 'completed\t%s\n' "$wk_gap")
wk_green_now=$(printf 'completed\tsuccess\t%s\n' "$wk_now")
wk_green_old=$(printf 'completed\tsuccess\t%s\n' "$wk_old")
eq "a pause taken off a green change starts one drain" "1" "$(wk_run now "$wk_done" "$wk_green_now")"
eq "a drain already waiting to start means none more: a burst of label changes starts one" "0" "$(wk_run now "$(printf 'queued\t%s\n' "$wk_now")" "$wk_green_now")"
eq "a burst of label changes, one wake after another, starts one drain" "1" "$(: > "$wk_dir/dispatches"; printf '%s' "$wk_done" > "$wk_dir/runs"; printf '%s' "$wk_green_now" > "$wk_dir/checks"; for wk_i in 1 2 3 4; do WK_DIR=$wk_dir PATH="$wk_dir/bin:$PATH" GH_REPO=o/r sh "$root/templates/scripts/ci/queue/wake.sh" now >/dev/null 2>&1; done; grep -c x "$wk_dir/dispatches")"
eq "nothing green and unheld, nothing started" "0" "$(wk_run now "$wk_done" "$(printf 'in_progress\t\t\n')")"
eq "a red change starts nothing" "0" "$(wk_run now "$wk_done" "$(printf 'completed\tfailure\t%s\n' "$wk_now")")"
eq "a drain running still gets the next one asked for after a pause comes off" "1" "$(wk_run now "$(printf 'in_progress\t%s\n' "$wk_now")" "$wk_green_now")"
eq "other activity: a change green for forty minutes with no drain near starts one" "1" "$(wk_run notice "$wk_done" "$wk_green_old")"
eq "other activity: a change that only just turned green waits for the drain its checks start" "0" "$(wk_run notice "$wk_done" "$wk_green_now")"
eq "other activity: a drain running means none more" "0" "$(wk_run notice "$(printf 'in_progress\t%s\n' "$wk_now")" "$wk_green_old")"
eq "other activity: a drain that just finished means none more" "0" "$(wk_run notice "$(printf 'completed\t%s\n' "$wk_now")" "$wk_green_old")"
rm -rf "$wk_dir"
wk_yml=$(grep -v '^ *#' "$root/templates/.github/workflows/queue-wake.yml")
eq "the wake workflow listens for a pause or hold taken off, and approvals (the mode stands in both copies of the notice step)" "1 1 2 1" "$(printf '%s\n' "$wk_yml" | grep -c 'pull_request_target:') $(printf '%s\n' "$wk_yml" | grep -c 'types: \[unlabeled') $(printf '%s\n' "$wk_yml" | grep -c "'queue:paused' || github.event.label.name == 'queue:hold'") $(printf '%s\n' "$wk_yml" | grep -c 'pull_request_review:')"
eq "its notice job runs one wake at a time and never ends a running one, nor does the timer's job" "1 2" "$(printf '%s\n' "$wk_yml" | grep -c 'group: queue-wake-notice') $(printf '%s\n' "$wk_yml" | grep -c 'cancel-in-progress: false')"
# A change that turns green by its checks finishing is heard without a pull request event (#4474): the wake also listens for a finished CI run, green only, and asks in mode now.
eq "the wake listens for a finished CI run" "1 1" "$(printf '%s\n' "$wk_yml" | grep -c '^  workflow_run:') $(printf '%s\n' "$wk_yml" | grep -c 'workflows: \[CI\]')"
eq "only a green pull request run takes the notice job, and it asks in mode now (in both copies of the notice step)" "1 2" "$(printf '%s\n' "$wk_yml" | grep -c "github.event_name == 'workflow_run' && github.event.workflow_run.event == 'pull_request' && github.event.workflow_run.conclusion == 'success'") $(printf '%s\n' "$wk_yml" | grep -c "|| github.event_name == 'workflow_run') && 'now'")"
eq "the notice job still never reads the change's own code on that event" "0" "$(printf '%s\n' "$wk_yml" | grep -c 'workflow_run.head')"
eq "the notice job runs the shipped script and only reads the default branch (in both copies of the notice step and of the timer's)" "4 0" "$(printf '%s\n' "$wk_yml" | grep -c 'sh scripts/ci/queue/wake.sh') $(printf '%s\n' "$wk_yml" | grep -c 'github.event.pull_request.head')"
eq "the project's wake workflow and script are the template's, apart from the machine lines" "same 12" "$(cmp -s "$root/templates/scripts/ci/queue/wake.sh" "$root/../scripts/ci/queue/wake.sh" && echo same || echo differ) $(diff "$root/templates/.github/workflows/queue-wake.yml" "$root/../.github/workflows/queue-wake.yml" | grep -c '^[<>]')"
eq "the audit and the brief name a green, unheld change after twenty minutes" "1 1" "$(grep -c 'GREEN_STUCK_MINUTES:-20' "$root/templates/scripts/ci/green-stuck-audit.sh") $(grep -c 'GREEN_STUCK_MINUTES=20' "$root/hooks/scripts/session-brief-network.sh")"
eq "an event on a paused or held change, or a plain label being added, takes no machine" "1 1 0" "$(printf '%s\n' "$wk_yml" | grep -c "!contains(github.event.pull_request.labels.\*.name, 'queue:paused')") $(printf '%s\n' "$wk_yml" | grep -c "!contains(github.event.pull_request.labels.\*.name, 'queue:hold')") $(printf '%s\n' "$wk_yml" | grep -c 'types: \[unlabeled, labeled')"
# The wake's own check run is on the change's head while it looks; it never counts for or against green, and a paused change is never waiting (#4455).
wo_dir=$(mktemp -d); mkdir -p "$wo_dir/bin"
cat > "$wo_dir/bin/gh" <<'WOEOF'
#!/bin/sh
case "$*" in
  *"queue-drain.yml/dispatches"*) echo x >> "$WO_DIR/dispatches"; printf 'queued\t2026-12-13T10:00:00Z\n' > "$WO_DIR/runs" ;;
  *"queue-drain.yml/runs?"*) cat "$WO_DIR/runs" ;;
  *"issues?"*) cat "$WO_DIR/paused" ;;
  *"/pulls?"*) cat "$WO_DIR/pulls" ;;
  *"/pulls/931"*) echo sha931 ;;
  *"/pulls/934"*) echo sha934 ;;
  *"sha931/check-runs"*) cat "$WO_DIR/checks931" ;;
  *"sha934/check-runs"*) cat "$WO_DIR/checks934" ;;
esac
WOEOF
chmod +x "$wo_dir/bin/gh"
wo_now=$(date -u +%Y-%m-%dT%H:%M:%SZ); wo_old=$(date -u -d '-40 minutes' +%Y-%m-%dT%H:%M:%SZ)
wo_own=$(printf 'completed\tsuccess\t%s\tclassify\nin_progress\t\t\tnotice\n' "$wo_now")
wo_run() { # MODE PULLS PAUSED CHECKS931 CHECKS934: how many drains the wake started
  : > "$wo_dir/dispatches"; printf 'completed\t%s\n' "$wo_old" > "$wo_dir/runs"
  printf '%s' "$2" > "$wo_dir/pulls"; printf '%s' "$3" > "$wo_dir/paused"; printf '%s' "$4" > "$wo_dir/checks931"; printf '%s' "$5" > "$wo_dir/checks934"
  WO_DIR=$wo_dir PATH="$wo_dir/bin:$PATH" GH_REPO=o/r REF=main sh "$root/templates/scripts/ci/queue/wake.sh" "$1" >/dev/null 2>&1
  grep -c x "$wo_dir/dispatches" || true
}
wo_one=$(printf '931\tfree\tCloses #1\n')
wo_two=$(printf '931\tfree\tCloses #1\n934\tfree\tCloses #4\n')
wo_green=$(printf 'completed\tsuccess\t%s\tclassify\n' "$wo_old")
eq "a change green apart from the wake's own running check starts a drain" "1" "$(wo_run now "$wo_one" '' "$wo_own" '')"
eq "the wake's own check never counts against green in the audit's line either" "#931: green for 0 minutes and not landed." "$(printf '%s' "$wo_own" > "$wo_dir/checks931"; printf '%s' "$wo_one" > "$wo_dir/pulls"; : > "$wo_dir/paused"; WO_DIR=$wo_dir PATH="$wo_dir/bin:$PATH" GREEN_STUCK_MINUTES=-1 sh "$root/templates/scripts/ci/green-stuck-audit.sh")"
eq "a change whose only unfinished check is another job is not green" "0" "$(wo_run now "$wo_one" '' "$(printf 'completed\tsuccess\t%s\tclassify\nin_progress\t\t\ttests\n' "$wo_now")" '')"
eq "a paused change is never counted as waiting" "0" "$(wo_run now "$wo_two" "$(printf '934\n')" "$(printf 'in_progress\t\t\ttests\n')" "$wo_green")"
eq "a paused change beside a ready one still starts one drain, for the ready one" "1" "$(wo_run now "$wo_two" "$(printf '934\n')" "$wo_green" "$wo_green")"
rm -rf "$wo_dir"

# A hold taken off by hand, with no other event to hear: the scheduled pass itself owes the drain (due.sh with a stand-in gh).
ho=$(mktemp -d); mkdir -p "$ho/bin" "$ho/p"
cat > "$ho/bin/gh" <<'HOEOF'
#!/bin/sh
case "$*" in
  *git/ref/queue/*) exit 1 ;;
  *is_batch*) ;;
  *'title == "Merge queue"'*) cat "$HO/body" ;;
  *labels=queue:paused*) ;;
  *"/pulls?"*) cat "$HO/pulls" ;;
  *"/pulls/7"*) echo sha7 ;;
  *sha7/check-runs*) cat "$HO/checks" ;;
esac
exit 0
HOEOF
chmod +x "$ho/bin/gh"
ho_due() { # MODE PULLS CHECKS: the scheduled pass's own line
  printf '{"mode":"%s","holds":[],"open":[]}' "$1" > "$ho/body"; printf '%s\n' "$2" > "$ho/pulls"; printf '%s\n' "$3" > "$ho/checks"
  (cd "$ho/p" && PATH="$ho/bin:$PATH" HO=$ho GH_REPO=maya/garden DUE_FREQUENT=yes GITHUB_OUTPUT=/dev/null sh "$root/templates/scripts/ci/queue/due.sh" 2>/dev/null)
}
ho_old=$(date -u -d '-55 minutes' +%Y-%m-%dT%H:%M:%SZ); ho_now=$(date -u -d '-5 seconds' +%Y-%m-%dT%H:%M:%SZ)
ho_free=$(printf '7\tfree\tCloses #1')
ho_green=$(printf 'completed\tsuccess\t%s\tCI passed' "$ho_old")
ho_owed="A drain is owed: 1 change(s) have been green and unheld for over 10 minutes and did not land."
ho_none="No drain is owed: no open change is ready and waiting"
eq "a green change whose hold came off is owed a drain at the next pass" "$ho_owed" "$(ho_due idle "$ho_free" "$ho_green")"
eq "one whose checks only just finished waits for their own run, and the line says so" "$ho_none (#7 turned green only minutes ago); ending here." "$(ho_due idle "$ho_free" "$(printf 'completed\tsuccess\t%s\tCI passed' "$ho_now")")"
eq "a cancelled run left behind beside a passed summary does not hide it" "$ho_owed" "$(ho_due idle "$ho_free" "$(printf '%s\ncompleted\tcancelled\t%s\ttests' "$ho_green" "$ho_old")")"
eq "a page saying a run is going is named as the reason" "No drain is owed: the queue's page says a run is going; ending here." "$(ho_due draining "$ho_free" "$ho_green")"
eq "a held change is not owed, and the line says so" "$ho_none (#7 is held); ending here." "$(ho_due idle "$(printf '7\theld\tCloses #1')" "$ho_green")"
eq "a failed check is not owed, and the line says so" "$ho_none (#7 has a check that has not passed); ending here." "$(ho_due idle "$ho_free" "$(printf '%s\ncompleted\tfailure\t%s\ttests' "$ho_green" "$ho_old")")"
eq "with nothing open the line still says why" "$ho_none; ending here." "$(ho_due idle '' '')"
mv "$ho" "$ho.done" 2>/dev/null || true

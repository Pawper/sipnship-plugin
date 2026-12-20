section 'unsticking a pull request at a drain'"'"'s end'
. "$root/templates/scripts/ci/batch-lib.sh"
us_fx="$root/tests/fixtures/queue-unstick"
us_open=$(cat "$us_fx/open.tsv")
eq "stuck: a clash, red, no checks, cancelled; never green, a draft or another base" "62 63 64 66" "$(unstick_candidates "$us_open" main | tr '\n' ' ' | sed 's/ $//')"
eq "nothing running: CI may start" "no" "$(unstick_busy "$us_open" main)"
eq "one running: no CI of its own" "yes" "$(unstick_busy "$(printf '%s\n71\tfalse\tMERGEABLE\tpending\tmain' "$us_open")" main)"
eq "a draft running does not count" "no" "$(unstick_busy "$(printf '72\ttrue\tMERGEABLE\tpending\tmain')" main)"
eq "the marks are read from the comments" "clash aaa111
rerun bbb222" "$(unstick_marks "$(cat "$us_fx/comments-marked.txt")")"
eq "a mark is read back as written" "rerun ccc333" "$(unstick_marks "$(unstick_mark rerun ccc333)")"
eq "an install that hit a file lock is outside the code" "an install error (EPERM)" "$(outside_cause "$(cat "$us_fx/jobs-install-eperm.tsv")")"
eq "a runner lost mid-run is outside the code" "a runner lost mid-run" "$(outside_cause "$(cat "$us_fx/jobs-runner-lost.tsv")")"
eq "a crash exit before any test (npx, exit 139) is the machine's, not the change's" "a crash of the program" "$(outside_cause "$(printf 'web\tfailure\tRun the part\tnpx: Segmentation fault; Process completed with exit code 139.')")"
eq "a process the machine could not start is the machine's" "a process the machine could not start" "$(outside_cause "$(printf 'shell-2\tfailure\tRun the part\tCreateProcessW failed for sh.exe, errno 11; fork: Resource temporarily unavailable')")"
eq "a crash beside a failed test in another job is the code's" "" "$(outside_cause "$(printf 'web\tfailure\tRun the part\tSegmentation fault\nshell-3\tfailure\tRun the part\tFAIL one comparison differs')")"
us_ok='2026-12-15T13:50:01.1234567Z ok    a rule check cancelled with an '"'"'operation was canceled'"'"' line is not infrastructure
2026-12-15T13:50:02.7654321Z ok    the kept runner went offline: the queue says so
2026-12-15T13:50:03.0000000Z  ✓ runner lost: lost communication with the server 4ms'
us_fail='2026-12-15T13:59:20.0000000Z FAIL  drive reads Auto Drive
2026-12-15T13:59:20.0000001Z   actual: sh: fork: Resource temporarily unavailable'
us_picked() { printf '%s\n' "$1" | machine_fault_clean | grep -iE "error|$(machine_fault_ere)" | tr '\n' ' '; }
eq "a passing test's own words, with a timestamp or a tick, are no fault: the log lines the drain keeps are none" "" "$(us_picked "$us_ok")"
eq "a real failure beside those passing lines is read as the code's" "" "$(outside_cause "$(printf 'shell-2\tfailure\tRun the part\t%s' "$(printf '%s\n' "$us_ok" "FAIL  drive reads Auto Drive" | machine_fault_clean | grep -iE "error|$(machine_fault_ere)" | tr '\n\t' '  ')")")"
eq "a fork failure inside the actual text of a failed test still counts, beside passing lines" "a process the machine could not start" "$(outside_cause "$(printf 'shell-2\tfailure\tRun the part\t%s' "$(printf '%s\n' "$us_ok" "$us_fail" | machine_fault_clean | grep -iE "error|$(machine_fault_ere)" | tr '\n\t' '  ')")")"
eq "a crash on a machine is no fault when the list is not there" "" "$(MACHINE_FAULTS_FILE=/nonexistent outside_cause "$(printf 'web\tfailure\tRun the part\tSegmentation fault')")"
eq "the log lines the drain picks include a crash's" "yes" "$(printf 'Segmentation fault\nFork: Resource temporarily unavailable\nplain line\n' | grep -ciE "error|$(machine_fault_ere)" | grep -qx 2 && echo yes)"
eq "a job cancelled with no step failed is outside the code" "a cancelled run" "$(outside_cause "$(cat "$us_fx/jobs-cancelled.tsv")")"
eq "a failed test beside an install error is the code's" "" "$(outside_cause "$(cat "$us_fx/jobs-install-and-test.tsv")")"
eq "an out-of-date lockfile is the change's own, EPERM or not" "" "$(outside_cause "$(cat "$us_fx/jobs-lockfile.tsv")")"
eq "the summary job alone failing names no cause" "" "$(outside_cause "$(printf 'CI passed\tfailure\tReport\tEPERM')")"
eq "no job failed, no cause" "" "$(outside_cause "$(printf 'checks\tsuccess\t\t')")"
us_marks=$(unstick_marks "$(cat "$us_fx/comments-marked.txt")")
us_row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s' "$@"; }
eq "a real clash asks its agent" "clash" "$(unstick_action "$(us_row CONFLICTING green fff999 3 no '' done)" "$us_marks" no)"
eq "once per head: a marked clash is left" "" "$(unstick_action "$(us_row CONFLICTING green aaa111 3 no '' done)" "$us_marks" no)"
eq "a clash is asked about even while CI runs elsewhere" "clash" "$(unstick_action "$(us_row CONFLICTING red fff999 3 no '' done)" "" yes)"
eq "shown as a clash but merging cleanly: main is merged in" "update" "$(unstick_action "$(us_row CONFLICTING green fff999 2 yes '' done)" "" no)"
eq "behind main with no checks: main is merged in" "update" "$(unstick_action "$(us_row MERGEABLE none fff999 4 yes '' none)" "" no)"
eq "behind main and red outside the code: main is merged in, a fresh run" "update" "$(unstick_action "$(us_row MERGEABLE red fff999 1 yes 'an install error (EPERM)' done)" "" no)"
eq "while another runs, nothing that starts CI" "" "$(unstick_action "$(us_row MERGEABLE none fff999 4 yes '' none)" "" yes)"
eq "red in its code is its agent's turn, behind or not" "" "$(unstick_action "$(us_row MERGEABLE red fff999 5 yes '' done)" "" no)"
# A red pull request is re-run only when something its checks read has changed, or the failure is infrastructure (spec 009).
tr_none=""
tr_seen=$(printf 'aaa111\t100\nbbb222\t200')
eq "a rule check failed on a head never looked at, pull request untouched: not re-run" "skip a rule check failed: a change grows a source file past its size limit; nothing it reads has changed" "$(red_rerun "$(cat "$us_fx/jobs-rule-failed.tsv")" "$tr_none" ccc333 300 no)"
eq "the same rule failure, pull request edited since the run: re-run" "rerun the pull request was edited since the failed run" "$(red_rerun "$(cat "$us_fx/jobs-rule-failed.tsv")" "$tr_none" ccc333 300 yes)"
eq "a second drain on the same head and text: not re-run" "skip nothing it reads has changed since the last attempt" "$(red_rerun "$(cat "$us_fx/jobs-rule-failed.tsv")" "$tr_seen" aaa111 100 no)"
eq "a body edit since the last look: re-run" "rerun the pull request's text changed since the last attempt" "$(red_rerun "$(cat "$us_fx/jobs-rule-failed.tsv")" "$tr_seen" aaa111 101 no)"
eq "a rule check cancelled with an 'operation was canceled' line is not infrastructure" "skip a rule check failed: a text file has CRLF endings; nothing it reads has changed" "$(red_rerun "$(cat "$us_fx/jobs-rule-cancelled-text.tsv")" "$tr_none" ccc333 300 no)"
eq "a failed test on a new head gets one retry" "rerun one retry of a failure on a new commit" "$(red_rerun "$(cat "$us_fx/jobs-test-failed.tsv")" "$tr_none" ccc333 300 no)"
eq "the same failed test on the same head and text gets none" "skip nothing it reads has changed since the last attempt" "$(red_rerun "$(cat "$us_fx/jobs-test-failed.tsv")" "$tr_seen" bbb222 200 no)"
eq "a runner lost is infrastructure: re-run even on a head looked at" "rerun a runner lost mid-run" "$(red_rerun "$(cat "$us_fx/jobs-runner-lost.tsv")" "$tr_seen" aaa111 100 no)"
eq "an install lock is infrastructure: re-run" "rerun an install error (EPERM)" "$(red_rerun "$(cat "$us_fx/jobs-install-eperm.tsv")" "$tr_seen" aaa111 100 no)"
eq "a run red only in CI passed did not finish: re-run once" "rerun the run did not finish, so it is run once more" "$(red_rerun "$(cat "$us_fx/jobs-only-summary-failed.tsv")" "$tr_none" ccc333 300 no)"
eq "a run cancelled with no failed step did not finish: re-run once" "rerun the run did not finish, so it is run once more" "$(red_rerun "$(cat "$us_fx/jobs-run-cancelled.tsv")" "$tr_none" ccc333 300 no)"
eq "a run that did not finish, already run once more on this head: not again" "skip the run did not finish and was run once more already" "$(red_rerun "$(cat "$us_fx/jobs-only-summary-failed.tsv")" "$tr_seen" aaa111 100 no)"
eq "a failed test is not a run that did not finish" "no" "$(run_unfinished "$(cat "$us_fx/jobs-test-failed.tsv")")"
eq "the rule that failed is named in its own words" "a change grows a source file past its size limit" "$(rule_failed_what "$(cat "$us_fx/jobs-rule-failed.tsv")")"
eq "no rule check failed names none" "" "$(rule_failed_what "$(cat "$us_fx/jobs-test-failed.tsv")")"
eq "a changed body changes the mark" "yes" "$([ "$(body_mark 'Water the beds')" != "$(body_mark 'Water the beds daily')" ] && echo yes)"
eq "a later time is after" "yes" "$(time_after 2026-11-02T17:10:00Z 2026-11-02T17:05:00Z)"
eq "an earlier or missing time is not" "no no" "$(time_after 2026-11-02T17:00:00Z 2026-11-02T17:05:00Z) $(time_after '' 2026-11-02T17:05:00Z)"
eq "the marks are read back from the comments" "aaa111	100" "$(rerun_marks "$(pr_rerun_note 'skip a rule check failed' aaa111 100)")"
eq "the note says what it did and why" "Not re-running this pull request's failed jobs: a rule check failed." "$(pr_rerun_note 'skip a rule check failed' aaa111 100 | head -n 1)"
eq "the drain hands its re-run to drain_rerun_one" "1" "$(grep -c 'drain_rerun_one "\$r"' "$mq_all")"
# A refused re-run ask is one plain line and never stops the pass (#5051).
rr_try() { ( set -e; say() { echo "$*"; }; pr_field() { echo x; }; rerun_choice() { echo "rerun 99"; }
  gh() { case "$*" in *rerun-failed-jobs*) printf '%s\n' "$RR_SAY" >&2; return 1 ;; *) return 0 ;; esac; }
  gh_write() { gh "$@"; }; open=""; round=1; cancel_heads=""; . "$root/templates/scripts/ci/queue/rerun.sh"
  drain_rerun_one 7; echo "went on" ) 2>&1; }
eq "a refused ask is named and the pass goes on" "round 1: #7 could not have its failed jobs re-run; GitHub said: Cannot rerun a workflow older than 30 days
went on" "$(RR_SAY='Cannot rerun a workflow older than 30 days' rr_try)"
eq "a run already going again counts as retried" "round 1: #7 already has its failed jobs running again; counted as retried.
went on" "$(RR_SAY='Workflow is already running' rr_try)"
eq "the drain never stops for one change's re-run" "1" "$(grep -c 'drain_rerun_one "\$r" ||' "$mq_all")"
# The checks job keeps the failed check's own lines (scripts/ci/check-log.sh).
. "$root/templates/scripts/ci/failure-lib.sh"
cl_tmp=$(mktemp -d)
cl_said=$(RUNNER_TEMP="$cl_tmp" sh "$root/templates/scripts/ci/check-log.sh" sh -c 'echo "packages/web/src/app.ts is over its limit"; exit 3'); cl_code=$?
eq "the check keeps its exit code" "3" "$cl_code"
eq "the check still prints its lines" "packages/web/src/app.ts is over its limit" "$cl_said"
eq "the lines are kept for the failure report" "packages/web/src/app.ts is over its limit" "$(cat "$cl_tmp/check.log")"
eq "the failure report names the failed step's own lines" "1" "$(failure_annotation checks 'Fail when a change grows a source file past its size limit' "$(cat "$cl_tmp/check.log")" | grep -c 'over its limit')"

# A block over its time limit is named as slow beside the real cause (#1243).
fl_log='ok   the watering plan
time  the bed map: 9s (limit 60s)
WARN  the block "the rooftop frost alert" took 72s, over its limit of 60s (it passes; time is watched on Cost, never gated)
FAIL  the planter count: wanted 4, got 3'
eq "an over-limit block is named, with how much over" "the rooftop frost alert was slow: it took 72s, 12s over its limit of 60s. Nothing fails on time; the cause is the failed step." "$(slow_say "$fl_log")"
eq "the brief's own form is read too" "session brief was slow: it took 20s, 5s over its limit of 15s. Nothing fails on time; the cause is the failed step." "$(slow_say 'WARN  session brief took 20s, over its limit of 15s (it passes; time is watched on Cost, never gated)')"
eq "a log with no over-limit line says nothing" "" "$(slow_say 'time  the bed map: 9s (limit 60s)
FAIL  the planter count: wanted 4, got 3')"
eq "the summary names the slow block beside the failed step" "1 1" "$(failure_summary 'tests' 'Run the shell-1 part' 'FAIL  the planter count' "$(slow_say "$fl_log")" | grep -c 'Also slow, and not the cause') $(failure_summary 'tests' 'Run the shell-1 part' 'FAIL  the planter count' "$(slow_say "$fl_log")" | grep -c 'The step that failed: Run the shell-1 part')"
eq "the annotation carries it too" "1" "$(failure_annotation tests 'Run the shell-1 part' 'FAIL  the planter count' "$(slow_say "$fl_log")" | grep -c 'Also slow, and not the cause')"
eq "no slow block, no extra words" "0" "$(failure_summary 'tests' 'Run the shell-1 part' 'FAIL  the planter count' '' | grep -c 'Also slow')"
eq "the report reads the whole log, not its last lines" "1" "$(grep -c 'slow=$(slow_say "$(cat "$2")")' "$root/templates/scripts/ci/failure-report.sh")"
# A part the run stops says why, never that it ran out of minutes it did not use.
sp_jobs=$(printf '9\ttests (shell-1-4)\tcompleted\tfailure\tr1\tRun the shell-1-4 part\t2026-11-21T20:07:44Z\t2026-11-21T20:07:00Z\n10\ttests (shell-2-4)\tin_progress\t\tr2\t\t\t2026-11-21T20:07:01Z\n')
eq "the part that failed is named for the stopped one" "tests (shell-1-4)" "$(failed_others "$sp_jobs" 'tests (shell-2-4)')"
eq "a part stopped after two minutes is not out of time" "The shell-2-4 part was stopped because another part failed (tests (shell-1-4)), after 1 minutes. It did not fail and did not run out of time." "$(stopped_say shell-2-4 100 180 'tests (shell-1-4)')"
eq "stopped with no failed part says from outside, with how long" "The queue-console part was stopped from outside after 45 seconds. It did not run out of time." "$(stopped_say queue-console 45 180 '')"
eq "only a part at its limit says it ran out of time" "The shell-1-4 part ran out of its 180 minutes." "$(stopped_say shell-1-4 10800 180 '')"
eq "a stopped part never says it ran out of minutes" "0" "$(stopped_say shell-1-4 109 180 'tests (shell-2-4)' | grep -c 'ran out of its')"
eq "the cancelled step asks the report for the reason" "2" "$(grep -c 'failure-report.sh stopped "${{ matrix.part }}" 180' "$root/templates/.github/workflows/ci.yml")"
eq "the old fixed words are gone from the workflow" "0" "$(grep -c 'ran out of its 180 minutes' "$root/templates/.github/workflows/ci.yml")"
eq "the run's report lists failed jobs by end time" "1" "$(grep -c 'sort -t .* -k7,7)" "$lines"' "$root/templates/scripts/ci/failure-report.sh")"
eq "every check step of the checks job keeps its output" "yes" "$(for n in line-endings numbering-check spec-check setup-check shared-check hotspots-check delete-check client-env-check design-check mock-check; do grep -q "check-log.sh sh scripts/ci/$n.sh" "$root/templates/.github/workflows/ci.yml" || echo no; done | grep -q no && echo no || echo yes)"
eq "the failing job's annotation is fed the check log" "1" "$(grep -c 'failure-report.sh job "\$RUNNER_TEMP/check.log"' "$root/templates/.github/workflows/ci.yml")"
eq "red outside the code, up to date: CI again" "rerun" "$(unstick_action "$(us_row MERGEABLE red fff999 0 yes 'an install error (EPERM)' done)" "" no)"
eq "once per head: a marked re-run is left" "" "$(unstick_action "$(us_row MERGEABLE red bbb222 0 yes 'a runner lost mid-run' done)" "$us_marks" no)"
eq "cancelled, up to date: CI again" "rerun" "$(unstick_action "$(us_row MERGEABLE cancelled fff999 0 yes 'a cancelled run' done)" "" no)"
eq "a run still going is waited on" "" "$(unstick_action "$(us_row MERGEABLE none fff999 0 yes '' busy)" "" no)"
eq "no run at all and up to date: said, nothing to re-run" "cannot" "$(unstick_action "$(us_row MERGEABLE none fff999 0 yes '' none)" "" no)"
eq "green is not stuck" "" "$(unstick_action "$(us_row MERGEABLE green fff999 6 yes '' done)" "" no)"
eq "the re-run comment carries its cause and its mark" "1 rerun fff999" "$(unstick_rerun_note 'an install error (EPERM)' fff999 | grep -c 'stopped for an install error (EPERM)') $(unstick_marks "$(unstick_rerun_note x fff999)")"
eq "the drain's end unsticks once, after its deploy and its held steps, and not after a held step's merge" "1 1" "$(grep -c '^  \[ "\$held_merged" = yes \] || .*drain_over_budget.*|| unstick_one$' "$mq_all") $(sed -n '/deploy_if_due "\$d_begin"/,/|| unstick_one/p' "$mq_all" | grep -c '^  .*drain_over_budget.* || held_steps$')"
eq "a clash costs no runner, so naming it never stops the pass; only update and rerun are capped at one (#2565)" "0 3 3" "$(sed -n '/^unstick_one()/,/^}/p' "$mq_all" | grep -c 'return 0 ;;') $(sed -n '/^unstick_one()/,/^}/p' "$mq_all" | grep -c '^      \(clash\|update\|rerun\))$') $(sed -n '/^unstick_one()/,/^}/p' "$mq_all" | grep -c 'us_started=yes')"
eq "a missing rush list means no rush, so the drain does not fail at its end" "1" "$(sed -n '/^unstick_one()/,/^}/p' "$mq_all" | grep -c '^  { \[ ! -f "\$flaky_dir/rush.list" \] ||')"
rl_dir=$(mktemp -d)
rl_out=$( ( flaky_dir=$rl_dir; base=main; gh_err=/dev/null; tab=$(printf '	'); say() { :; }; gh() { echo ghcalled >> "$rl_dir/gh"; return 1; }; . "$root/templates/scripts/ci/queue/choose.sh"; unstick_one; echo "rc=$?"; cat "$rl_dir/gh" ) 2>&1 )
eq "unstick_one with no rush.list neither errors nor stops, and goes on to list pull requests" "rc=0 ghcalled" "$(printf '%s' "$rl_out" | tr '
' ' ' | sed 's/ $//')"
eq "Needs attention drops a pull request that merged in the same drain" "1" "$(grep -c 'is \$a_state now; not a failure' "$root/templates/scripts/ci/queue/attention.sh")"
ar_log=$(mktemp)
ar_run() { ( tab=$(printf '	'); log_file=$ar_log; say() { :; }; why_red() { :; }; . "$root/templates/scripts/ci/queue/attention.sh"; attention_report "$@"; echo "rc=$?" ) 2>&1 | tail -n 1; }
eq "findings only (a red and a conflicting pull request) leave the drain at exit 0" "rc=0" "$(ar_run "$(printf '44\tfailed CI twice\n47\thas conflicts with main')")"
eq "no findings leave the drain at exit 0" "rc=0" "$(ar_run "")"
eq "a queue error exits 1, with or without findings" "rc=1 rc=1" "$(ar_run "" "git merge failed") $(ar_run "$(printf '44\tfailed CI twice')" "git merge failed")"
eq "the drain's end exits with the report, and a failed listing still exits 1" "1 1" "$(grep -c '^  exit \$?$' "$mq_all") $(grep -c 'this is a failed listing, not an empty queue' "$mq_all")"
eq "the deploy line never says a number of drains it did not count" "0" "$(grep -c 'held across' "$root/templates/scripts/ci/queue/rules-deploy.sh")"
eq "merging main in reuses GitHub's update-branch" "1" "$(sed -n '/^unstick_one()/,/^}/p' "$mq_all" | grep -c 'pulls/\$us_pr/update-branch')"
eq "bringing main in leaves one comment with a hidden mark carrying when, in the shape core reads" "1 1" "$(sed -n '/^unstick_one()/,/^}/p' "$mq_all" | grep -c 'merge-queue:bringing-main \$(date -u +%Y-%m-%dT%H:%M:%SZ) -->') $(printf '<!-- merge-queue:bringing-main %s -->' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" | grep -Ec '<!-- merge-queue:bringing-main [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z -->')"
eq "a clash with main is marked in its comment" "1" "$(sed -n '/^notify_conflict()/,/^}/p' "$mq_all" | grep -c 'unstick_mark clash')"


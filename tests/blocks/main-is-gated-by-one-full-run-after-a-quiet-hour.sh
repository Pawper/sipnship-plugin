section 'main is gated by one full run after a quiet hour'
. "$root/templates/scripts/ci/gate-lib.sh"
. "$root/templates/scripts/ci/tests-job-lib.sh"
. "$root/templates/scripts/ci/checkout-lib.sh"
gt_fx="$root/tests/fixtures/gate"
gt_now=1793430000
eq "head unchanged since the last gate: skip" "skip: main has not moved since the last gate" "$(gate_decide c4d2sensors c4d2sensors $((gt_now - 5400)) $gt_now 60 schedule)"
eq "pushed 20 minutes ago: skip, saying how long it waits" "skip: main moved 20 minutes ago; the gate waits for 60 quiet minutes" "$(gate_decide b7e1garden a3c9beds $((gt_now - 1200)) $gt_now 60 schedule)"
eq "pushed 90 minutes ago and a new head: run" "run" "$(gate_decide b7e1garden a3c9beds $((gt_now - 5400)) $gt_now 60 schedule)"
eq "a shorter quiet time is honoured" "run" "$(gate_decide b7e1garden a3c9beds $((gt_now - 1200)) $gt_now 15 schedule)"
eq "no gate yet and a quiet main: run" "run" "$(gate_decide b7e1garden '' $((gt_now - 5400)) $gt_now 60 schedule)"
eq "a run by hand always runs" "run" "$(gate_decide c4d2sensors c4d2sensors $gt_now $gt_now 60 workflow_dispatch)"
eq "the last gate is the newest run whose tests ran, not a skip" "a3c9beds	failure	1793422800" "$(last_gated "$(cat "$gt_fx/runs-red-then-skips.tsv")")"
eq "a red gate newer than the head's landing holds the deploy" "main's full gate is red on a3c9bed and nothing landed since" "$(gate_holds_deploy "$(last_gated "$(cat "$gt_fx/runs-red-then-skips.tsv")")" 1793419000)"
eq "a head that landed after the red gate goes on its own green landing run" "" "$(gate_holds_deploy "$(last_gated "$(cat "$gt_fx/runs-red-then-skips.tsv")")" 1793426000)"
eq "a green gate holds nothing" "" "$(gate_holds_deploy "$(last_gated "$(cat "$gt_fx/runs-green.tsv")")" 1793419000)"
eq "no gate yet holds nothing" "" "$(gate_holds_deploy '' 1793419000)"
gt_stuck=$(printf '801\tmain\tqueued\tpush\t%s\n802\tmain\tin_progress\tissues\t%s\n' $((gt_now - 1080)) $((gt_now - 1100)))
eq "main's state is the last gate's result: green" "green" "$(gate_main_state "$(last_gated "$(cat "$gt_fx/runs-green.tsv")")")"
eq "main's state is the last gate's result: red" "red" "$(gate_main_state "$(last_gated "$(cat "$gt_fx/runs-red-then-skips.tsv")")")"
eq "main's state is unknown before any gate has run" "unknown" "$(gate_main_state '')"
eq "the dashboard says when main was last fully checked" "2026-10-30T21:00:00Z" "$(gate_checked_at "$(printf 'a3c9beds\tsuccess\t1793394000')")"
eq "no gate, no checked time" "" "$(gate_checked_at '')"
eq "a failed gate names its failing tests by part and test, at most five, the file left off" "shell-1: the morning round waters the herbs|core: renders the planting calendar|core: dates in the gardener zone|queue: TestWateringReminders|queue: test_sprouts" "$(gate_failing_tests "$(cat "$gt_fx/failing-annotations.tsv")" | paste -sd '|' -)"
eq "a smaller limit is honoured" "2" "$(gate_failing_tests "$(cat "$gt_fx/failing-annotations.tsv")" 2 | grep -c .)"
eq "lines that are not test names name nothing" "" "$(gate_failing_tests "$(printf 'tests (core)\tsome other line')")"
eq "the last gate's run id is the one whose tests ran" "902" "$(last_gated_run "$(printf 'a1\tsuccess\t100\tno\t901\nb2\tfailure\t90\tyes\t902\n')")"
eq "the published main carries its failing tests, five at most" '"failing":["core: renders the planting calendar","web: the harvest chart loads"]' "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "$(printf 'abc1234\tred\t2026-10-30T21:00:00Z\t\tcore: renders the planting calendar\037web: the harvest chart loads')" "" idle "" "" "" 2026-10-30T22:00:00Z | grep -o '"failing":\[[^]]*\]')"
eq "a main with no failing tests publishes an empty list" '"failing":[]' "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "$(printf 'abc1234\tgreen\t2026-10-30T21:00:00Z')" "" idle "" "" "" 2026-10-30T22:00:00Z | grep -o '"failing":\[[^]]*\]')"
eq "the published state stays valid JSON with failing tests in it" "red|2" "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "$(printf 'abc1234\tred\t2026-10-30T21:00:00Z\t\ta\037b')" "" idle "" "" "" 2026-10-30T22:00:00Z | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.main.state+"|"+j.main.failing.length)})')"
eq "the queue reads main's state from the gate, not from push runs" "1 0" "$(sed -n '/^main_state()/,/^}/p' "$root/templates/scripts/ci/queue/runs.sh" | grep -c 'gate.sh" last') $(sed -n '/^main_state()/,/^}/p' "$root/templates/scripts/ci/queue/runs.sh" | grep -c 'event=push')"
eq "the dashboard reads main's state from the gate, not from push runs" "1 1 0" "$(grep -c 'gate_last_cached ' "$root/templates/scripts/ci/publish-state.sh") $(grep -c 'gate_kept "$1" last' "$root/templates/scripts/ci/queue/gate-last.sh") $(grep -c 'main_run=' "$root/templates/scripts/ci/publish-state.sh")"
eq "a push run on main queued over ten minutes with idle runners is GitHub's wait" "801	18" "$(main_unassigned "$gt_stuck" "$gt_now" yes)"
eq "it is not unassigned when a runner is busy" "" "$(main_unassigned "$gt_stuck" "$gt_now" no)"
eq "a young queued run is not unassigned" "" "$(main_unassigned "$(printf '803\tmain\tqueued\tpush\t%s\n' $((gt_now - 240)))" "$gt_now" yes)"
eq "a run waiting on GitHub never holds a merge" "no" "$(main_in_flight "$gt_stuck" "$gt_now" yes)"
eq "the same run still holds while a runner is busy" "yes" "$(main_in_flight "$gt_stuck" "$gt_now" no)"
eq "a run already working on a machine holds however long it has run" "yes" "$(main_in_flight "$(printf '804\tmain\tin_progress\tpush\t%s\n' $((gt_now - 3000)))" "$gt_now" yes)"
eq "waiting on GitHub is said plainly on the dashboard" "A run on main has waited 18 minutes with every runner idle: waiting on GitHub, not on a machine." "$(main_waiting_said "$(main_unassigned "$gt_stuck" "$gt_now" yes)")"
eq "nothing is said when nothing waits" "" "$(main_waiting_said '')"
eq "the main state in the published JSON carries the gate time and the wait" "2026-10-30T21:00:00Z|A run on main is waiting." "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "$(printf 'abc1234\tgreen\t2026-10-30T21:00:00Z\tA run on main is waiting.')" "" idle "" "" "" 2026-10-30T22:00:00Z | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.main.checkedAt+"|"+j.main.waiting)})')"
eq "main without a gate time publishes nulls" "null|null" "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "$(printf 'abc1234\tunknown')" "" idle "" "" "" 2026-10-30T22:00:00Z | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.main.checkedAt+"|"+j.main.waiting)})')"
eq "the report job is never counted as a flaky test" "src/water.test.ts > schedules the beds" "$(without_report_job "$(printf 'CI passed\njob:CI passed\nsrc/water.test.ts > schedules the beds\n')" 'CI passed')"
eq "a renamed report job is skipped by its configured name" "job:tests (garden)" "$(without_report_job "$(printf 'job:Garden report\njob:tests (garden)\n')" 'Garden report')"
eq "record_flaky leaves the report job out" "1" "$(sed -n '/^record_flaky()/,/^}/p' "$root/templates/scripts/ci/queue/runs.sh" | grep -c 'without_report_job "\$tests" "\${QUEUE_SUMMARY_CHECK:-CI passed}"')"
eq "the deploy gate asks the full gate" "1" "$(grep -c 'gate_holds_deploy "$(sh "$here/gate.sh" last' "$root/templates/scripts/ci/deploy-gate.sh")"

# A gate that failed before its test jobs existed (GitHub reports no failed
# step, and the red-main job needs the test jobs), seen as red, not absent.
ge_runs=$(printf 'c3\tfailure\t1793433600\tno\t903\nb2\tsuccess\t1793430000\tno\t902\na1\tsuccess\t1793419200\tyes\t901\n')
eq "a gate that failed with no tests is main's last gate, and red" "c3	failure	1793433600" "$(last_gated "$ge_runs")"
eq "main's state reads red, not the last green from hours before" "red" "$(gate_main_state "$(last_gated "$ge_runs")")"
eq "the decision to run again still reads the last gate whose tests ran" "a1	success	1793419200" "$(last_gated_ran "$ge_runs")"
eq "the gate's line names both times" "$(date -d @1793433600 +%H:%M) $(date -d @1793419200 +%H:%M)" "$(gate_early_red_line "$ge_runs" | sed -n "s/^main's gate at \([0-9:]*\) ended red before its tests started; nothing has checked main since \([0-9:]*\)\.$/\1 \2/p")"
eq "one early red is counted once" "1" "$(gate_early_red_count "$ge_runs")"
eq "a gate red with no test job started says nostart" "nostart" "$(gate_last_why "$ge_runs")"
eq "a gate whose tests ran says nothing of why" "" "$(gate_last_why "$(printf 'e5\tfailure\t1793437200\tyes\t905\n')")"
eq "a published red main carries why" "nostart" "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "$(printf 'abc1234\tred\t2026-11-09T18:24:00Z\t\t\tnostart')" "" idle "" "" "" 2026-11-09T19:00:00Z | grep -o '"why":"[a-z]*"' | cut -d'"' -f4)"
eq "two early reds in a row are counted twice (the red-main issue opens)" "2" "$(gate_early_red_count "$(printf 'd4\tfailure\t1793437200\tno\t904\n%s\n' "$ge_runs")")"
eq "a later gate that ran its tests ends the line" "" "$(gate_early_red_line "$(printf 'd4\tsuccess\t1793437200\tyes\t904\n%s\n' "$ge_runs")")"
eq "skipped gates alone say nothing" "" "$(gate_early_red_line "$(printf 'b2\tsuccess\t1793430000\tno\t902\na1\tsuccess\t1793419200\tyes\t901\n')")"
# The pure parts of main's red: when the gate stands aside early, what kind of red a run was, and what the red-main issue is told.
eq "main moved inside the quiet time: the gate stands aside early" "skip: main moved 10 minutes ago; the gate waits for 60 quiet minutes" "$(gate_skip_early abc1234 1793430000 1793430600 60 schedule)"
eq "main's landing time unknown: the gate stands aside early" "skip: main's last landing time is not known" "$(gate_skip_early abc1234 '' 1793430600 60 schedule)"
eq "a quiet main needs the past runs read, so no early skip" "" "$(gate_skip_early abc1234 1793419200 1793430600 60 schedule)"
eq "a run started by hand is never skipped early" "" "$(gate_skip_early abc1234 1793430000 1793430600 60 workflow_dispatch)"
eq "a gate that stood aside on the one call that read main reads no past runs" "no no no" "$(gate_early_read_due "skip: main moved 10 minutes ago; the gate waits for 60 quiet minutes") $(gate_early_read_due "skip: main's last landing time is not known") $(gate_early_read_due "skip: main cannot be read")"
eq "a gate that ran or compared runs still reads them" "yes yes" "$(gate_early_read_due run) $(gate_early_read_due "skip: main has not moved since the last gate")"
eq "the gate's early-red step is conditioned on that, in the template ci.yml" "1 1" "$(grep -c "steps.decide.outputs.early_read != 'no'" "$root/templates/.github/workflows/ci.yml") $(grep -c "gate_early_read_due" "$root/templates/.github/workflows/ci.yml")"
eq "a failed test job is a red test" "test" "$(red_kind success success failure)"
eq "a failed full job is a red test" "test" "$(red_kind success failure success)"
eq "a run red with no failed job could not start its jobs" "nostart" "$(red_kind failure '' '')"
eq "a gate green but nothing started, with a failed gate, is nostart" "nostart" "$(red_kind failure skipped skipped)"
eq "a cancelled job and no failure did not finish" "unfinished" "$(red_kind success '' cancelled)"
# #3121: a test job's checkout step can fail (a DNS lookup, say) before any
# test of its own ever ran; red_kind reads that apart from a real test
# failure when told the checkout itself was the one that failed.
eq "a test job whose own checkout step failed is a checkout problem, not a test" "checkout" "$(red_kind success success failure yes)"
eq "a test job's own step failed, not its checkout: still a test" "test" "$(red_kind success success failure no)"
eq "with no word on the checkout step, a failed test job reads as before" "test" "$(red_kind success success failure)"
eq "every failed job failed at its own checkout step: a checkout problem" "yes" "$(checkout_failed_kind "$(printf 'tests (shell-2)\tfailure\tCheckout\n')")"
eq "a failed job's own step failed, named after its checkout: not every letter of the word counts as checkout alone, the step itself must be it" "no" "$(checkout_failed_kind "$(printf 'tests (shell-2)\tfailure\tRun the shell-2 part\n')")"
eq "one job failed at checkout, another failed at its own step: a real test failed, so not a pure checkout problem" "no" "$(checkout_failed_kind "$(printf 'tests (shell-1)\tfailure\tCheckout\ntests (shell-2)\tfailure\tRun the shell-2 part\n')")"
eq "no failed job at all: not a checkout problem" "no" "$(checkout_failed_kind "$(printf 'tests (shell-1)\tsuccess\t\n')")"
eq "the checkout kind reads plainly, naming it is not a test" "the checkout step failed, not a test" "$(red_words checkout)"
rd_said="Main's check on abc1234def was red: the check could not start its jobs. Run: x.
Started the check again for abc1234, once; it is not started again for this commit."
eq "a nostart run not yet started again may be" "yes" "$(rerun_due nostart abc1234def 'Main check was red.')"
eq "a nostart run already started again for the commit is not, again" "no" "$(rerun_due nostart abc1234def "$rd_said")"
eq "a nostart run on a new commit may be started again" "yes" "$(rerun_due nostart fff9999aaa "$rd_said")"
eq "a failed test is never started again to see" "no" "$(rerun_due test abc1234def '')"
eq "a green run is not red" "" "$(red_kind success success success)"
eq "a failed test is the owner's to fix" "Main's check on abc1234 was red: a test failed. Run: https://example.test/run/9. Fix it before merging anything else." "$(red_note test abc1234 https://example.test/run/9 no)"
eq "a run that could not start says nothing is asked of the owner and when it tries again" "Main's check on abc1234 was red: the check could not start its jobs. Run: https://example.test/run/9. No test failed, and nothing is asked of the owner. The check is run once more by itself at the next hour." "$(red_note nostart abc1234 https://example.test/run/9 no)"
eq "a second red the same way tells the runner watch" "yes" "$(red_note nostart abc1234 https://example.test/run/9 yes | grep -c 'the runner watch is told' | sed 's/1/yes/')"
eq "the template ci.yml reports a red main through the generic script, whatever job was red" "1 1 1" "$(grep -c 'sh scripts/ci/report-red.sh result' "$root/templates/.github/workflows/ci.yml") $(grep -c 'sh scripts/ci/report-red.sh early' "$root/templates/.github/workflows/ci.yml") $(grep -c "needs.gate.result == 'failure'" "$root/templates/.github/workflows/ci.yml")"
# A red batch halves: the first half runs, and a lone second half after a green first half is the culprit without another run.
. "$root/templates/scripts/ci/queue/halve.sh"
hv_log=$(
  batch_failed_test() { echo "watering.test.ts > waters the beds"; }
  batch_half_run() { echo "ran: $1"; return 0; }
  gh_write() { echo "commented: $*" | grep -o 'dropped from the batch[^"]*' | head -n 1; }
  halving_say() { printf 'say %s %s\n' "$1" "$2"; }
  batch_line() { echo "line $1 $2"; }
  serial_one() { echo "serial $1"; }
  deploy_if_due() { echo deploy; }
  main_red_issue() { echo; }
  base=main; b_begin=x; QUEUE_IN_DRAIN=1
  ( batch_red batch-test "$(printf '41\ta\n42\tb\n43\tc\n')" "50" ) 2>&1 | tr '\n' '|'
)
eq "a red batch of three runs the larger half first, names the lone rest as the culprit, leaves it for a new push, and sends only the dropped to the serial queue" "yes" "$(printf '%s' "$hv_log" | grep -q 'ran: 41 42|' && ! printf '%s' "$hv_log" | grep -q 'ran: 43' && ! printf '%s' "$hv_log" | grep -q 'serial 43' && printf '%s' "$hv_log" | grep -q 'line 43 waits for a new push' && printf '%s' "$hv_log" | grep -q 'serial 50' && echo yes)"
hv_two=$(
  batch_failed_test() { echo "watering.test.ts > waters the beds"; }
  batch_half_run() { echo "ran: $1"; return 0; }
  gh_write() { :; }
  halving_say() { printf 'say %s %s\n' "$1" "$2"; }
  batch_line() { echo "line $1 $2"; }
  serial_one() { echo "serial $1"; }
  deploy_if_due() { echo deploy; }
  main_red_issue() { echo; }
  base=main; b_begin=x; QUEUE_IN_DRAIN=1
  ( batch_red batch-test "$(printf '41\ta\n42\tb\n')" "" ) 2>&1 | tr '\n' '|'
)
eq "a green first half beside a lone second member names it, runs it no more, and does not land it on its pull request checks" "yes" "$(printf '%s' "$hv_two" | grep -q 'ran: 41|' && ! printf '%s' "$hv_two" | grep -q 'ran: 42' && ! printf '%s' "$hv_two" | grep -q 'serial 42' && printf '%s' "$hv_two" | grep -q 'line 42 waits for a new push' && echo yes)"
hv_neither=$(
  batch_failed_test() { echo "watering.test.ts > waters the beds"; }
  batch_half_run() { echo "ran: $1"; return 1; }
  gh_write() { :; }
  halving_say() { :; }
  batch_line() { echo "line $1 $2"; }
  serial_one() { echo "serial $1"; }
  deploy_if_due() { echo deploy; }
  main_red_issue() { echo; }
  base=main; b_begin=x; QUEUE_IN_DRAIN=1
  ( batch_red batch-test "$(printf '41\ta\n42\tb\n')" "" ) 2>&1 | tr '\n' '|'
)
eq "a red batch of two where neither half goes green lands neither" "yes" "$(! printf '%s' "$hv_neither" | grep -q 'serial 4' && echo yes)"
hv_main=$(
  batch_failed_test() { echo "watering.test.ts > waters the beds"; }
  batch_half_run() { echo "ran: $1"; return 0; }
  gh_write() { :; }
  batch_line() { echo "line $1 $2"; }
  serial_one() { echo "serial $1"; }
  main_red_issue() { echo 77; }
  batch_body_failed() { return 1; } # queue/red.sh's; unstubbed, a shell says "line N: ... not found" and the check below reads "line"
  base=main; b_begin=x
  ( batch_red batch-test "$(printf '41\ta\n42\tb\n')" "" ) 2>&1 | tr '\n' '|'
)
eq "a batch that is red while main is already red blames no member, halves nothing and lands nothing" "yes" "$(printf '%s' "$hv_main" | grep -q 'Main is already red (issue #77)' && ! printf '%s' "$hv_main" | grep -q 'ran:\|serial\|line' && echo yes)"
mg_dir=$(mktemp -d)
mg_run() { ( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; flaky_dir=$mg_dir; base=main; say() { echo "said: $*"; }; gh_write() { echo "$*" >> "$mg_dir/calls"; }; "$@" ) 2>&1 | tr '\n' '|'; }
eq "a landing with nothing marked starts no run of main" "" "$(mg_run main_gate_now)"
mg_run serial_landed_note > /dev/null
eq "a change that landed on its checks alone starts main's full run at once, and says why" "yes" "$(mg_run main_gate_now | grep -q "Started main's full run now" && grep -q 'workflows/ci.yml/dispatches -f ref=main' "$mg_dir/calls" && echo yes)"
eq "the mark is spent once the run is started" "no" "$([ -f "$mg_dir/serial-landed" ] && echo yes || echo no)"
mg_run serial_landed_note > /dev/null
eq "with the workflow's own token each landing already started one, so no second run" "" "$(QUEUE_OWN_TOKEN=yes mg_run main_gate_now)"
eq "the serial path marks its landing, and both the serial run and the drain's end start main's run" "1 1 1" "$(grep -c 'serial_landed_note' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'main_gate_now' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'main_gate_now' "$root/templates/scripts/ci/merge-queue.sh")"
# #3117: serial.sh calls ci_dispatch "$base" directly on every landing
# (serial_one) and then, at the end of a non-drain run, main_gate_now too;
# with a real token both used to dispatch, a minute apart, for the same
# commit, and the red one that finished first held every green change
# behind a stale issue for over an hour. main_gate_now now stands down when
# ci_dispatch already started main's own check for this landing.
mg_calls_before=$(wc -l < "$mg_dir/calls" | tr -d ' ')
mg_run ci_dispatch main > /dev/null
mg_run serial_landed_note > /dev/null
mg_out=$(mg_run main_gate_now)
mg_calls_after=$(wc -l < "$mg_dir/calls" | tr -d ' ')
eq "one landing starts one full check of main, never two for the same commit" "yes" "$(printf '%s' "$mg_out" | grep -q 'already started directly' && [ "$mg_calls_after" = "$((mg_calls_before + 1))" ] && echo yes)"
eq "a half that is one change in a red batch gets its own full run, not the batch-of-one serial merge" "yes" "$(grep -qF 'if [ "$(batch_one_serial "$carried")" = yes ]' "$root/templates/scripts/ci/queue/batch.sh" && grep -qF -- '-z "${QUEUE_HALVING:-}"' "$root/templates/scripts/ci/queue/gather.sh" && echo yes)"
eq "the failing test is named in the queue's words" "yes" "$(printf '%s' "$hv_two" | grep -q 'failed at: watering.test.ts > waters the beds' && echo yes)"
hv_one=$(
  batch_failed_test() { echo; }
  batch_half_run() { echo "ran: $1"; return 0; }
  batch_line() { :; }
  main_red_issue() { echo; }
  base=main; b_begin=x
  ( batch_red batch-test "$(printf '41\ta\n')" "" ) 2>&1 | tr '\n' '|'
)
eq "a red batch of one is not halved" "yes" "$(printf '%s' "$hv_one" | grep -q 'not green; nothing merged' && ! printf '%s' "$hv_one" | grep -q 'ran:' && echo yes)"
bc_tab=$(printf '\t')
eq "a closed batch names the job that really failed" "yes" "$(batch_closed_say "checks${bc_tab}failure
tests (web)${bc_tab}cancelled
CI passed${bc_tab}failure" | grep -q 'failed in: checks\.' && echo yes)"
bc_stopped=$(batch_closed_say "checks${bc_tab}cancelled
tests (web)${bc_tab}cancelled
CI passed${bc_tab}failure")
eq "a batch whose checks were only stopped is never called not green" "yes" "$(printf '%s' "$bc_stopped" | grep -q 'were stopped' && ! printf '%s' "$bc_stopped" | grep -qi 'not green' && echo yes)"
eq "the queue loads the halving module and the batch's red path calls it" "1 1" "$(grep -c 'queue/halve.sh' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'batch_red "\$branch" "\$carried" "\$dropped"' "$root/templates/scripts/ci/queue/batch.sh")"
# #3117: the queue's real main_red_issue (not the mocks above) does not
# treat main as red when the newest commit's newest finished full check
# already passed, even while an open ci-red issue still names it: two full
# checks of one commit finished in either order, and the one that opened
# the issue was not always the one that finished last.
mri_dir=$(mktemp -d); mkdir -p "$mri_dir/bin"
cat > "$mri_dir/bin/git" <<'MRIGIT'
#!/bin/sh
case "$*" in
  *"rev-parse -q --verify origin/main"*) echo "${MRI_SHA:-c0ffee1}" ;;
  *) exit 1 ;;
esac
MRIGIT
chmod +x "$mri_dir/bin/git"
cat > "$mri_dir/bin/gh" <<'MRIGH'
#!/bin/sh
case "$*" in
  *"issues?labels=ci-red&state=open"*) printf '%s\n' "${MRI_ISSUE:-}" ;;
  *"runs?head_sha=${MRI_SHA:-c0ffee1}"*)
    # #7259: GitHub answers with an object, { total_count, workflow_runs }; the queue's own filter is run by jq when it is installed.
    if command -v jq >/dev/null 2>&1; then
      # The filter is the argument after --jq. MRI_GREEN=true with no answer given is one passed run.
      filter=""
      while [ $# -gt 1 ]; do [ "$1" != --jq ] || filter=$2; shift; done
      runs=${MRI_RUNS:-}
      if [ -z "$runs" ]; then
        runs='{"total_count":0,"workflow_runs":[]}'
        [ "${MRI_GREEN:-false}" != true ] || runs='{"total_count":1,"workflow_runs":[{"status":"completed","conclusion":"success","created_at":"2027-01-01T01:00:00Z"}]}'
      fi
      printf '%s\n' "$runs" | jq -r "$filter"
    else printf '%s\n' "${MRI_GREEN:-false}"; fi ;;
esac
MRIGH
chmod +x "$mri_dir/bin/gh"
mri_run() { ( . "$root/templates/scripts/ci/queue/halve.sh"; base=main; PATH="$mri_dir/bin:$PATH" main_red_issue ); }
eq "no open issue: not red" "" "$(MRI_ISSUE= mri_run)"
eq "an open issue, and the newest commit's newest full check has not passed: still red" "88" "$(MRI_ISSUE=88 MRI_GREEN=false mri_run)"
eq "an open issue, but the newest commit already has a passing full check: not red, though the label is still open" "" "$(MRI_ISSUE=88 MRI_GREEN=true mri_run)"
mri_ok='{"total_count":2,"workflow_runs":[{"status":"completed","conclusion":"failure","created_at":"2027-01-01T01:00:00Z"},{"status":"completed","conclusion":"success","created_at":"2027-01-01T01:05:00Z"}]}'
mri_bad='{"total_count":2,"workflow_runs":[{"status":"completed","conclusion":"success","created_at":"2027-01-01T01:00:00Z"},{"status":"completed","conclusion":"failure","created_at":"2027-01-01T01:05:00Z"}]}'
mri_wait='{"total_count":1,"workflow_runs":[{"status":"in_progress","conclusion":null,"created_at":"2027-01-01T01:05:00Z"}]}'
eq "the filter reads workflow_runs, not the answer as a list" "1 0" "$(grep -c 'jq .\[\.workflow_runs\[\]' "$root/templates/scripts/ci/queue/halve.sh") $(grep -c '\[\.\[\] | select' "$root/templates/scripts/ci/queue/halve.sh")"
eq "the project's queue and the plugin's copy read it the same way" "same" "$(cmp -s "$root/templates/scripts/ci/queue/halve.sh" "$root/../scripts/ci/queue/halve.sh" && echo same || echo differ)"
if command -v jq >/dev/null 2>&1; then
  eq "GitHub's own shape, newest finished run passed after an older red one: not red" "" "$(MRI_ISSUE=88 MRI_RUNS="$mri_ok" mri_run)"
  eq "GitHub's own shape, newest finished run red after an older green one: still red" "88" "$(MRI_ISSUE=88 MRI_RUNS="$mri_bad" mri_run)"
  eq "GitHub's own shape, the only run still going: still red" "88" "$(MRI_ISSUE=88 MRI_RUNS="$mri_wait" mri_run)"
  eq "GitHub's own shape, no run on the commit: still red" "88" "$(MRI_ISSUE=88 mri_run)"
fi
rm -rf "$mri_dir"
eq "the plugin's template copies of the gate match the project's" "same same" "$(cmp -s "$root/templates/scripts/ci/gate-lib.sh" "$root/../scripts/ci/gate-lib.sh" && echo same || echo differ) $(cmp -s "$root/templates/scripts/ci/gate.sh" "$root/../scripts/ci/gate.sh" && echo same || echo differ)"


# #4146: a run the line started for one change is never main's own check.
# A fake gh serves three runs of main, newest first: a change's line run that
# failed (its dispatched job ran, its tests were skipped), main's own passed run.
ln_dir=$(mktemp -d); mkdir -p "$ln_dir/bin"
cat > "$ln_dir/bin/gate-gh" <<'F'
#!/bin/sh
# usage: gh api URL --jq FILTER; run lists and job lists come from the case below
case "$2" in
  *"/runs?"*) printf '903\tc3\tfailure\t2026-12-05T10:03:00Z\n902\tb2\tsuccess\t2026-12-05T10:00:00Z\n' ;;
  */runs/903/jobs*) echo "${LINE_KIND:-line}" ;;
  */runs/902/jobs*) echo yes ;;
esac
F
cp "$ln_dir/bin/gate-gh" "$ln_dir/bin/gh"; chmod +x "$ln_dir/bin/gh"
ln_last() { PATH="$ln_dir/bin:$PATH" sh "$root/templates/scripts/ci/gate.sh" "$@" 2>/dev/null; }
eq "a failed run the line started is not main's last gate" "b2	success	$(date -u -d 2026-12-05T10:00:00Z +%s)" "$(ln_last last)"
eq "the same run without the line's job still reads red (the filter is the only difference)" "c3	failure	$(date -u -d 2026-12-05T10:03:00Z +%s)" "$(LINE_KIND=yes ln_last last)"
eq "main's why and early-red ignore the line's run" "" "$(ln_last why)$(ln_last early-red)"
eq "the project's gate and the plugin's copy both skip the line's run" "1 1" "$(grep -c 'ran" != line \] || continue' "$root/templates/scripts/ci/gate.sh") $(grep -c 'ran" != line \] || continue' "$root/../scripts/ci/gate.sh")"
rm -rf "$ln_dir"
# #6021: main's last full check is found however many one-change runs finished after it. A stand-in gh serves the run
# list a hundred to a page, as jq would print it: 130 runs for one change, then main's own passed run on the second page.
mn_dir=$(mktemp -d); mkdir -p "$mn_dir/bin"
cat > "$mn_dir/bin/gh" <<'F'
#!/bin/sh
printf '%s\n' "$2" >> "$MN_DIR/calls"
row() { printf '%s\t%s\tsuccess\t2026-12-24T20:00:00Z\t%s\n' "$1" "$2" "$3"; }
lines() { i=0; while [ "$i" -lt "$1" ]; do row "$((1000 + i))" herbs line; i=$((i + 1)); done; }
case "$2" in
  *"/runs?"*"&page=1") lines 100 ;;
  *"/runs?"*"&page=2") lines 30; row 902 "${MN_SHA:-beds}" main; row 901 beds main ;;
  */runs/902/jobs*) echo yes ;;
esac
F
chmod +x "$mn_dir/bin/gh"
mn_gate() { : > "$mn_dir/calls"; MN_DIR="$mn_dir" PATH="$mn_dir/bin:$PATH" sh "$root/templates/scripts/ci/gate.sh" "$@" 2>/dev/null; }
eq "a full check followed by 130 one-change runs is still main's last check" "beds	success	$(date -u -d 2026-12-24T20:00:00Z +%s)" "$(mn_gate last)"
eq "...found in three calls: two pages of runs and the jobs of the one full check, none for a one-change run" "3" "$(grep -c . "$mn_dir/calls")"
# Fifty runs that can be a full check are read at most, and a list that ends is not asked for again.
cat > "$mn_dir/bin/gh" <<'F'
#!/bin/sh
printf '%s\n' "$2" >> "$MN_DIR/calls"
case "$2" in
  *"/runs?"*) i=0; while [ "$i" -lt "$MN_RUNS" ]; do printf '%s\tbeds\tsuccess\t2026-12-24T20:00:00Z\tmain\n' "$((1000 + i))"; i=$((i + 1)); done ;;
  *) echo no ;;
esac
F
eq "at most fifty runs that can be a full check have their jobs read" "51" "$(MN_RUNS=100 mn_gate last >/dev/null; grep -c . "$mn_dir/calls")"
eq "a list shorter than a page is the last one asked for" "4" "$(MN_RUNS=3 mn_gate last >/dev/null; grep -c . "$mn_dir/calls")"
rm -rf "$mn_dir"
# The two-hourly backstop: it checks main whenever main moved, however lately, and never stands aside for waiting pull requests.
eq "a backstop with no quiet time runs on a main that moved a minute ago, and still not on one that has not moved" "run skip: main has not moved since the last gate" "$(gate_decide b7e1garden a3c9beds $((gt_now - 60)) $gt_now 0 schedule) $(gate_decide c4d2sensors c4d2sensors $((gt_now - 60)) $gt_now 0 schedule)"
gt_ci=$root/templates/.github/workflows/ci.yml
eq "the backstop's schedule line and the name the gate compares it with are the same text, in the plugin's workflow and in this project's" "1 1 1 1" "$(grep -c "^    - cron: '15 \*/2 \* \* \*'" "$gt_ci") $(grep -c "^  GATE_BACKSTOP_CRON: '15 \*/2 \* \* \*'" "$gt_ci") $(grep -c "^    - cron: '15 \*/2 \* \* \*'" "$root/../.github/workflows/ci.yml") $(grep -c "^  GATE_BACKSTOP_CRON: '15 \*/2 \* \* \*'" "$root/../.github/workflows/ci.yml")"
eq "the gate reads the backstop for its quiet time and for standing aside" "1 1" "$(grep -c '"$GATE_SCHEDULE" != "${GATE_BACKSTOP_CRON:-}" \] || quiet=0' "$root/templates/scripts/ci/gate.sh") $(grep -c '"$GATE_SCHEDULE" != "$GATE_BACKSTOP_CRON"' "$gt_ci")"
# A project whose main test job has another name is still read as tested.
eq "the tests job is named tests unless the project says otherwise" "tests" "$(unset GATE_TESTS_JOB; here=/nonexistent; gate_tests_job)"
eq "a project names its own test job in the environment" "checks" "$(GATE_TESTS_JOB=checks gate_tests_job)"
gt_dir=$(mktemp -d); printf 'verify\r\n' > "$gt_dir/tests-job.txt"
eq "or in a file beside the gate" "verify" "$(unset GATE_TESTS_JOB; here=$gt_dir; gate_tests_job)"
eq "the gate and the red report read the job name, never the word tests" "0 0" "$(grep -c 'startswith("tests")' "$root/templates/scripts/ci/gate.sh") $(grep -c 'startswith("tests")' "$root/templates/scripts/ci/report-red.sh")"

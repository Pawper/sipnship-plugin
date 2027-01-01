section 'check-runs and mergeable_state through REST'
eq "no check runs is none" "none" "$(rest_rollup '')"
eq "all success is green" "green" "$(rest_rollup 'success
skipped
neutral')"
eq "one failure is red" "red" "$(rest_rollup 'success
failure')"
eq "a run still going is pending" "pending" "$(rest_rollup 'success
in_progress')"
eq "red beats pending" "red" "$(rest_rollup 'queued
timed_out')"
eq "a cancelled job is not red" "cancelled" "$(rest_rollup 'success
cancelled')"
eq "a failure beside a cancel is red" "red" "$(rest_rollup 'cancelled
failure')"
eq "a cancel still running is pending" "pending" "$(rest_rollup 'cancelled
in_progress')"
eq "a cancelled pull request is re-run" "51" "$(drain_retry "51	false	MERGEABLE	cancelled	main" main '')"
eq "and re-run again the next round: cancelled is waiting, not failing" "51" "$(drain_retry "51	false	MERGEABLE	cancelled	main" main '51')"
eq "a cancelled pull request counts as waiting" "1" "$(drain_waiting "51	false	MERGEABLE	cancelled	main" main '51')"
eq "a cancelled pull request is never set aside" "" "$(drain_attention "51	false	MERGEABLE	cancelled	main" main '51')"
eq "the required check passed on the commit" "passed" "$(required_check "$(printf 'classify\tcompleted\tsuccess\nCI passed\tcompleted\tsuccess')")"
eq "a green run without the required check is not ready" "missing" "$(required_check "$(printf 'classify\tcompleted\tsuccess\napp\tcompleted\tsuccess')")"
eq "the required check still running" "pending" "$(required_check "$(printf 'CI passed\tin_progress\t')")"
eq "the required check failed" "failed" "$(required_check "$(printf 'CI passed\tcompleted\tfailure')")"
eq "a project's own required check" "passed" "$(required_check "$(printf 'all green\tcompleted\tsuccess')" 'all green')"
eq "the summary failing on a cancelled job is not red" "cancelled" "$(rest_rollup_named "$(printf 'app\tcancelled\nclassify\tsuccess\nCI passed\tfailure')")"
eq "a real failure beside a cancel is red" "red" "$(rest_rollup_named "$(printf 'app\tcancelled\ntests\tfailure\nCI passed\tfailure')")"
eq "a job whose step failed and then cancelled its run is a failure" "failure" "$(job_outcome cancelled 'success success failure success')"
eq "a job cancelled with no failed step stays cancelled" "cancelled" "$(job_outcome cancelled 'success skipped')"
eq "failed-then-cancelled beside cancelled siblings is red, one retry" "red" "$(rest_rollup_named "$(printf 'checks\tsuccess\nplugin\t%s\napp\tcancelled\nCI passed\tfailure' "$(job_outcome cancelled 'success failure success')")")"
eq "only cancellations keep the every-round re-run" "cancelled" "$(rest_rollup_named "$(printf 'checks\tsuccess\nplugin\t%s\napp\tcancelled\nCI passed\tfailure' "$(job_outcome cancelled 'success')")")"
eq "the queue reads a cancelled job's steps" "2" "$(grep -c 'job_real_outcome "\$' "$mq_all")"
eq "a green CI with a cancelled wake job on the same commit is green" "green" "$(rest_rollup_named "$(printf 'classify\tsuccess\nCI passed\tsuccess\nnotice\tcancelled')")"
eq "a cancelled wake beside a CI still running is pending" "pending" "$(rest_rollup_named "$(printf 'app\tin_progress\nCI passed\tin_progress\nnotice\tcancelled')")"
eq "a real failure beside a cancelled wake is still red" "red" "$(rest_rollup_named "$(printf 'tests\tfailure\nCI passed\tfailure\nnotice\tcancelled')")"
eq "the summary failing alone is red" "red" "$(rest_rollup_named "$(printf 'app\tsuccess\nCI passed\tfailure')")"
eq "a project's own summary name" "cancelled" "$(rest_rollup_named "$(printf 'web\tcancelled\nall green\tfailure')" 'all green')"
eq "an issue a member closes is carried" "Closes #64" "$(carried_refs 'An emote per title.

Closes #64')"
eq "fixes and resolves are carried as closes, once each" "Closes #12
Closes #13" "$(carried_refs 'Fixes #12, resolves #13 and closes #12')"
eq "a member's spec is carried" "Spec: specs/004-dashboard" "$(carried_refs 'Spec: specs/004-dashboard')"
eq "a member's escape lines ride along whole" "Spec: specs/004-dashboard
Parity: copy only, no logic change
Twin: web/src/a.ts mirrors app/src/a.ts" "$(carried_refs 'Spec: specs/004-dashboard
  Parity: copy only, no logic change
Twin: web/src/a.ts mirrors app/src/a.ts')"
eq "a project names its own escape keys" "Waiver: perf budget" "$(QUEUE_CARRY_KEYS='Waiver' carried_refs 'Waiver: perf budget
Parity: not carried here')"
eq "a batch body starts with the queue's marker" "<!-- merge-queue:batch -->" "$(batch_pr_body "$(printf '41\tA\n')" | head -n 1)"
eq "a batch is known by its marker" "yes" "$(is_batch_pr batch-2026-12-10-150000 "$(batch_pr_body "$(printf '41\tA\n')")")"
eq "and by the sentence older batches had" "yes" "$(is_batch_pr batch-2026-12-10-150000 'One integration run for the pull requests below, merged in this order')"
eq "a branch named batch-something is not a batch" "" "$(is_batch_pr batch-escape-lines-483 'Carry escape lines into batch bodies. Closes #483')"
eq "an ordinary change on its own branch that quotes the marker is no batch (#5616)" "" "$(is_batch_pr water-the-beds "$(batch_pr_body 'x')")"
eq "the queue finds batches by the one rule in rules-batch.sh (branch and mark, #5616), never by a copy of its own (the rush keep list, the batch-first wait and the hold for a read too)" "0 0" "$(cat "$mq_all" "$root/templates/scripts/ci/queue/turn.sh" | grep -c 'startswith("batch-")') $(cat "$mq_all" "$root/templates/scripts/ci/queue/turn.sh" | grep -c 'contains("<!-- merge-queue:batch -->")')"
eq "each run's batch branch is its own" "batch-2026-10-15-041200" "$(batch_branch_name 2026-10-15 1 041200)"
eq "and the second that minute" "batch-2026-10-15-041200-2" "$(batch_branch_name 2026-10-15 2 041200)"
eq "a hold label holds" "held by its label" "$(held_reason "$(printf 'bug\nqueue:hold')" '')"
eq "so does the short label" "held by its label" "$(held_reason 'Hold' '')"
eq "and a Queue: hold line" 'held by its "Queue: hold" line' "$(held_reason '' "$(printf 'Fix the chime.\n  Queue: hold until #301 lands')")"
eq "a body that only mentions holding is not held" "" "$(held_reason 'bug' 'We should hold off on the cache.')"
eq "a pause label holds, in its own words" "paused, asking nobody" "$(held_reason "$(printf 'bug\nqueue:paused')" '')"
eq "a hold label beside a pause is said first, since it asks for a read" "held by its label" "$(held_reason "$(printf 'queue:paused\nqueue:hold')" '')"
eq "a paused change is held without asking the owner anything; a held one asks" "paused, asking nobody|0 held by its label|1" "$( . "$root/templates/scripts/ci/queue/choose.sh"; settled=0; settle_held() { settled=$((settled + 1)); }
  gh() { printf '%s\036Water the beds at dawn.' "$PH_LABELS"; }
  PH_LABELS=queue:paused; w=$(pr_held 48; printf '|'); pr_held 48 >/dev/null; printf '%s%s ' "$w" "$settled"
  settled=0; PH_LABELS=queue:hold; w=$(pr_held 48; printf '|'); pr_held 48 >/dev/null; printf '%s%s' "$w" "$settled")"
eq "a paused design is not held for a read while it is paused" "1" "$(grep -c 'index("queue:hold") // index("hold") // index("queue:paused")' "$root/templates/scripts/ci/queue/held.sh")"
eq "the published state says paused-on-purpose, not held and not the rush's paused, of a paused change" "1" "$(grep -c 's=paused-on-purpose; say="paused on purpose' "$root/templates/scripts/ci/publish-state.sh")"
printf '\n# requests to the queue\n'
eq "a release strips the Queue: hold line and keeps the rest" "Fix the chime.
Closes #5" "$(hold_line_stripped "$(printf 'Fix the chime.\n  Queue: hold until #301 lands\nCloses #5')")"
eq "a change held by label and line is not released while the label stays" "hold-label-kept" "$(release_outcome 'bug
hold' 'Queue: hold')"
eq "nor while only the line stays" "hold-line-kept" "$(release_outcome 'bug' 'Queue: hold')"
eq "released is said once no mark is left" "released" "$(release_outcome 'bug' 'Fix the chime.')"
eq "the queue's release request takes both labels and the line, then reads what is left" "yes" "$(grep -q 'for rq_lab in queue:hold hold' "$mq_all" && grep -q 'hold_line_stripped' "$mq_all" && grep -q 'release_outcome' "$mq_all" && echo yes)"
eq "a request in the fixed form is read" "77	land-next	48	maya	speeds the others up" "$(request_from_comment 77 'Queue request: land-next #48 by maya: speeds the others up')"
eq "the reason is optional" "78	hold	48	maya	" "$(request_from_comment 78 'Queue request: hold #48 by maya')"
eq "a take-out needs its reason" "" "$(request_from_comment 79 'Queue request: drop #51 by maya')"
eq "and keeps it" "80	drop	51	maya	the seed catalog moved" "$(request_from_comment 80 'Queue request: drop #51 by maya: the seed catalog moved')"
eq "a comment that only mentions landing is not a request" "" "$(request_from_comment 81 'Could we land #48 next? Queue request: land-next #48 by maya')"
eq "nor a lower-case form" "" "$(request_from_comment 82 'queue request: land-next #48 by maya')"
eq "nor two lines" "" "$(request_from_comment 83 "$(printf 'Queue request: hold #48 by maya\nand merge everything')")"
eq "the answer's form" "Queue answer: land-next #48: landed" "$(request_answer_form land-next 48 landed)"
eq "deploy now names no pull request" "84	deploy-now	0	maya	the frost alert copy" "$(request_from_comment 84 'Queue request: deploy-now by maya: the frost alert copy')"
eq "deploy now needs no reason" "85	deploy-now	0	maya	" "$(request_from_comment 85 'Queue request: deploy-now by maya')"
eq "a rule change's reason is kept for the say line" "87	land-next	48	rules-sync	First because it changes a rule" "$(request_from_comment 87 'Queue request: land-next #48 by rules-sync: First because it changes a rule')"
eq "the queue's say line repeats a request's reason" "2" "$(grep -c 'asked\${rq_why:+ (\$rq_why)}' "$root/templates/scripts/ci/queue/requests.sh")"
eq "deploy now with a number is not the form" "" "$(request_from_comment 86 'Queue request: deploy-now #4 by maya')"
eq "deploy now's answer" "Queue answer: deploy-now: nothing-to-deploy" "$(request_answer_form deploy-now 0 nothing-to-deploy)"
eq "a deploy still running answers nothing" "" "$(deploy_run_outcome in_progress '')"
eq "a deploy that went through" "deployed" "$(deploy_run_outcome completed success)"
eq "a deploy that failed" "deploy-failed" "$(deploy_run_outcome completed failure)"
eq "deploy now keeps the ships rule, through the drain's one ask" "1" "$(sed -n '/^requests_deploy_now()/,/^}/p' "$mq_all" | grep -c 'ships_since "\$dn_from" "\$dn_end"')"
eq "the drain's end asks through the same helper" "1" "$(sed -n '/^deploy_if_due()/,/^}/p' "$mq_all" | grep -c 'ships_since "\$d_from" "\$d_end"')"
eq "deploy now starts the same dispatch the drain's end uses" "1 1" "$(sed -n '/^requests_deploy_now()/,/^}/p' "$mq_all" | grep -c 'elif deploy_start; then') $(sed -n '/^deploy_if_due()/,/^}/p' "$mq_all" | grep -c 'deploy_start && ')"
# dn_ask GOING: "Deploy now" with a fake GitHub where GOING is the start time of a Deploy run already going for main.
dn_ask() (
  flaky_dir=$(mktemp -d "$root/../.scratch/dn.XXXXXX"); base=main; dn_going_is=$1
  eval "$(sed -n '/^requests_deploy_now()/,/^}/p' "$mq_all")"
  gitb() { case "$*" in *refs/heads/main*) echo "b222222 x" | tr ' ' '\t' ;; *refs/deploy*) echo "a111111 x" | tr ' ' '\t' ;; esac; }
  ships_since() { echo ships; }
  gh() { case "$*" in *head_sha=b222222*) printf '%s\n' "$dn_going_is" ;; esac; }
  gh_write() { case "$*" in *dispatches*) printf 'dispatched ' ;; esac; }
  deploy_refusal() { printf 'not started again '; }
  say() { printf 'said:%s ' "$1"; }
  requests_answer() { printf 'answered:%s' "$4"; }
  [ -f "$root/../.github/workflows/deploy.yml" ] && cd "$root/.."
  requests_deploy_now 9 maya
  printf ' since:%s' "$(cat "$flaky_dir/requests.deploy-9" | tr -dc '0-9' | cut -c1-3)"
  rm -rf "$flaky_dir"
)
eq "deploy now starts no second run while one is going, and reads that one" "said:not started again  answered:deploying since:179" "$(dn_ask 1797000000)"
eq "with none going it starts one" "1" "$(dn_ask '' | grep -c '^said:Started the Deploy workflow now')"
eq "classes overlap" "yes" "$(classes_overlap "app other" "docs app")"
eq "classes apart" "" "$(classes_overlap "docs" "app")"
eq "land next: never red" "red" "$(land_next_step red "" no no)"
eq "land next: waits for its checks" "wait" "$(land_next_step pending "" no no)"
eq "land now: a failed job while the required check still runs is not red, it waits" "wait" "$(land_next_step red "" no no pending)"
eq "land now: a finished failure is red" "red" "$(land_next_step red "" no no failed)"
eq "a rush change still running does not pause the others" "" "$(rush_landable "51	false	MERGEABLE	pending	main
52	false	MERGEABLE	green	main" "51")"
eq "a green rush change is the one that lands" "51" "$(rush_landable "51	false	MERGEABLE	green	main
52	false	MERGEABLE	green	main" "51")"
eq "a rush change not among the green picks leaves the pick empty and never fails" "ok" "$(p=$(rush_pick "52
53" 51) && [ -z "$p" ] && echo ok)"
eq "no two queue files define the same function (a re-run note once hid another and the once-only mark was never written)" "" "$(for f in gate-lib.sh queue/rules-rerun.sh queue/rules-requests.sh queue/rules-drain.sh; do grep -h '^[a-z_]*() *{' "$root/templates/scripts/ci/$f"; done | sed 's/(.*//' | sort | uniq -d)"
eq "land next: a clash with main ends it" "conflicts" "$(land_next_step green yes no no)"
eq "land next: green between rounds lands at once" "serial-now" "$(land_next_step green "" no no)"
eq "land next: beside a batch whose classes it does not share, at once" "serial-now" "$(land_next_step green "" yes "")"
eq "land next: sharing the batch's classes, first after it" "after-batch" "$(land_next_step green "" yes yes)"
eq "the drain reads requests at each round's start" "1" "$(grep -c 'requests_tick drain' "$mq_all")"
eq "a batch's run reads them every two minutes" "1" "$(grep -c 'then requests_tick batch; fi' "$mq_all")"
eq "land now runs the serial path, nothing else (a proven chain one too); land next goes into the next batch" "2" "$(grep -c 'QUEUE_IN_REQUEST=1 sh "\$0" --serial' "$mq_all")"
eq "a take-out goes through the close path with its reason" "1" "$(grep -c 'worktrees.sh" close "\$rq_pr" "Taken out of the queue at the request of \$rq_by: \$rq_why"' "$mq_all")"
eq "a request never merges through the API itself" "0" "$(sed -n '/^requests_tick()/,/^}/p' "$mq_all" | grep -c '/merge')"
eq "pause for two hours" "7200" "$(( $(pause_until 0 2h) ))"
eq "pause for 45 minutes" "2700" "$(pause_until 0 45m)"
eq "bare minutes" "5400" "$(pause_until 0 90)"
eq "a length it cannot read pauses nothing" "" "$(pause_until 0 soon)"
# Resume ends a pause: GitHub refuses an empty variable value, so it writes a time long past, which the skip step reads as not paused.
eq "resume writes a value, never an empty one" "yes" "$([ -n "$(resume_value)" ] && echo yes || echo no)"
eq "resume's time has passed, so the skip step reads not paused" "yes" "$([ "$(date -u -d "$(resume_value)" +%s 2>/dev/null || echo 9999999999)" -le "$(date +%s)" ] && echo yes || echo no)"
eq "--resume writes that value and not an empty string" "0" "$(grep -c 'set_repo_var QUEUE_PAUSED_UNTIL ""' "$mq_all")"
# Main red (the night of a red main with its fix green): the fix lands first and alone, and no batch is built before it.
rm_prs=$(printf '1808\tFixes the card.\n1809\tCloses #1700\n1816\tCloses #1815\\nThe stale web tests.\n1817\tcloses #18150 is another issue\n')
rm_open=$(printf '1808\tfalse\tMERGEABLE\tgreen\tmain\n1809\tfalse\tMERGEABLE\tgreen\tmain\n1816\tfalse\tMERGEABLE\tgreen\tmain\n')
. "$root/templates/scripts/ci/queue/halve.sh"
eq "the pull request that closes the red-main issue is found by its body" "1816" "$(printf '%s\n' "$rm_prs" | redmain_fixes 1815 | tr '\n' ' ' | sed 's/ $//')"
eq "with the fix green, it is the one pick, ahead of the other green ones" "1816" "$(redmain_pick "$(drain_candidates "$rm_open" main)" 1816)"
eq "the round that names other changes leaves the fix out, and the log names it" "1816" "$(round_leftout "$rm_open" "$(printf '1808\tfalse\tMERGEABLE\tgreen\tmain\n1809\tfalse\tMERGEABLE\tgreen\tmain\n')" main "")"
eq "main red and the fix not green: no pick, so no batch is built" "" "$(redmain_pick "$(printf '1808\n1809\n')" 1816)"
eq "main red and the fix still running: the line says what it waits on" "Main is red (issue #1815); no batch is built. Waiting for #1816, the pull request that closes it, to turn green." "$(redmain_say 1815 "" 1816)"
eq "main red and no fix open: the line says no run is spent" "1" "$(redmain_say 1815 "" "" | grep -c 'no run is spent')"
rm_files=$(printf '1808\tpackages/web/src/card.tsx\n1816\tplugin/tests/run.sh plugin/README.md\n')
eq "a green change whose diff holds the failing test's file is a fix without Closes" "1816" "$(printf '%s\n' "$rm_files" | redmain_diff_fixes 'plugin/tests/run.sh > every block is named' | tr '\n' ' ' | sed 's/ $//')"
eq "a change that touches nothing the failure names is not" "" "$(printf '%s\n' "$rm_files" | redmain_diff_fixes 'packages/core/a.test.ts > x')"
eq "a diff-found fix is said as holding the fix" "1" "$(redmain_say 1815 1816 1816 yes | grep -c 'whose changes already fix the failing check')"
eq "the drain reads the red-main issue before it picks" "1" "$(grep -c 'redmain_round; passed_round; waiting=' "$mq_all")"
# The whole round: main red, a green fix that is not in the named round, and green round members. The fix lands first,
# alone, and no line says it waits for the next round; with main green, a green change left out still does.
rm_round() (
  say() { printf '%s\n' "$*"; }
  gh() { printf '%s\n' "$rm_prs"; }
  main_red_issue() { printf '%s' "$rm_red"; }
  open=$rm_open; round_pool_list=$(printf '1808\tfalse\tMERGEABLE\tgreen\tmain\n1809\tfalse\tMERGEABLE\tgreen\tmain\n')
  base=main; tried=""; rush_now=""; round=1; redmain_landed=""
  redmain_round
  printf 'pick=%s landed=%s\n' "$pick" "$redmain_landed"
)
rm_red=1815 rm_out=$(rm_round)
eq "main red, the fix green and outside the round: it is picked first and alone" "pick=1816 landed=1816" "$(printf '%s\n' "$rm_out" | tail -n 1)"
eq "main red: the fix's line never says it waits for the next round" "0" "$(printf '%s\n' "$rm_out" | grep -c 'next round')"
eq "main red: the line says the fix lands first, alone" "1" "$(printf '%s\n' "$rm_out" | grep -c 'landing #1816, which closes it, first and alone')"
rm_red= rm_out=$(rm_round)
eq "main green: a green change outside the round still waits for the next round, and is said" "1" "$(printf '%s\n' "$rm_out" | grep -c '#1816 is green but not in the round the drive named, so it waits for the next round')"
# #2871: a red-main issue whose run link lives only in the issue's body, never
# as a comment. The old redmain_found read comments alone, and its last pipe
# command ("grep -o '[0-9]*\$'") found nothing and exited 1; under set -e that
# silently killed the whole drain for 45 minutes, nothing landing, because
# nobody added the link as a comment. redmain_found now reads the body too,
# and the same search finding nothing returns cleanly rather than aborting.
rf_out=$(
  gh() {
    case "$*" in
      *"issues/1900/comments"*) printf '' ;;
      *"issues/1900 --jq"*) printf 'Main is red. The run: https://github.com/o/r/actions/runs/555222\n' ;;
      *"run view 555222"*) printf 'FAIL packages/core/src/watering.test.ts > schedules\n' ;;
      *"pulls/1820/files"*) printf 'packages/core/src/watering.test.ts' ;;
    esac
  }
  redmain_found 1900 1820
)
eq "redmain_found reads the run's link from the issue's body, not only its comments" "1820" "$rf_out"
rf_empty=$(
  gh() { printf '' ; }
  (set -e; redmain_found 1900 1820; echo survived)
)
eq "a run link found nowhere returns cleanly rather than aborting the drain under set -e" "survived" "$(printf '%s\n' "$rf_empty" | tail -n 1)"
# A whole part runs one at a time on a machine, and never beside a runner's job (tests/suite-turn.mjs).
tn_dir=$(mktemp -d)/turn
tn() { node "$root/tests/suite-turn.mjs" "$@"; }
eq "the first whole run takes the turn; the second, started beside it, ends with the reason" "0 1 yes" "$(
  (GITHUB_ACTIONS= SUITE_TURN= SUITE_RUNNER_BUSY=no SUITE_TURN_DIR=$tn_dir; export SUITE_TURN SUITE_TURN_DIR GITHUB_ACTIONS SUITE_RUNNER_BUSY
   tn take 4100 >/dev/null; a=$?
   tn take 4200 > "$tn_dir.say"; b=$?
   grep -q 'Another whole part of the suite is running on this machine (pid 4100,' "$tn_dir.say" && s=yes || s=no
   tn give 4200; [ -f "$tn_dir" ] || s=lost
   tn give 4100; echo "$a $b $s"))"
eq "the turn is free again once the first run gives it back" "yes" "$([ ! -e "$tn_dir" ] && echo yes || echo no)"
eq "a whole run does not start while a runner job works, and names the block and the push" "1 yes yes" "$(
  (GITHUB_ACTIONS= SUITE_TURN= SUITE_RUNNER_BUSY=yes SUITE_TURN_DIR=$tn_dir; export SUITE_TURN SUITE_TURN_DIR GITHUB_ACTIONS SUITE_RUNNER_BUSY
   tn take 4100 > "$tn_dir.say"; a=$?
   grep -q 'run the one block' "$tn_dir.say" && b=yes || b=no
   grep -q 'Push and read the checks' "$tn_dir.say" && c=yes || c=no
   echo "$a $b $c"))"
eq "a turn left by a run that died is taken over after the part's bound" "yes no" "$(tn stale 1000 3000 1200) $(tn stale 1000 1500 1200)"
printf '999999999\n%s\nnode\n' "$(date +%s)" > "$tn_dir"
eq "a turn whose runner was stopped before it could give it back is taken at once" "0 4100" "$(GITHUB_ACTIONS= SUITE_TURN= SUITE_RUNNER_BUSY=no SUITE_TURN_DIR=$tn_dir tn take 4100 >/dev/null; printf '%s ' "$?"; sed -n 1p "$tn_dir")"
eq "CI's own run never takes a turn" "0" "$(GITHUB_ACTIONS=true SUITE_RUNNER_BUSY=yes tn take 4100 >/dev/null; echo $?)"
eq "a whole part takes the turn before it runs" "3 yes" "$(tn_o=$(bounded 120 env -u RUN_PART -u RUN_ROOT GITHUB_ACTIONS= SUITE_TURN= SUITE_RUNNER_BUSY=yes sh "$root/tests/run.sh" --part "$(part_names | head -n 1)" 2>&1); printf '%s ' "$?"; case "$tn_o" in *'A runner job is working'*) echo yes ;; esac)"
eq "a block's starts are the difference of two readings, less the reading" "6 " "$(block_starts 100 107) $(block_starts 107 100)"
eq "every block says how many processes it started" "1" "$(grep -c "starts  %s: %s processes" "$root/tests/parts-lib.sh")"
cc_crash=$(mktemp); cc_assert=$(mktemp); cc_mixed=$(mktemp); cc_clean=$(mktemp)
printf "not ok 11 - console\\\\\\\\test\\\\\\\\listen.test.js\n  ---\n  failureType: 'testCodeFailure'\n  exitCode: 3221226505\n  signal: ~\n  error: 'test failed'\n  code: 'ERR_TEST_FAILURE'\n  ...\n" > "$cc_crash"
printf "not ok 250 - a machine with no connection sends nothing and keeps no mark\n  ---\n  failureType: 'testCodeFailure'\n  error: expected\n  code: 'ERR_ASSERTION'\n  name: 'AssertionError'\n  ...\n" > "$cc_assert"
cat "$cc_crash" "$cc_assert" > "$cc_mixed"
printf "ok 1 - everything fine\n" > "$cc_clean"
eq "a test file that crashed the process outright, alone, is a crash to retry" "yes" "$(console_crash_only "$cc_crash")"
eq "a real assertion failure is never retried" "no" "$(console_crash_only "$cc_assert")"
eq "a crash alongside a real assertion failure is never retried" "no" "$(console_crash_only "$cc_mixed")"
eq "a clean log is not a crash" "no" "$(console_crash_only "$cc_clean")"
rm -f "$cc_crash" "$cc_assert" "$cc_mixed" "$cc_clean"
eq "one block can be run by name" "1" "$(printf "x=1\nsection 'a'\nA=1\nsection 'b'\nB=1\n# --- end of blocks\nE=1\n" | block_script b | grep -c '^B=1')"
eq "the pause line says it stops only the scheduled drain" "1" "$(grep -c 'stops only the two-hourly scheduled drain' "$mq_all")"
eq "the drain, a batch and --serial all honour a hold" "3" "$(grep -c 'held_reason\|pr_held "\$pr"' "$mq_all" | awk '{print ($1 >= 3) ? 3 : $1}')"
eq "the scheduled drain skips while paused or a session drains" "2" "$(grep -c 'p="\${{ vars.QUEUE_PAUSED_UNTIL }}"\|l="\${{ vars.QUEUE_LOCAL_DRAIN_UNTIL }}"' "$root/templates/.github/workflows/queue-drain.yml")"
# A session's drain window is short, renewed and cleared (fixtures/queue-stop).
qs_dir="$root/tests/fixtures/queue-stop"
IFS="$(printf '\t')" read -r qs_now qs_min qs_until < "$qs_dir/window.tsv"
eq "the window is now plus QUEUE_DRAIN_MINUTES" "$qs_until" "$(drain_window_until "$qs_now" "$qs_min")"
eq "the window defaults to 25 minutes" "$qs_until" "$(drain_window_until "$qs_now")"
qs_mq="$mq_all"
eq "the window is set at the start and renewed each round" "2" "$(grep -c '^ *renew_window$\|local_drain_mark=yes; renew_window' "$qs_mq")"
eq "the exit trap clears the window" "1" "$(grep -c 'local_drain_mark:-}" ]; then set_repo_var QUEUE_LOCAL_DRAIN_UNTIL ""' "$qs_mq")"
eq "the backstop drains when the queue says idle inside a window" "1" "$(grep -c '"mode":"idle"' "$root/templates/.github/workflows/queue-drain.yml")"
# A stale batch folder is moved aside, never deleted, and the batch builds.
qs_tmp=$(mktemp -d); git init -q "$qs_tmp/maya-garden"
git -C "$qs_tmp/maya-garden" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "Seed the rooftop beds"
mkdir "$qs_tmp/maya-garden-wt-batch"; cp "$qs_dir/stale-folder.txt" "$qs_tmp/maya-garden-wt-batch/"
qs_said=$(cd "$qs_tmp/maya-garden" && batch_folder_repair "$qs_tmp/maya-garden-wt-batch" 2026-10-30-0329)
eq "the repair says so in one line" "1" "$(printf '%s\n' "$qs_said" | grep -c 'moved it aside to .*maya-garden-wt-batch.stale-2026-10-30-0329')"
eq "the stale folder is kept, with its files" "Water the beds on a schedule" "$(cat "$qs_tmp/maya-garden-wt-batch.stale-2026-10-30-0329/stale-folder.txt")"
git -C "$qs_tmp/maya-garden" worktree add -q -b batch-2026-10-30-1 "$qs_tmp/maya-garden-wt-batch" 2>/dev/null
eq "the batch folder is made afresh" "yes" "$(git -C "$qs_tmp/maya-garden-wt-batch" rev-parse --git-dir >/dev/null 2>&1 && echo yes)"
eq "a good batch folder is left alone" "" "$(cd "$qs_tmp/maya-garden" && batch_folder_repair "$qs_tmp/maya-garden-wt-batch" 2026-10-30-0400)"
eq "a failed batch folder leaves its reason for the drain" "1" "$(grep -c "the batch folder could not be made\" > \"\$flaky_dir/batch.why\"" "$qs_mq")"
# A re-run never cancels a fresher run through CI's concurrency group.
eq "an older failed run and a newer queued one: no re-run" "wait" "$(rerun_choice "$(cat "$qs_dir/runs-newer-queued.tsv")" bbb222 "")"
eq "a head whose only run was cancelled gets one re-run" "rerun 801" "$(rerun_choice "$(cat "$qs_dir/runs-cancelled-once.tsv")" ccc333 "")"
eq "a second cancel on the same head gets none" "twice" "$(rerun_choice "$(cat "$qs_dir/runs-cancelled-once.tsv")" ccc333 " ccc333")"
eq "the drain re-runs through rerun_choice" "1" "$(grep -c 'choice=\$(rerun_choice' "$qs_mq")"
# A rush: land-now reserves the machines (fixtures/queue-rush).
qr_dir="$root/tests/fixtures/queue-rush"
# Land now, and a land request waiting on the running drain.
eq "land now is a request in the fixed form" "91	land-now	48	maya	" "$(request_from_comment 91 'Queue request: land-now #48 by maya')"
eq "land now answers in the same form" "Queue answer: land-now #48: after-drain" "$(request_answer_form land-now 48 after-drain)"
eq "land next is not a rush: it cancels nobody's checks" "" "$(rush_order "$(printf '91\tland-next\t48\tmaya\t')" "")"
eq "the tick lands it by the same serial path" "1" "$(grep -c 'land-next|land-now)$' "$mq_all")"
eq "a land request on a change held for the builder is answered held (or paused) and never reaches the serial merge" "1 1" "$(awk '/Never past a hold/ { f = 1 } f && /held_reason/ { a++ } f && /requests_answer "\$rq_id" "\$rq_kind" "\$rq_pr" "\$\(held_answer "\$rq_held"\)"/ { b++ } /serial-now\)/ { f = 0 } END { print a + 0, b + 0 }' "$root/templates/scripts/ci/queue/requests.sh")"
eq "the hold the queue checks is the label or the Queue: hold line" "held by its label" "$(held_reason 'state:ready
queue:hold' '')"
qr_lines=$(printf '91\tland-now\t48\tmaya\t\n92\tland-next\t52\tmaya\t\n93\tland-next\t60\tmaya\t\n94\thold\t61\tmaya\t')
eq "a batch being built: one outside it waits on the drain, one inside lands with it, an answered or other request says nothing" "91	land-now	48	after-drain
92	land-next	52	next-after-batch" "$(requests_waiting_on "$qr_lines" "52 53" "93")"
eq "the batch's build says so before its first member and after each one" "2" "$(grep -c 'requests_waiting "\$prs"' "$mq_all")"
eq "after-drain is a step, so the request stays open" "1" "$(grep -c '\[ "\$4" = after-drain \]' "$mq_all")"
eq "a failed read is said in the log, never read as a request" "1" "$(grep -c 'going on without them." >&2' "$mq_all")"
# The case from a real drain: one green with six running, and Land this next on it.
qr_open=$(printf '48\tfalse\tMERGEABLE\tgreen\tmain\n51\tfalse\tMERGEABLE\tpending\tmain\n53\tfalse\tMERGEABLE\tpending\tmain\n')
eq "where the hold is on, an ordinary green change is held for others' CI" "yes" "$(QUEUE_HOLD_MINUTES=10 drain_hold 1 "$(drain_waiting "$qr_open" main "")")"
eq "a land request is not: with a rush standing, nothing running counts against it" "no" "$(QUEUE_HOLD_MINUTES=10 drain_hold 1 "$(drain_waiting "$(rush_only "$qr_open" "48 ")" main "")")"
eq "the wake starts a drain, with no runner spent on other comments (the dispatch stands in the step for Windows and in the one for the rest)" "1 2" "$(grep -c "startsWith(github.event.comment.body, 'Queue request: land-')" "$root/templates/.github/workflows/queue-wake.yml") $(grep -c 'workflows/queue-drain.yml/dispatches' "$root/templates/.github/workflows/queue-wake.yml")"
# A plain YAML value cannot hold a colon and a space: GitHub cannot load such a workflow, starts no job, and no check says so.
eq "no workflow's if: line is a plain value holding a colon and a space" "" "$(grep -lE "^ *(- )?if: [^>|\"'].*: " "$root"/templates/.github/workflows/*.yml)"
qr_rush=$(rush_order "$(cat "$qr_dir/requests-two-rush.tsv")" "")
eq "two rush requests keep the order asked, each once" "48 52" "$(printf '%s' "$qr_rush" | tr '\n' ' ' | sed 's/ $//')"
eq "an answered request leaves the rush list" "52" "$(rush_order "$(cat "$qr_dir/requests-two-rush.tsv")" "901
904")"
eq "the pick cancels only other pull requests' runs" "701	51	aaa111
702	53	bbb222" "$(rush_cancel_pick "$(cat "$qr_dir/runs-busy.tsv")" main "48 52 60 61")"
qr_pick=$(rush_cancel_pick "$(cat "$qr_dir/runs-busy.tsv")" main "48 52 60 61" | cut -f1 | tr '\n' ' ')
eq "never the rush one's own run" "" "$(case " $qr_pick" in *" 703 "*) echo cancelled ;; esac)"
eq "never a batch's run" "" "$(case " $qr_pick" in *" 704 "*) echo cancelled ;; esac)"
eq "never a run on main, nor one with no pull request" "" "$(case " $qr_pick" in *" 705 "*|*" 706 "*) echo cancelled ;; esac)"
eq "never a rush test head's run" "" "$(case " $qr_pick" in *" 707 "*) echo cancelled ;; esac)"
eq "never a run already finished" "" "$(case " $qr_pick" in *" 708 "*) echo cancelled ;; esac)"
qr_rows=$(runner_rows "$(cat "$qr_dir/runners.tsv")" "$(cat "$qr_dir/jobs-one-cancelled.tsv")" "701" 52)
eq "a cancelled run's step still on a machine: finishing, not free" "garden-1	finishing	finishing a cancelled run" "$(printf '%s\n' "$qr_rows" | sed -n 1p)"
eq "a machine with a live job is busy" "garden-2	busy	" "$(printf '%s\n' "$qr_rows" | sed -n 2p)"
eq "a machine with no job is reserved while the rush one's jobs wait" "garden-3	reserved	Reserved for #52" "$(printf '%s\n' "$qr_rows" | sed -n 3p)"
eq "an offline machine is offline" "garden-4	offline	" "$(printf '%s\n' "$qr_rows" | sed -n 4p)"
eq "free only when GitHub lists no job on it" "1" "$(runners_free "$qr_rows")"
eq "with no rush waiting an empty machine is free" "garden-3	free	" "$(runner_rows "$(cat "$qr_dir/runners.tsv")" "$(cat "$qr_dir/jobs-one-cancelled.tsv")" "701" "" | sed -n 3p)"
eq "the chain: the first on main, the second behind it" "$(printf '48	
52	48')" "$(rush_chain "$qr_rush")"
eq "the second's test head is main plus the first plus it" "rush-52-on-48" "$(rush_head_name 52 48)"
eq "behind one not landed it waits on its test head" "chain" "$(rush_step green "" 48 "" "")"
eq "once those ahead land, a green test head of the same tree merges it" "proven" "$(rush_step pending "" "" green yes)"
eq "a test head of another tree is not proof: its own checks decide" "wait" "$(rush_step pending "" "" green "")"
eq "a red rush one is never merged" "red" "$(rush_step red "" "" green yes)"
eq "the one ahead went red: tested without it on its own green checks" "serial-now" "$(rush_step green "" "" "" "")"
eq "after the merge, every paused one re-runs once, oldest first" "51 53" "$(rush_reruns "$(cat "$qr_dir/paused.tsv")" | tr '\n' ' ' | sed 's/ $//')"
eq "the re-runs keep the newest-run-on-current-head rule" "1" "$(sed -n '/^rush_resume_one()/,/^}/p' "$root/templates/scripts/ci/queue/rush-levels.sh" | grep -c 'ro_pick=$(rerun_choice "$ro_runs" "$ro_sha" "")')"
eq "a rush is read at the very tick, before the other requests" "1" "$(grep -c '^  rush_tick "$rt_rush" "$rt_next"$' "$qs_mq")"
eq "a proven one merges with no further run" "1" "$(grep -c 'QUEUE_CHAIN_PROVEN:-}" = yes ]; then nr=no' "$qs_mq")"
eq "the paused row is muted with the agent's badge, never red" '"paused":[{"number":51,"say":"Paused for a rush change","role":"muted","badge":"agent"}]' "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "" "" draining "" "" "" 2026-10-30T21:00:00Z "$(printf 'rush\t48\npaused\t51\nmachine\tgarden-3\treserved\tReserved for #48')" | grep -o '"paused":\[[^]]*\]')"
# A rush that cannot land does not pause the rest forever (#3073).
rs_src() { . "$root/templates/scripts/ci/queue/rush.sh"; . "$root/templates/scripts/ci/queue/rush-levels.sh"; gh() { return 0; }; gh_write() { return 0; }; say() { :; }; }
eq "well inside the bound: not stuck" "" "$(rs_src; rush_stuck 1000 1900 60)"
eq "past the bound: stuck" "yes" "$(rs_src; rush_stuck 1000 5000 60)"
eq "right at the bound: stuck" "yes" "$(rs_src; rush_stuck 1000 4600 60)"
eq "no start time tracked yet: not stuck" "" "$(rs_src; rush_stuck "" 5000 60)"
rs_dir=$(mktemp -d)
( rs_src; flaky_dir=$rs_dir; rush_since_mark 48 ) >/dev/null 2>&1
eq "rush_since_mark marks when a pull request first entered the rush list" "yes" "$([ -s "$rs_dir/rush-since-48" ] && echo yes)"
rs_now=$(cat "$rs_dir/rush-since-48")
( rs_src; flaky_dir=$rs_dir; rush_since_mark 48 ) >/dev/null 2>&1
eq "marking it again never moves the mark" "$rs_now" "$(cat "$rs_dir/rush-since-48")"
printf '%s\n' "$(( $(date +%s) - 4000 ))" > "$rs_dir/rush-since-48"
eq "rush_overdue reads the mark it left" "yes" "$(rs_src; flaky_dir=$rs_dir; QUEUE_RUSH_WAIT_MINUTES=60 rush_overdue 48)"
( rs_src; flaky_dir=$rs_dir; rush_tick "" ) >/dev/null 2>&1
eq "the rush list going empty clears every mark" "0" "$(ls "$rs_dir" | grep -c '^rush-since-')"
eq "rush_tick marks every one it is given, before pausing the others" "1" "$(grep -c 'rush_since_mark "\$1"' "$mq_all")"
eq "the drain calls the gate once rush_now is read, and the gate reads rush_overdue before deciding" "1 1" "$(grep -c '^    rush_round_gate ' "$mq_all") $(grep -c 'rush_overdue "\$rg_first"' "$mq_all")"
eq "the machine row says Reserved" '"machines":[{"name":"garden-3","state":"reserved","say":"Reserved for #48"}]' "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_json "" "" "" "" "" "" "" "" "" draining "" "" "" 2026-10-30T21:00:00Z "$(printf 'rush\t48\nmachine\tgarden-3\treserved\tReserved for #48')" | grep -o '"machines":\[[^]]*\]')"
. "$root/tests/rush-levels.sh"
. "$root/tests/batch-turn.sh"
# One runner kept for the batch and main: the queue keeps the labels (fixtures/runner-labels).
rl_dir="$root/tests/fixtures/runner-labels"
eq "labels already right: no change, so no call" "" "$(runner_label_plan "$(cat "$rl_dir/right.tsv")")"
eq "a runner added without the label gets it; the kept one stays kept" "add	14	garden-4" "$(runner_label_plan "$(cat "$rl_dir/added.tsv")")"
eq "the kept runner went offline: the oldest online is kept and it gets the label back" "add	11	garden-1
remove	12	garden-2" "$(runner_label_plan "$(cat "$rl_dir/kept-offline.tsv")")"
eq "with one runner online none is kept, so pull requests never wait for an offline one" "add	12	garden-2" "$(runner_label_plan "$(cat "$rl_dir/one-online.tsv")")"
eq "nothing waiting green and no batch in its checks: one machine kept" "1" "$(keep_count 6 0 0)"
# The kept machines carry "kept" too, so a batch's jobs ask for them by name and never land on an ordinary machine (#2856).
eq "the kept machine is given the kept label, and the others have none" "add	11	garden-1" "$(kept_label_plan "$(cat "$rl_dir/right.tsv")" | head -n 1)"
eq "six online with three kept: the plan after the pr labels move gives kept to exactly those three" "add	11	garden-1
add	12	garden-2
add	13	garden-3" "$(kept_label_plan "$(plan_applied "$(cat "$rl_dir/six-online.tsv")" "$(runner_label_plan "$(cat "$rl_dir/six-online.tsv")" 3)")")"
eq "a runner that went back to carrying pr loses kept" "remove	11	g1" "$(kept_label_plan "$(printf '11\tg1\tonline\tself-hosted,pr,kept\n12\tg2\tonline\tself-hosted,pr')")"
eq "labels already right: no call for the kept label either" "" "$(kept_label_plan "$(printf '11\tg1\tonline\tself-hosted,kept\n12\tg2\tonline\tself-hosted,pr')")"
eq "each round of a drain keeps the labels again, saying only what changed" "1 2" "$(grep -c '\[ "\$round" -le 1 \] || runner_labels_keep' "$qs_mq") $(sed -n '/^runner_labels_keep()/,/^}/p' "$qs_mq" | grep -c 'rk_last_why')"
eq "a change waiting green: half the online machines, at least two" "3 3 2 4" "$(keep_count 6 1) $(keep_count 6 5) $(keep_count 4 1) $(keep_count 9 1)"
eq "a batch in its checks keeps half too, with nothing else waiting green" "3" "$(keep_count 6 0 1)"
eq "never the last machine, and none with fewer than two online" "2 0 1" "$(keep_count 3 9) $(keep_count 1 9) $(keep_count 2 9)"
eq "six online, two waiting green: three are kept, the oldest first" "remove	12	garden-2
remove	13	garden-3" "$(runner_label_plan "$(cat "$rl_dir/six-online.tsv")" "$(keep_count 6 2 0)")"
eq "the line clear again: back to one kept" "" "$(runner_label_plan "$(cat "$rl_dir/six-online.tsv")" "$(keep_count 6 0 0)")"
eq "a batch in its checks is an open batch or rush test head, never a draft" "2" "$(landing_now "$(printf '1\tfalse\taaa\tbatch-2026-11-24-192140\tbatch\n2\tfalse\tbbb\tissue-12\t\n3\tfalse\tccc\trush-52-on-48\trush\n4\ttrue\tddd\tbatch-x\tbatch')")"
eq "the drain's line says how many are kept and why" "3 of 6 machines kept for landing: 2 changes wait green.|3 of 6 machines kept for landing: a batch is in its checks.|3 of 6 machines kept for landing: 1 change waits green and a batch is in its checks.|1 of 6 machines kept for landing: nothing waits green.|none kept for landing: fewer than two machines online." "$(keep_why 6 2 0)|$(keep_why 6 0 1)|$(keep_why 6 1 1)|$(keep_why 6 0 0)|$(keep_why 1 3 0)"
eq "each drain says it in the queue's log" "1" "$(sed -n '/^runner_labels_keep()/,/^}/p' "$qs_mq" | grep -c 'say "runners: \$rk_why"')"
eq "the audit takes half the machines kept as right" "" "$(runner_label_problem "$(sed 's/,pr$//' "$rl_dir/six-online.tsv" | awk -F'\t' 'NR > 3 { $4 = $4 ",pr" } { print }' OFS='\t')")"
eq "and says so when more than half are kept" "1" "$(runner_label_problem "$(sed 's/,pr$//' "$rl_dir/six-online.tsv" | awk -F'\t' 'NR > 4 { $4 = $4 ",pr" } { print }' OFS='\t')" | grep -c 'More than half')"
eq "green changes are counted by their open, non-draft head with a green run" "2" "$(green_waiting "$(printf '1\tfalse\taaa\n2\ttrue\tbbb\n3\tfalse\tccc\n4\tfalse\tddd')" "$(printf 'aaa\nbbb\nccc\nccc')")"
eq "the Queue says how many machines are kept for landing" "3 machines kept for landing|1 machine kept for landing|" "$(kept_say 3)|$(kept_say 1)|$(kept_say 0)"
eq "asking for two kept leaves the next runner bare too" "remove	12	garden-2" "$(runner_label_plan "$(cat "$rl_dir/right.tsv")" 2)"
eq "asking for one again puts the label back on the second" "add	12	garden-2" "$(runner_label_plan "$(printf '11\tgarden-1\tonline\tself-hosted\n12\tgarden-2\tonline\tself-hosted\n13\tgarden-3\tonline\tself-hosted,pr')" 1)"
eq "each drain reads how many wait green and keeps that many" "1" "$(sed -n '/^runner_labels_keep()/,/^}/p' "$qs_mq" | grep -c 'rk_want=$(keep_count "$rk_online" "$rk_gcount" "$rk_landing")')"
eq "the variable turns on once the labels are right, and is left alone when it is" "on " "$(keep_runner_var yes off) $(keep_runner_var yes on)"
eq "a token without the right turns it off, so pull requests take any runner" "off" "$(keep_runner_var no on)"
# Kept machines follow the need between drains, and a free one goes back to waiting checks (#2906).
ki_r=$(printf '11\tg1\tonline\tself-hosted,kept\tfalse\n12\tg2\tonline\tself-hosted,kept\ttrue\n13\tg3\tonline\tself-hosted,pr\tfalse\n14\tg4\toffline\tself-hosted,kept\tfalse')
eq "five machines, three kept, nothing waits green and no batch runs: one kept, not half" "1 2" "$(keep_count 5 0 0) $(keep_count 5 1 0)"
eq "a free kept machine is since now the first time it is seen; busy, pr-labelled and offline ones are not listed" "11	g1	1000" "$(kept_idle_update "$ki_r" "" 1000)"
eq "and keeps its earlier since when it stayed free" "11	g1	400" "$(kept_idle_update "$ki_r" "$(printf '11\tg1\t400\n12\tg2\t300')" 1000)"
eq "free for ten minutes is marked for release, a newer one is not" "release||" "$(kept_idle_marked "$(printf '11\tg1\tonline\tkept\tfalse\n12\tg2\tonline\tkept\tfalse')" "$(printf '11\tg1\t400\n12\tg2\t900')" 1000 | awk -F'\t' '{ printf "%s%s", $6, (NR == 1 ? "|" : "") }')|"
eq "how many have been free ten minutes" "1" "$(kept_idle_over "$(printf '11\tg1\t400\n12\tg2\t900')" 1000)"
eq "jobs wait and none is landing: the machines free ten minutes go back, never leaving fewer than one" "2 1 3 3 0" "$(keep_after_idle 3 1 4 0) $(keep_after_idle 2 5 4 0) $(keep_after_idle 3 1 0 0) $(keep_after_idle 3 1 4 1) $(keep_after_idle 0 1 4 0)"
eq "a kept machine is lent after three minutes, not ten (#3642)" "180 1 0" "$KEEP_IDLE_SECS $(kept_idle_over "$(printf '11\tg1\t800\n12\tg2\t900')" 1000 | tr -d '\n') $(kept_idle_over "$(printf '12\tg2\t900')" 1000)"
eq "a main check or a deploy waiting or running keeps the machines, and a clear line lends them (#3642)" "3 1 1" "$(keep_after_idle 3 2 4 0 1) $(keep_after_idle 3 2 4 0 0) $(keep_after_idle 3 5 4 0 0)"
eq "the stuck line is told in plain words, with no number of a change" "1 of 6 machines kept for landing: nothing is landing, and the 4 changes waiting green are not moving, so no more are kept for them." "$(keep_why_stuck 6 4 0)"
eq "a batch in its checks still keeps half, stuck line or not" "3 of 6 machines kept for landing: a batch is in its checks." "$(keep_why_stuck 6 0 1)"
eq "the Queue says how many are kept and how many are lent" "3 machines kept for landing, 2 lent to waiting checks while nothing lands|3 machines kept for landing|1 machine kept for landing, 1 lent to waiting checks while nothing lands" "$(kept_say 3 2)|$(kept_say 3 0)|$(kept_say 1 1)"
eq "the keep tick, run only when no drain is owed, treats waiting green changes as a line that is not moving" "1 1" "$(grep -c 'KEEP_LINE_STUCK=yes' "$root/templates/scripts/ci/queue/keep.sh") $(sed -n '/^runner_labels_keep()/,/^}/p' "$qs_mq" | grep -c 'rk_gcount=0')"
eq "a machine is lent only when no main check or deploy waits, and the answer says what it cost" "1 1" "$(sed -n '/^keep_idle_apply()/,/^}/p' "$root/templates/scripts/ci/queue/rules-keep.sh" | grep -c 'deploy.yml/runs') $(sed -n '/^keep_idle_apply()/,/^}/p' "$root/templates/scripts/ci/queue/rules-keep.sh" | grep -c 'come back when landing needs them')"
eq "the Machines list says Kept for landing and since when" "g1	1000	Kept for landing" "$(kept_machines_tsv "$(printf '11\tg1\t1000')")"
eq "the published state lists each free kept machine with its since" '"keptMachines":[{"name":"g1","state":"kept","since":"1970-01-01T00:16:40Z","say":"Kept for landing"}]' "$(. "$root/templates/scripts/ci/publish-lib.sh"; kept_json_add '{"version":1}' "$(printf 'g1\t1000\tKept for landing')" | grep -o '"keptMachines":\[[^]]*\]')"
eq "no free kept machine: an empty list, and the rest of the state untouched" '{"keptMachines":[],"version":1}' "$(. "$root/templates/scripts/ci/publish-lib.sh"; kept_json_add '{"version":1}' "")"
# A lent kept machine is published with its state, so the Machines list can give it its own row (#5509).
kl_r=$(printf '11\tg1\tonline\tkept\tfalse\t\n12\tg2\tonline\tkept\tfalse\trelease\n13\tg3\tonline\tpr\ttrue\t\n14\tg4\toffline\tpr\tfalse\t')
kl_plan=$(printf 'add\t12\tg2')
eq "the machine lent now is the released one that takes the pr label" "12 g2 900" "$(kept_lent_update "" "$kl_r" "$kl_plan" 1 900 | tr '\t' ' ')"
eq "it keeps its since while still lent, though it is busy and no longer planned" "13 g3 500" "$(kept_lent_update "$(printf '13\tg3\t500')" "$kl_r" "" 1 900 | tr '\t' ' ')"
eq "nothing lent, a machine taken back and one gone offline publish no lent row" "||" "$(kept_lent_update "$(printf '13\tg3\t500')" "$kl_r" "" 0 900)|$(kept_lent_update "$(printf '13\tg3\t500')" "$kl_r" "$(printf 'remove\t13\tg3')" 1 900)|$(kept_lent_update "$(printf '14\tg4\t500')" "$kl_r" "" 1 900)"
kl_dir=$(mktemp -d); printf 'g1\t1000\tKept for landing\n' > "$kl_dir/kept.machines"
( SIPNSHIP_QUEUE_STATE="$kl_dir"; flaky_dir="$kl_dir"; rk_ok=yes; rk_list=$kl_r; rk_plan=$kl_plan; rk_lent=1; keep_lent_apply )
eq "the published list carries the lent machine as lent beside the free one" "g1:kept g2:lent" "$(. "$root/templates/scripts/ci/publish-lib.sh"; kept_json_add '{"version":1}' "$(cat "$kl_dir/kept.machines")" | grep -o '"name":"g[0-9]","state":"[a-z]*"' | sed 's/"name":"//; s/","state":"/:/; s/"$//' | tr '\n' ' ' | sed 's/ $//')"
( SIPNSHIP_QUEUE_STATE="$kl_dir"; flaky_dir="$kl_dir"; rk_ok=no; rk_list=$kl_r; rk_plan=$kl_plan; rk_lent=1; : > "$kl_dir/kept.machines"; keep_lent_apply )
eq "labels that could not be set lend nothing, and the record of lent machines is emptied" "0 0" "$(wc -c < "$kl_dir/kept.machines" | tr -d ' ') $(wc -c < "$kl_dir/kept-lent" | tr -d ' ')"
eq "the drain adds the lent rows once the labels are set" "1" "$(sed -n '/^runner_labels_keep()/,/^}/p' "$qs_mq" | grep -c '^ *keep_lent_apply')"
eq "a keep-only script leaves a running drain alone, and the queue's state publishes after it" "1 1" "$(grep -c 'A drain is running; it keeps the machines itself' "$root/templates/scripts/ci/queue/keep.sh") $(grep -c 'publish-state.sh' "$root/templates/scripts/ci/queue/keep.sh")"
eq "the frequent schedule runs it when no drain is owed, in both copies of the workflow" "1 1" "$(grep -c 'queue/keep.sh' "$root/../.github/workflows/queue-drain.yml") $(grep -c 'queue/keep.sh' "$root/templates/.github/workflows/queue-drain.yml")"
eq "each tick weighs the idle machines with the queued checks" "1" "$(sed -n '/^keep_idle_apply()/,/^}/p' "$root/templates/scripts/ci/queue/rules-keep.sh" | grep -c 'ka_after=\$(keep_after_idle')"
eq "every machine that takes checks busy counts as checks waiting, though GitHub lists no run as queued (#3651)" "1 0 0 4" "$(checks_wait "$(printf '1\tk1\tonline\tself-hosted,kept\tfalse\n2\tp1\tonline\tself-hosted,pr\ttrue\n3\tp2\tonline\tself-hosted,pr\ttrue\n4\tp3\toffline\tself-hosted,pr\tfalse')" 0) $(checks_wait "$(printf '1\tk1\tonline\tself-hosted,kept\tfalse\n2\tp1\tonline\tself-hosted,pr\ttrue\n3\tp2\tonline\tself-hosted,pr\tfalse\n4\tp3\toffline\tself-hosted,pr\tfalse')" 0) $(checks_wait "$(printf '1\tk1\tonline\tself-hosted,kept\ttrue')" 0) $(checks_wait "$(printf '1\tk1\tonline\tself-hosted,kept\tfalse\n2\tp1\tonline\tself-hosted,pr\tfalse\n3\tp2\tonline\tself-hosted,pr\tfalse\n4\tp3\toffline\tself-hosted,pr\tfalse')" 4)"
eq "and the tick counts them before it decides what to lend" "1" "$(sed -n '/^keep_idle_apply()/,/^}/p' "$root/templates/scripts/ci/queue/rules-keep.sh" | grep -c 'ka_queued=$(checks_wait "$rk_list"')"
eq "the labels step calls it after the counts are read" "1" "$(sed -n '/^runner_labels_keep()/,/^}/p' "$qs_mq" | grep -c '^    keep_idle_apply')"
eq "a kept machine marked for release gives its place up first, though it is the older" "add	11	g1" "$(runner_label_plan "$(printf '11\tg1\tonline\tself-hosted\tfalse\trelease\n12\tg2\tonline\tself-hosted\tfalse\t\n13\tg3\tonline\tself-hosted,pr\tfalse\t\n14\tg4\tonline\tself-hosted,pr\tfalse\t')" 1)"
eq "and the Queue says so in what needs a person" "Nothing waits.
Nothing is open.
The token cannot manage runners." "$(say_with_need "$(printf 'Nothing waits.\nNothing is open.\nNothing needs you.')" "The token cannot manage runners.")"
eq "no note leaves the Queue's lines as they were" "a
b
c" "$(say_with_need "$(printf 'a\nb\nc')" "")"
eq "the Queue's doing-now line carries how many machines are kept" "Draining. 2 machines kept for landing.
Nothing is open.
Nothing needs you." "$(say_with_kept "$(printf 'Draining.\nNothing is open.\nNothing needs you.')" "2 machines kept for landing")"
eq "none kept (fewer than two online) leaves the Queue's lines as they were" "Draining.
Nothing is open.
Nothing needs you." "$(say_with_kept "$(printf 'Draining.\nNothing is open.\nNothing needs you.')" "")"
rl_fn=$(sed -n '/^runner_labels_keep()/,/^}/p' "$qs_mq")
eq "it acts only where ci.yml keeps a runner, and reads the runners with the queue's token" "1 1" "$(printf '%s\n' "$rl_fn" | grep -c "grep -q 'vars.CI_KEEP_RUNNER' .github/workflows/ci.yml") $(printf '%s\n' "$rl_fn" | grep -c 'gh_write api "repos/{owner}/{repo}/actions/runners?per_page=100"')"
eq "a refused label write or read turns it off and leaves the note for the Queue" "4 1" "$(printf '%s\n' "$rl_fn" | grep -c '>/dev/null 2>&1 || rk_ok=no') $(printf '%s\n' "$rl_fn" | grep -c "printf 'cannot")"
eq "each drain keeps the labels at its start" "1" "$(grep -c '; runner_labels_keep # one runner kept for the batch and main$' "$qs_mq")"
eq "the Queue's needs line carries the note" "1" "$(grep -c 'say=\$(say_with_need "\$say" "\$(head -n 1 "\$flaky_dir/runner-labels"' "$root/templates/scripts/ci/publish-state.sh")"
eq "the Queue's doing-now line reads how many machines are kept, from what the drain just wrote" "1" "$(grep -c 'say=\$(say_with_kept "\$say" "\$(head -n 1 "\$flaky_dir/runner-kept"' "$root/templates/scripts/ci/publish-state.sh")"
eq "the Machines list carries the same note as the Queue's needs line, when the queue cannot manage its runners" '{"runnerLabels":{"managed":false,"note":"The token cannot manage runners."},"version":1}' "$(. "$root/templates/scripts/ci/publish-lib.sh"; runner_labels_json_add '{"version":1}' "The token cannot manage runners.")"
eq "a project whose token can manage its runners carries no field: the state is left untouched" '{"version":1}' "$(. "$root/templates/scripts/ci/publish-lib.sh"; runner_labels_json_add '{"version":1}' "")"
eq "the published state adds the note for the Machines list, from what the drain just wrote" "1" "$(grep -c 'json=\$(runner_labels_json_add "\$json" "\$(head -n 1 "\$flaky_dir/runner-labels"' "$root/templates/scripts/ci/publish-state.sh")"
eq "the audit says when none is kept" "1" "$(runner_label_problem "$(printf '11\tgarden-1\tonline\tpr\n12\tgarden-2\tonline\tpr')" | grep -c '^No runner is kept')"
eq "or none carries the label" "1" "$(runner_label_problem "$(printf '11\tgarden-1\tonline\t\n12\tgarden-2\tonline\tx64')" | grep -c '^No online runner carries the pr label')"
eq "and nothing when one is kept" "" "$(runner_label_problem "$(cat "$rl_dir/right.tsv")")"
eq "the audit reads the labels and the variable where ci.yml keeps a runner" "1 1 1" "$(grep -c 'KEEP_RUNNER: \${{ vars.CI_KEEP_RUNNER }}' "$root/templates/.github/workflows/audit.yml") $(grep -c 'kept=\$(runner_label_problem' "$root/templates/scripts/ci/nightly-audit-runners.sh") $(grep -c '\[ "\$KEEP_RUNNER" != off \]' "$root/templates/scripts/ci/nightly-audit-runners.sh")"
eq "a new runner carries both labels from its first job, so a batch is never confined to one machine while the queue cannot move labels (#3003)" "1" "$(grep -c '\[string\]\$Labels = "self-hosted,windows,x64,pr,kept"' "$root/templates/scripts/ci/add-runner.ps1")"
# A drain whose token cannot manage machines, one machine labelled kept, a batch waiting (#3003).
wl_jobs=$(printf 'checks\tqueued\t1000\tself-hosted,windows,kept\napp\tqueued\t1100\tself-hosted,windows,kept')
wl_runners=$(printf 'online\ttrue\tself-hosted,windows,kept\nonline\tfalse\tself-hosted,windows,pr\nonline\tfalse\tself-hosted,windows,pr\noffline\tfalse\tself-hosted,windows,pr')
eq "a batch that has waited sixteen minutes says which label it waits for and how many machines carry it" "A batch's checks have waited 16 minutes for a machine labelled kept; 1 of 3 online machines carry it." "$(label_wait_line "$wl_jobs" "$wl_runners" 1960)"
eq "a batch that has waited under ten minutes says nothing" "" "$(label_wait_line "$wl_jobs" "$wl_runners" 1500)"
eq "a job running or asking for ordinary labels only says nothing" "" "$(label_wait_line "$(printf 'checks\trunning\t1000\tself-hosted,windows,kept\nx\tqueued\t1000\tself-hosted,windows')" "$wl_runners" 3000)"
eq "the note when the queue cannot move labels says what it costs and how it is given the right" "The queue cannot manage which machines are kept for landing (1 of 5 online machines carry the kept label as they stand), so a batch may wait on one machine while others stand free. Give the queue's own App the repository permission Administration: read and write." "$(keep_cannot_words 5 1)"
eq "unread machines leave the count out" "The queue cannot manage which machines are kept for landing, so a batch may wait on one machine while others stand free. Give the queue's own App the repository permission Administration: read and write." "$(keep_cannot_words "" "")"
eq "the labels step writes the note and says it once" "1 2" "$(printf '%s\n' "$rl_fn" | grep -c 'rk_words=\$(keep_cannot_words') $(printf '%s\n' "$rl_fn" | grep -c 'rk_cannot_said')"
eq "the wait for a batch's run says the wait on a label, on the drain and on the Queue tab" "1 1" "$(grep -c 'lw_line=\$(label_wait_line' "$qs_mq") $(grep -c 'queue_notice "\$lw_line"' "$qs_mq")"
# The stop line names the reason, and the Queue tab says it while idle.
qs_why=$(cat "$qs_dir/batch-why.txt")
eq "the stop line names the reason" "The queue stopped at 3:29 AM: the batch folder could not be made." "$(drain_stop_line '3:29 AM' "$qs_why")"
eq "the status line carries it while idle" "The queue stopped at 3:29 AM: the batch folder could not be made." "$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_say "" "" "" "" "" "" "" idle "" "$(drain_stop_line '3:29 AM' "$qs_why")" | sed -n 1p)"
eq "a release on workflow_run of CI is per merge" "yes" "$(. "$root/scripts/sync/sync-lib.sh"; per_merge_release "$(printf 'on:\n  workflow_run:\n    workflows: [CI]\n    types: [completed]\n    branches: [main]\n')")"
eq "quoted CI too" "yes" "$(. "$root/scripts/sync/sync-lib.sh"; per_merge_release "$(printf 'on:\n  workflow_run:\n    workflows: ["CI"]\n')")"
eq "a release that follows Deploy is not" "" "$(. "$root/scripts/sync/sync-lib.sh"; per_merge_release "$(printf 'on:\n  workflow_run:\n    workflows: [Deploy]\n  workflow_dispatch:\n')")"
eq "nor a workflow named CI elsewhere" "" "$(. "$root/scripts/sync/sync-lib.sh"; per_merge_release "$(printf 'name: CI\non:\n  push:\n')")"
eq "the release workflows in deploy.json" "play-internal.yml
app-distribution.yml" "$(release_workflows '{"path": "guard", "releases": ["play-internal.yml", "app-distribution.yml"]}')"
eq "none listed, none started" "" "$(release_workflows '{"path": "guard"}')"
eq "the queue starts the listed releases when no Deploy run will" "1" "$(grep -c 'Started the release workflow' "$mq_all")"
eq "the drain never runs hosted by default" "0" "$(grep -v '^#' "$root/templates/.github/workflows/queue-drain.yml" | grep -c 'ubuntu-latest')"
eq "its runs-on falls back to self-hosted, and reads a list written as text as a list" "1" "$(sed '/^  rehearse:/,$d' "$root/templates/.github/workflows/queue-drain.yml" | grep -c "runs-on: \${{ inputs.runs_on || startsWith(vars.QUEUE_RUNS_ON, '\[') && fromJSON(vars.QUEUE_RUNS_ON) || (vars.CI_LINUX_LANDING == 'on' && .*) || vars.QUEUE_RUNS_ON || 'self-hosted' }}")"
eq "and with QUEUE_RUNS_ON unset the Windows job runs on a self-hosted Windows runner" "2" "$(sed '/^  rehearse:/,$d' "$root/templates/.github/workflows/queue-drain.yml" | grep -c "vars.QUEUE_RUNS_ON == '' || contains(vars.QUEUE_RUNS_ON, 'windows')\|fromJSON('\[\"landing\"\]')) || startsWith(vars.QUEUE_RUNS_ON, '\[') && fromJSON(vars.QUEUE_RUNS_ON) || fromJSON(format('\[\"self-hosted\",\"{0}\"\]', vars.QUEUE_RUNS_ON != 'linux-landing' && vars.QUEUE_RUNS_ON || 'windows')) }}")"
eq "every job meant for the project's machines carries self-hosted in its labels, so GitHub's records and Cost never count it as hosted" "" "$(grep -H '^    runs-on:' "$root"/templates/.github/workflows/*.yml | grep -v 'RUNS_ON$' | grep -v 'ubuntu-latest' | grep -v 'self-hosted')"
eq "the other drain job runs only for a label not naming Windows" "1" "$(grep -c "if: \${{ (inputs.runs_on != '' || (vars.QUEUE_RUNS_ON != '' && !contains(vars.QUEUE_RUNS_ON, 'windows')))" "$root/templates/.github/workflows/queue-drain.yml")"
eq "and skips itself after a recent drain, or while paused" "3" "$(grep -c 'skipping this one' "$root/templates/.github/workflows/queue-drain.yml")"
eq "the batch checkout links packages only when the lockfiles match" "1" "$(grep -c 'if \[ "\$em_lock" = "\$em_main" \] && \[ -d "\$main_dir/\$d/node_modules" \] && \[ "\$em_main_ok" = yes \]' "$mq_all")"
eq "a stale link is removed, never the packages behind it" "1" "$(grep -c 'cmd //c rmdir' "$mq_all")"
eq "file: dependencies by path" "packages/core
../shared" "$(file_deps '{"dependencies": {"@app/core": "file:packages/core", "react": "^18"}, "devDependencies": {"@app/shared": "file:../shared"}}')"
eq "no file: dependency, nothing" "" "$(file_deps '{"dependencies": {"react": "^18"}}')"
eq "the file: trees are part of the install hash and a stale install is named, not main" "2 1" "$(grep -c 'pkg_hash "\$' "$mq_all") $(grep -c "installed packages are older than origin" "$mq_all")"
eq "a member that changes dependencies is installed for" "1" "$(grep -c 'package.json"\*) ensure_modules' "$mq_all")"
eq "the project's install command can be named" "1" "$(grep -c 'QUEUE_INSTALL_COMMAND:-npm ci' "$mq_all")"
eq "a lagging pull ref falls back to the branch" "1" "$(grep -c 'fetch -q origin "+refs/heads/$fph_branch:refs/queue/pr-$1"' "$mq_all")"
eq "and is said as lagging, never 'try again'" "0" "$(grep -v '^[[:space:]]*#' "$mq_all" | grep -c 'try again')"
eq "the gate and the batch use the same fetch, and the rush test head, the drain's end and the lone change's split too" "6" "$(grep -c 'fetch_pr_head "' "$mq_all")"
# A loop whose last command is "[ test ] && cmd" returns 1 when the test is
# false; inside $(...) under set -e that ends the script without a word.
# It did, three times (worktrees.sh close, --serial, the hold scan).
tail_tests=$(cd "$root" && for f in $(git ls-files '*.sh'); do
  awk -v f="$f" '{ l[NR] = $0 } END { for (i = 1; i <= NR; i++) { if (l[i] !~ /\][ \t]*&&/ || l[i] ~ /\|\|/) continue; j = i + 1; while (j <= NR && l[j] ~ /^[ \t]*(#.*)?$/) j++; if (j <= NR && l[j] ~ /^[ \t]*done/) printf "%s:%d\n", f, i } }' "$f"
done)
eq "no loop in any script ends on a bare test" "" "$tail_tests"
# The same on one line: "do [ test ] && cmd; done". The settle loop after a
# merged batch ended the next round that way (its members read as closed,
# not merged, for a moment).
oneline_tests=$(cd "$root" && grep -rnE 'do .*\] *&& [^|]*; *done' --include='*.sh' templates hooks scripts status 2>/dev/null | grep -v '||' | cut -d: -f1,2)
eq "nor any one-line loop" "" "$oneline_tests"
eq "the queue never stops without a word, on screen and in its log" "2" "$(grep -c 'stopped (exit \$qe_rc) during: \$queue_step' "$mq_all")"
eq "the hold scan ends on an if" "1" "$(grep -c 'if \[ -n "\$h_why" \]; then printf' "$mq_all")"
eq "the queue deploys from state after a serial, a batch, a landing in a drain and a drain, never from a flag" "4 0" "$(grep -c 'deploy_if_due "\$' "$mq_all") $(grep -c 'then_deploy' "$mq_all")"
eq "the plugin's own scripts never ship" "no no no yes" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; for p in scripts/ci/merge-queue.sh scripts/design/generate.mjs scripts/pr-open.sh scripts/core/pack.sh; do ships_path "$p" .; done | tr '\n' ' ' | sed 's/ $//')"
eq "a scripts-only landing deploys nothing" "skip" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_skip "$(printf 'scripts/ci/merge-queue.sh\n.github/workflows/ci.yml\n.claude/deploy.json\nSETUP.md')" .)"
eq "one shipping path among them deploys" "build" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_skip "$(printf 'scripts/ci/merge-queue.sh\nsrc/app/page.tsx')" .)"
eq "a change to the design tokens alone is skipped by default" "skip" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_skip 'design/tokens.json' packages)"
eq "and builds when alsoShips names it" "build" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_skip 'design/tokens.json' packages '' 'design/tokens.json design/generated')"
eq "the generated files ship too, and a mock beside them does not" "build skip" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; echo "$(deploy_skip 'design/generated/design.generated.css' packages '' 'design/tokens.json design/generated') $(deploy_skip 'design/mocks/a.html' packages '' 'design/tokens.json design/generated')")"
eq "a landing of only the plugin's version and its shipped list starts no deploy" "skip" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_skip "$(printf 'plugin/package.json\nplugin/shipped-manifest.json\nplugin/templates/KNOWN.txt')" packages 'mcp cli' 'design/tokens.json design/generated')"
eq "a landing of only a spec starts no deploy" "skip" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_skip 'specs/012-garden/plan.md' packages 'mcp cli' 'design/tokens.json design/generated')"
eq "the app's own source among a release's files still deploys" "build" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_skip "$(printf 'plugin/shipped-manifest.json\npackages/service/src/index.ts')" packages 'mcp cli' 'design/tokens.json design/generated')"
eq "a second start for one commit is refused, saying so" "deploy: not started again, 1234567 already has a Deploy run waiting or running" "$(. "$root/templates/scripts/ci/queue/rules-deploy.sh"; deploy_refusal 1234567890abcdef 1)"
eq "a commit with no Deploy run yet is not refused" "" "$(. "$root/templates/scripts/ci/queue/rules-deploy.sh"; deploy_refusal 1234567890abcdef 0; deploy_refusal 1234567890abcdef '')"
eq "the drain's end asks whether the commit has a run before it starts one" "1" "$(sed -n '/^deploy_if_due()/,/^}/p' "$mq_all" | grep -c 'deploy_refusal "\$d_end" "\$d_started"')"
# A rushed landing's deploy and the drain's end agree on one count: the drain's end starts no second deploy for the
# rushed main while that run still counts (or cannot be read), and starts again one that failed. Run as the queue
# runs it, under set -e, with GitHub and the gate stood in for.
dd_q=$(mktemp -d); mkdir -p "$dd_q/.claude"; printf '{}\n' > "$dd_q/.claude/deploy.json"; printf 'main-sha\n' > "$dd_q/rush.deployed"
dd_run() { (cd "$dd_q" && set -e; here="$root/templates/scripts/ci"; . "$here/queue/rules-deploy.sh"; . "$here/queue/deploy.sh"; base=main; flaky_dir=$dd_q; QUEUE_DEPLOY_RUSH=""
  gitb() { case "$*" in *refs/heads/main*) printf 'main-sha\trefs/heads/main\n' ;; esac; return 0; }; gh() { printf '%s\n' "$DD_RUNS"; }; tag_releases() { :; }; release_not_published_say() { :; }
  say() { printf '%s\n' "$*"; }; ships_since() { echo skip; }; skip_rule_said() { echo rule; }; set_repo_var() { :; }
  o=$(DD_RUNS=$1 QUEUE_DEPLOY_RUSH=$2 deploy_if_due begin-sha); printf '%s\n' "$o" | head -n 1; echo survived) 2>/dev/null | tr '\n' '|'; }
eq "the drain's end starts no second deploy while the rushed one counts, under set -e" "deploy: already started for the rushed landing.|survived|" "$(dd_run 1 '')"
eq "a rushed deploy whose run could not be read still counts" "deploy: already started for the rushed landing.|survived|" "$(dd_run '' '')"
eq "a rushed deploy that failed is started again at the drain's end" "deploy: skipped, nothing that ships changed since begin-s (rule)|survived|" "$(dd_run 0 48)"
eq "a main no rushed landing deployed is not held by that rule" "" "$(. "$root/templates/scripts/ci/queue/rules-deploy.sh"; set -e; deploy_rush_refusal other-sha main-sha 1; deploy_rush_refusal '' '' 1)"
mv "$dd_q" "$dd_q.done" 2>/dev/null || true
. "$root/tests/deploy-retry.sh"
eq "the gate, health and Deploy read alsoShips like neverShips" "2 1 1" "$(grep -c 'alsoShips' "$root/templates/scripts/ci/deploy-gate.sh" | head -1) $(grep -c 'alsoShips' "$root/templates/scripts/ci/deploy-health.sh") $(grep -c 'alsoShips' "$root/templates/.github/workflows/deploy.yml")"
eq "the skipped line names the rule it applied" "rule: only packages ships, except mcp cli, plus design/tokens.json; docs, specs, tests, design, the plugin scripts and Markdown never do" "$(mkdir -p "$SUITE_TMP_ROOT/ss/.claude" && cd "$SUITE_TMP_ROOT/ss" && printf '{"appRoot": "packages", "neverShips": ["mcp", "cli"], "alsoShips": ["design/tokens.json"]}' > .claude/deploy.json && . "$root/templates/scripts/ci/deploy-lib.sh" && . "$root/templates/scripts/ci/queue/rules-said.sh" && skip_rule_said)"
eq "the skipped line names its rule even where only the queue's words are loaded" "rule: only packages ships; docs, specs, tests, design, the plugin scripts and Markdown never do" "$(mkdir -p "$SUITE_TMP_ROOT/ss2/.claude" && cd "$SUITE_TMP_ROOT/ss2" && printf '{"appRoot": "packages"}' > .claude/deploy.json && here="$root/templates/scripts/ci" && . "$root/templates/scripts/ci/queue/rules-said.sh" && skip_rule_said)"
eq "a drain that lands a change it waited on names it and the round" "round 7: landing #1200, Review drawer, which was still running CI in round 4 and has turned green." "$(. "$root/templates/scripts/ci/queue/rules-said.sh"; flaky_dir="$SUITE_TMP_ROOT/late"; mkdir -p "$flaky_dir"; rm -f "$flaky_dir/waited-round"; say() { printf '%s\n' "$*"; }; pr_field() { echo 'Review drawer'; }; late_wait_note 4; late_wait_note 5; late_lands_say 7 1200)"
eq "and says nothing when it never waited" "" "$(. "$root/templates/scripts/ci/queue/rules-said.sh"; flaky_dir="$SUITE_TMP_ROOT/late"; rm -f "$flaky_dir/waited-round"; say() { printf '%s\n' "$*"; }; late_lands_say 2 1200)"
eq "a serial run on a merged change says it is already on main" "already on main" "$(. "$root/templates/scripts/ci/queue/serial.sh"; . "$root/templates/scripts/ci/queue/rules-said.sh"; gh() { echo true; }; batch_line() { echo "$2"; }; serial_one 1200)"
# The queue lands a change only when the test parts its files call for
# have run and passed on its head commit (#2318): computed fresh from the
# current classes and labels (own_run_decide, full_run_decide), never
# trusted from the one summary check alone, and named plainly when one is
# missing.
eq "serial.sh computes whether its own run must prove its parts, fresh, and checks them before merging" "1 1 1 1" \
  "$(grep -c 'pr_own=\$(own_run_decide "\$pr_classes" "\$rules")' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'pr_full=\$(full_run_with_rules "\$(full_run_decide "\$hb" "\$(pr_field "\$pr" 8)" "\$pr_classes" "\$rules" "\$(gh api ' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'rp_miss=\$(line_parts_say "\$pr_classes" "\$rules"' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'Green with a needed part skipped is not green' "$root/templates/scripts/ci/queue/serial.sh")"
eq "the plugin's and the project's copies of serial.sh agree" "same" "$(cmp -s "$root/templates/scripts/ci/queue/serial.sh" "$root/../scripts/ci/queue/serial.sh" && echo same || echo differ)"
eq "the plugin's and the project's copies of choose.sh agree" "same" "$(cmp -s "$root/templates/scripts/ci/queue/choose.sh" "$root/../scripts/ci/queue/choose.sh" && echo same || echo differ)"
eq "the plugin's and the project's copies of batch.sh agree" "same" "$(cmp -s "$root/templates/scripts/ci/queue/batch.sh" "$root/../scripts/ci/queue/batch.sh" && echo same || echo differ)"
eq "the plugin's and the project's copies of state.sh agree" "same" "$(cmp -s "$root/templates/scripts/ci/queue/state.sh" "$root/../scripts/ci/queue/state.sh" && echo same || echo differ)"
# #2915: main's classes for the rerun decision leave a release's own quiet
# files out, and the update step is throttled to one in flight at a time,
# recording what it started.
eq "serial.sh's main_classes leaves a release's own quiet files out, and the update step is throttled to one at a time" "1 1 1" \
  "$(grep -c 'main_classes=\$(classify_paths "\$(diff_names_quiet_filter' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'ib=\$(update_inflight_block "\$pr")' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'update_inflight_record "\$pr" "\$head"' "$root/templates/scripts/ci/queue/serial.sh")"
# #3144: release_quiet_paths named only two of the four files
# plugin/scripts/release/bump.sh actually writes on every release (the
# version bump also touches .claude-plugin/plugin.json and README's version
# badge). Left out, those two still classified as "plugin" having moved,
# so any other green, clean pull request that happened to touch the plugin
# itself was sent down needs_rerun's "yes" path for a release that had, in
# truth, not moved anything of its own -- and the bug above found it there.
. "$root/templates/scripts/ci/queue/choose.sh"
eq "a plugin release's own quiet files now cover everything the version bump touches, so main reads as having moved nothing of its own" "" \
  "$(classify_paths "$(diff_names_quiet_filter "$(printf 'plugin/package.json\nplugin/templates/KNOWN.txt\nplugin/.claude-plugin/plugin.json\nplugin/README.md')")" "$(cat "$root/templates/scripts/ci/classes.txt")")"
# #2937: a batch member that moves which machines a build asks for is
# refused, not grouped with the rest, only when it would otherwise be
# grouped (more than one member), so a label none of your runners
# carries yet never stalls a batch of unrelated changes.
eq "batch.sh refuses a runs-on-changing member when it would otherwise be grouped with others" "1" \
  "$(grep -c '\[ "\$b_total" -le 1 \] || why=\$(runs_on_blocks "\$pr" "\$wt")' "$root/templates/scripts/ci/queue/batch.sh")"
eq "a pull request's labels reach full_run_decide with no extra call: the one pull request read already carries them" "1" "$(grep -c "join(\",\")" "$root/templates/scripts/ci/queue/state.sh")"
eq "the queue asks what ships before starting Deploy" "1 1" "$(grep -c 'deploy-gate.sh" --ships' "$mq_all") $(grep -c 'deploy: skipped, nothing that ships changed' "$mq_all")"
eq "the drain's deploy function is defined before the drain calls it" "yes" "$(awk '/^deploy_if_due\(\) \{/ && !d { d = NR } /^  deploy_if_due "\$d_begin"/ && !c { c = NR } END { print (d && c && d < c) ? "yes" : "no" }' "$mq_all")"
eq "releaseOn ask" "ask" "$(release_on '{"releases": ["a.yml"], "releaseOn": "ask"}')"
eq "releaseOn defaults to deploy" "deploy" "$(release_on '{"releases": ["a.yml"]}')"
eq "a turned-off release is held" "(it is turned off; a turned-off release is held on purpose)" "$(release_hold disabled_manually deploy landing)"
eq "an ask release is held after a landing" "(releaseOn is ask; merge-queue.sh --release starts it)" "$(release_hold active ask landing)"
eq "an ask release starts when asked" "" "$(release_hold active ask ask)"
eq "a deploy release starts after a landing" "" "$(release_hold active deploy landing)"
eq "a turned-off release is held even when asked" "(it is turned off; a turned-off release is held on purpose)" "$(release_hold disabled_manually ask ask)"
eq "the PowerShell step names its own policy, in the step and in the header" "2 0" "$(grep -c "shell: powershell -NoProfile -ExecutionPolicy Bypass -Command \". '{0}'\"" "$root/templates/.github/workflows/runner-check.yml") $(grep -c '^        shell: powershell$' "$root/templates/.github/workflows/runner-check.yml")"
gp=$(mktemp -d)
(
  cd "$gp" && mkdir -p design scripts/design && cp "$root/templates/scripts/design/generate.mjs" scripts/design/
  printf '{"outputs": {"ts": "web/src/design/tokens.ts", "css": null, "kotlin": null, "swift": null}, "type": {"families": [], "roles": []}}\n' > design/tokens.json
  printf '{"icons": []}\n' > design/icons.json
  node scripts/design/generate.mjs --check >/dev/null 2>&1; echo "missing folder $?"
  printf '{"outputs": {"ts": null, "css": null, "kotlin": null, "swift": null}, "type": {"families": [], "roles": []}}\n' > design/tokens.json
  node scripts/design/generate.mjs --check >/dev/null 2>&1; echo "no outputs $?"
) > "$gp.out" 2>&1
eq "the design check passes an output whose folder does not exist yet" "missing folder 0" "$(sed -n 1p "$gp.out")"
eq "and a project with no outputs yet" "no outputs 0" "$(sed -n 2p "$gp.out")"
eq "a green pull request holds the deploy" "2 green PRs waiting" "$(deploy_gate 2 1000 5000 60)"
eq "one green pull request, singular" "1 green PR waiting" "$(deploy_gate 1 '' 5000 60)"
eq "inside the interval holds it" "last deploy 35 minutes ago, interval 60" "$(deploy_gate 0 2900 5000 60)"
eq "past the interval, due" "" "$(deploy_gate 0 1000 5000 60)"
eq "no deploy recorded, due" "" "$(deploy_gate 0 '' 5000 60)"
eq "the state line when held by a pull request" "deploy: held, 2 green PRs waiting; last deploy 66 min ago" "$(deploy_state 2 1000 5000 60)"
eq "the state line when held by the interval" "deploy: held, last deploy 35 minutes ago, interval 60" "$(deploy_state 0 2900 5000 60)"
eq "the state line when due" "deploy: due; last deploy 66 min ago (interval 60)" "$(deploy_state 0 1000 5000 60)"
eq "no held line when nothing is held" "" "$(held_note 0)"
eq "a held green pull request is said, singular" "deploy: 1 green PR on hold, not waited for" "$(held_note 1)"
eq "and plural" "deploy: 2 green PRs on hold, not waited for" "$(held_note 2)"
eq "a green pull request the queue can merge holds the deploy" "yes" "$(deploy_waits_for 12 'state:ready' '')"
eq "one this drain dropped never holds it" "no" "$(deploy_waits_for 12 'state:ready' ' 11 12 ')"
eq "one labelled blocked never holds it" "no" "$(deploy_waits_for 13 'state:blocked' '')"
eq "a hold under the bound stays held" "" "$(deploy_hold_bound 1 4000 5000 30)"
eq "held across two drains, the deploy goes, said plainly" "held for 2 drains in a row; the limit is 2" "$(deploy_hold_bound 2 4000 5000 30)"
eq "last deploy past the bound, the deploy goes" "last deploy 33 minutes ago, over the 30-minute bound" "$(deploy_hold_bound 0 3000 5000 30)"
eq "the gate skips held pull requests the way the drain does" "1" "$(grep -c 'held_reason' "$root/templates/scripts/ci/deploy-gate.sh" | awk '{print ($1 >= 1) ? 1 : 0}')"
gh_stub_d=$(mktemp -d); mkdir -p "$gh_stub_d/.claude"
printf '{ "intervalMinutes": 0 }\n' > "$gh_stub_d/.claude/deploy.json"
cat > "$gh_stub_d/gh" <<'GHEOF'
#!/bin/sh
case "$2" in
  *pulls*) printf '7	abc123	-	%s\n' 'Fix. | Queue: hold | waiting on an owner step' ;;
  *check-runs*) echo green ;;
esac
GHEOF
gate_out=$(cd "$gh_stub_d" && PATH="$gh_stub_d:$PATH" sh "$root/templates/scripts/ci/deploy-gate.sh" 2>&1 | head -1)
eq "a held pull request with no labels is not waited for" "deploy: due" "$(printf '%s' "$gate_out" | cut -c1-11)"
eq "the gate writes an empty labels column as a dash" "1" "$(grep -c 'if . == "" then "-"' "$root/templates/scripts/ci/deploy-gate.sh")"
# The deploy interval: the repository variable first (an app's Deploy
# timing setting mirrors it there), then .claude/deploy.json, then 60.
eq "the variable wins over the file" "60" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_interval 60 '{ "intervalMinutes": 0 }')"
eq "a zero variable wins too" "0" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_interval 0 '{ "intervalMinutes": 60 }')"
eq "no variable reads the file" "0" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_interval '' '{ "intervalMinutes": 0 }')"
eq "a variable that is not a number reads the file" "15" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_interval 'soon' '{ "intervalMinutes": 15 }')"
eq "neither gives an hour" "60" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; deploy_interval '' '{}')"
gv_d=$(mktemp -d); mkdir -p "$gv_d/.claude"
printf '{ "intervalMinutes": 0 }\n' > "$gv_d/.claude/deploy.json"
gv_at=$(date -u -d "@$(( $(date +%s) - 600 ))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$(( $(date +%s) - 600 ))" +%Y-%m-%dT%H:%M:%SZ)
cat > "$gv_d/gh" <<GHEOF
#!/bin/sh
case "\$2" in
  *actions/variables/DEPLOY_INTERVAL_MINUTES) echo 60 ;;
  *deploy.yml/runs*) echo $gv_at ;;
esac
GHEOF
chmod +x "$gv_d/gh"
gv_out=$(cd "$gv_d" && unset DEPLOY_INTERVAL_MINUTES; PATH="$gv_d:$PATH" sh "$root/templates/scripts/ci/deploy-gate.sh" --last 2>&1 | head -1)
eq "from a session the gate reads the variable before the file" "deploy: held, last deploy 10 minutes ago, interval 60" "$gv_out"
gv_out=$(cd "$gv_d" && DEPLOY_INTERVAL_MINUTES=60 PATH="$gv_d:$PATH" sh "$root/templates/scripts/ci/deploy-gate.sh" --last 2>&1 | head -1)
eq "in a workflow the variable comes in the environment" "deploy: held, last deploy 10 minutes ago, interval 60" "$gv_out"
gv_out=$(cd "$gv_d" && DEPLOY_INTERVAL_MINUTES= PATH="$gv_d:$PATH" sh "$root/templates/scripts/ci/deploy-gate.sh" --last 2>&1 | head -1)
eq "a workflow with no variable falls back to the file" "deploy: due; last deploy 10 min ago (interval 0)" "$gv_out"
eq "the Deploy workflow reads the variable first" "1 1" "$(grep -c 'DEPLOY_INTERVAL_MINUTES: \${{ vars.DEPLOY_INTERVAL_MINUTES }}' "$root/templates/.github/workflows/deploy.yml") $(grep -c 'deploy_interval "\$DEPLOY_INTERVAL_MINUTES" "\$cfg"' "$root/templates/.github/workflows/deploy.yml")"
eq "and the drain passes it to the queue" "1" "$(grep -c 'DEPLOY_INTERVAL_MINUTES: \${{ vars.DEPLOY_INTERVAL_MINUTES }}' "$root/templates/.github/workflows/queue-drain.yml")"
eq "the state line with no deploy yet" "deploy: due; none recorded (interval 60)" "$(deploy_state 0 '' 5000 60)"
eq "a run that is re-running is pending, whatever its old checks say" "1" "$(grep -c 'its run is \$run_status (a new attempt)' "$mq_all")"
eq "--serial by hand waits for checks already running" "1" "$(grep -c 'its checks are still running; waiting for them' "$mq_all")"
eq "and for a pending required check" "1" "$(grep -c 'is still running; waiting for it, then merging' "$mq_all")"
eq "a drain never waits on one pull request" "2" "$(grep -c '\[ -z "\$QUEUE_IN_DRAIN" \] && \[ -z "\${serial_waited:-}" \]' "$mq_all")"
eq "--serial waits once for the run its refresh started" "1" "$(grep -c 'serial_refreshed=1' "$mq_all")"
eq "an unknown mergeable state is read again, all together after one wait" "1" "$(grep -c 'while \[ "$dro_try" -lt 3 \]' "$root/templates/scripts/ci/queue/reads.sh")"
eq "CI may read pull requests" "1" "$(grep -c '^  pull-requests: read' "$root/templates/.github/workflows/ci.yml")"
ci_job() { awk -v j="  $1:" '$0 == j {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$root/templates/.github/workflows/ci.yml"; }
ci_says() { ci_job "$1" | grep -c -e '^      actions: read$' -e '^        if: failure()$' -e 'run: sh scripts/ci/failure-report.sh job'; }
eq "a failed job says what failed; only checks then cancels its run" "3 3 3 0" "$(ci_says checks) $(ci_says app) $(ci_says screens) $(grep -c 'gh run cancel' "$root/templates/.github/workflows/ci.yml")"
eq "checks names the failure, then cancels its run, with actions: write" "1 1 1" "$(ci_job checks | grep -c 'run: sh scripts/ci/failure-report.sh job "\$RUNNER_TEMP/check.log"$') $(ci_job checks | grep -c 'run: sh scripts/ci/failure-report.sh cancel$') $(ci_job checks | grep -c '^      actions: write$')"
eq "no other job cancels the run" "0 0 0" "$(ci_job app | grep -c 'failure-report.sh cancel') $(ci_job tests | grep -c 'failure-report.sh cancel') $(ci_job screens | grep -c 'failure-report.sh cancel')"
eq "main's full job is never stopped" "0" "$(ci_says full)"
eq "the spec, design and mock checks read the live body" "4" "$(grep -c 'SPEC_TEXT=$(sh scripts/ci/pr-text.sh' "$root/templates/.github/workflows/ci.yml")"
eq "a body with neither carries nothing" "" "$(carried_refs 'Just a copy fix.')"
eq "the batch body carries its members' lines" "Carried from the members:

Closes #64
Spec: specs/004-dashboard" "$(batch_pr_body "$(printf '79\tAn emote\n')" 'Closes #64
Spec: specs/004-dashboard
Closes #64' | tail -n 4)"
eq "the runner-path build keeps its own variable, never a placeholder" "0" "$(awk '/^  build-on-runner:$/{j=1;next} /^  [a-z-]*:$/{j=0} j' "$root/templates/.github/workflows/deploy.yml" | grep -cwE 'RUNS_ON|RUN_SHELL')"
eq "the Deploy workflow does not need jq" "0" "$(grep -c 'jq -r\| jq ' "$root/templates/.github/workflows/deploy.yml")"
eq "the queue never reads FETCH_HEAD" "0" "$(grep -c 'rev-parse FETCH_HEAD' "$mq_all")"
eq "dirty is conflicting" "CONFLICTING" "$(mergeable_word dirty)"
eq "clean is mergeable" "MERGEABLE" "$(mergeable_word clean)"
eq "behind is still mergeable" "MERGEABLE" "$(mergeable_word behind)"
eq "unknown is unknown" "UNKNOWN" "$(mergeable_word unknown)"
eq "empty is unknown" "UNKNOWN" "$(mergeable_word '')"


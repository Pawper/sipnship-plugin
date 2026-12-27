section 'reading a run'
. "$root/templates/scripts/ci/run-lib.sh"
# --- Spec 001: the queue publishes its state.
. "$root/templates/scripts/ci/publish-lib.sh"
po_open="$(printf '12\tAdd retries\tgreen\tgreen and waiting to merge\n13\tFix the chime\twaiting\tstill running CI\n14\tRename\tred\tred; the queue re-runs its failed jobs once, then names it here')"
po_say=$(publish_say "$po_open" "" "" "" "" "$(printf '2\t1\t0\t0')" "" draining "")
eq "the doing sentence for a drain" "The queue is running, looking for green pull requests to merge." "$(printf '%s\n' "$po_say" | sed -n 1p)"
eq "the waiting sentence counts each state" "3 pull requests are open: 1 is green and waiting to merge (#12); 1 is still running CI; 1 is red (#14)." "$(printf '%s\n' "$po_say" | sed -n 2p)"
eq "nothing needs a person" "Nothing needs you." "$(printf '%s\n' "$po_say" | sed -n 3p)"
eq "a batch says its members and the time left" "Testing a batch of 3 pull requests together (#12, #13 and #15); 50% through the checks, about 6 minutes left, 2 of 2 runners busy." "$(publish_say "$po_open" "$(printf '20\t12 13 15\t12\t2\t4\t6')" "" "" "" "$(printf '2\t2\t0\t0')" "" draining "" | sed -n 1p)"
eq "a local build says its progress" "Building a batch of 4 pull requests on the queue's own machine: 3 merged, checking #909." "$(publish_say "" "" "3 4 909 905 906 907 909" "" "" "" "" batch "" | sed -n 1p)"
eq "a clash names the file, the other change by its title, and that the owner was told" "Nothing is waiting. #252 was left out: it changes dates.ts, which \"Water the beds on a schedule\" (#249) changes too, and its owner has been told." "$(publish_say "" "" "" "$(printf '252\t249\tWater the beds on a schedule\tsrc/lib/dates.ts\tconflicts with #249\tyes')" "" "" "" idle "" | sed -n 2p)"
# Each moment of a batch, from the queue's batch.state (fixtures/batch-moments).
bm_dir="$root/tests/fixtures/batch-moments"
bm_json() { publish_json "" "$1" "" "${2:-}" "" "" "" "$(printf 'abc1234\tgreen')" "" batch "" "" "$(printf 'a\nb\nc')" 2026-10-29T19:45:00Z; }
bm_q() { node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(eval(process.argv[1]))})' "$1"; }
bm_cut=$(batch_from_state "$(cat "$bm_dir/cut.state")" "" "" "" "")
eq "cut: the members in order, the anchor first, no pull request yet" "null 249,250,253 249 cut Water the beds on a schedule planned" "$(bm_json "$bm_cut" | bm_q '[String(j.batch.number), j.batch.members, j.batch.anchor, j.batch.stage, j.batch.pulls[0].title, j.batch.pulls[2].state].join(" ")')"
eq "cut: the builder reads that a batch is being built" "Building a batch of 3 pull requests on the queue's own machine (#249, #250 and #253)." "$(publish_say "" "$bm_cut" "" "" "" "" "" batch "" | sed -n 1p)"
eq "a member merged into the batch says so" "merged planned building" "$(bm_json "$(batch_from_state "$(cat "$bm_dir/merged.state")" "" "" "" "")" | bm_q '[j.batch.pulls[0].state, j.batch.pulls[1].state, j.batch.stage].join(" ")')"
bm_drop=$(batch_from_state "$(cat "$bm_dir/dropped.state")" "" "" "" "")
eq "a dropped member leaves the members and is named with why" "249,253 250 Show frost warnings dropped: conflicts with the batch so far" "$(bm_json "$bm_drop" | bm_q '[j.batch.members, j.batch.dropped[0].number, j.batch.dropped[0].title, j.batch.dropped[0].why].join(" ")')"
bm_test=$(batch_from_state "$(cat "$bm_dir/testing.state")" 5 8 12 runner-2)
eq "testing: the pull request, the run, progress and the runner" "260 9001 5 8 12 runner-2 testing" "$(bm_json "$bm_test" | bm_q '[j.batch.number, j.batch.run, j.batch.done, j.batch.total, j.batch.minutesLeft, j.batch.runner, j.batch.stage].join(" ")')"
eq "testing: the builder reads how far through, on which runner" "Testing a batch of 3 pull requests together (#249, #250 and #253); 62% through the checks, about 12 minutes left, on runner-2." "$(publish_say "" "$bm_test" "" "" "" "" "" batch "" | sed -n 1p)"
eq "testing: the body lists the members with their titles" "  - #250 Show frost warnings (merged)" "$(publish_body "a" "" "$bm_test" "" "{}" no | grep '^  - #250')"
bm_land=$(batch_from_state "$(cat "$bm_dir/landed.state")" "" "" "" "")
eq "landed: the batch says it landed" "A batch of 3 pull requests (#249, #250 and #253) landed on main." "$(publish_say "" "$bm_land" "" "" "" "" "" batch "" | sed -n 1p)"
# #2868: what a waiting batch waits for and since when, from its own batch.state.
eq "waiting: the batch says what it waits for and since when" "the checks on main to finish|2026-10-29T19:40:00Z" "$(bm_json "$(batch_from_state "$(cat "$bm_dir/waiting.state")" 5 8 12 runner-2)" | bm_q '[j.batch.waiting.for, j.batch.waiting.since].join("|")')"
eq "a wait that ended is cleared, and a batch with none says none" "null null" "$(bm_json "$(batch_from_state "$(cat "$bm_dir/waited.state")" "" "" "" "")" | bm_q 'String(j.batch.waiting)') $(bm_json "$bm_test" | bm_q 'String(j.batch.waiting)')"
eq "a landed batch never says it waits" "null" "$(bm_json "$(batch_from_state "$(cat "$bm_dir/waiting.state"; printf 'stage\tlanded\n')" "" "" "" "")" | bm_q 'String(j.batch.waiting)')"
eq "the wait for a quiet main is noted for a batch only, with when, and cleared again" "wait|the checks on main to finish|yes|published
wait|||published" "$(. "$root/templates/scripts/ci/queue/quiet-main.sh"; batch_note() { printf '%s|%s|%s|' "$1" "$2" "$(case "$3" in 20*Z) echo yes ;; esac)"; }; publish_now() { printf 'published\n'; }; quiet_note batch ""; quiet_note batch 1; quiet_note "" "")"
eq "the batch's wait for a quiet main is noted as its own" "1" "$(grep -c 'wait_quiet_main batch; batch_members_open' "$root/templates/scripts/ci/queue/batch.sh")"
bm_cl=$(awk -F'\t' 'NF >= 2 { printf "%s\t%s\t%s\t%s\t%s\tyes\n", $1, $2, $3, $4, $5 }' "$bm_dir/clashes")
eq "a clash record names the files, the other change and why, never a flag" "dates.ts|2|Water the beds on a schedule|249|conflicts with #249, which goes in this batch|true" "$(bm_json "$bm_land" "$bm_cl" | bm_q '[j.clashes[0].file.split("/").pop(), j.clashes[0].fileCount, j.clashes[0].withTitle, j.clashes[0].with, j.clashes[0].why, j.clashes[0].told].join("|")')"
eq "the queue publishes at each moment of a batch" "5" "$(grep -c 'batch_moment cut\|batch_moment building\|batch_moment testing\|batch_moment landed' "$mq_all")"
eq "seventeen members and seven held changes joining a batch publish its picture once, not twenty-four times (#3618)" "p" "$(. "$root/templates/scripts/ci/queue/gather.sh"; flaky_dir=$SUITE_TMP_ROOT/throttle-3618; mkdir -p "$flaky_dir"; pr_field() { echo t; }; batch_line() { :; }; publish_now() { printf p; }; n=0; while [ $n -lt 17 ]; do batch_moment building; n=$((n + 1)); done; n=0; while [ $n -lt 7 ]; do batch_out 9 "left out" held; n=$((n + 1)); done)"
eq "a change of stage goes out at once, however lately the picture was published" "ppp" "$(. "$root/templates/scripts/ci/queue/gather.sh"; flaky_dir=$SUITE_TMP_ROOT/throttle-3618; mkdir -p "$flaky_dir"; pr_field() { echo t; }; batch_line() { :; }; publish_now() { printf p; }; batch_moment building; batch_moment building; batch_moment testing; batch_moment landed)"
# The first picture is sent beside the batch; a second asked for while it runs is only marked pending, so the test waits for the first (#6477).
eq "after the wait, a joining member publishes again" "pp" "$(. "$root/templates/scripts/ci/queue/gather.sh"; flaky_dir=$SUITE_TMP_ROOT/throttle-3618; mkdir -p "$flaky_dir"; pr_field() { echo t; }; batch_line() { :; }; publish_now() { printf p; }; QUEUE_BATCH_PUBLISH_SECONDS=0; batch_moment building; wait "$bp_pid"; batch_moment building)"
eq "a batch takes the first eight of a long line, and the rest wait for the next one (#3638)" "1 2 3 4 5 6 7 8|9 10" "$(. "$root/templates/scripts/ci/queue/gather.sh"; printf '%s|%s' "$(batch_cap '1 2 3 4 5 6 7 8 9 10')" "$(batch_over '1 2 3 4 5 6 7 8 9 10' | paste -sd ' ' -)")"
eq "a short line goes in whole, and the size is the project's to set" "1 2 3||1 2|3" "$(. "$root/templates/scripts/ci/queue/gather.sh"; printf '%s|%s|' "$(batch_cap '1 2 3')" "$(batch_over '1 2 3')"; QUEUE_BATCH_MAX=2; printf '%s|%s' "$(batch_cap '1 2 3')" "$(batch_over '1 2 3')")"
eq "the halves of a red batch are never cut" "1 2 3 4 5 6 7 8 9|" "$(. "$root/templates/scripts/ci/queue/gather.sh"; QUEUE_HALVING=1; printf '%s|%s' "$(batch_cap '1 2 3 4 5 6 7 8 9')" "$(batch_over '1 2 3 4 5 6 7 8 9')")"
eq "a full batch gathers no more, and the batch cuts its list before it counts it" "1 1" "$(grep -c 'b_merged:-0}" -lt "$(batch_max)" ] && ! batch_assembly_over || return 0' "$root/templates/scripts/ci/queue/gather.sh") $(grep -c 'prs=$(batch_cap "$prs"); b_total=' "$root/templates/scripts/ci/queue/batch.sh")"
eq "what needs a person is said with its error line" "Needs you: #14 failed CI twice: FAIL  the chime rings." "$(publish_say "" "" "" "" "$(printf '14\tfailed CI twice\tits checks stay red\tFAIL  the chime rings')" "" "" idle "" | sed -n 3p)"
eq "no runner online is said" "No runner is online, so nothing can be tested; start one." "$(publish_say "" "" "" "" "" "$(printf '0\t0\t2\t15')" "" idle "" | sed -n 3p)"
eq "paused says until when" "The scheduled queue is paused until 2026-10-22T20:00:00Z; a drain run by hand still runs." "$(publish_say "" "" "" "" "" "" "" paused 2026-10-22T20:00:00Z | sed -n 1p)"
po_json=$(publish_json "$po_open" "" "3 4 909 905 906 907 909" "$(printf '252\t249\tWater the beds on a schedule\tsrc/lib/dates.ts\tconflicts with #249\tyes')" "$(printf '11\tFirst\tserial\t2026-10-22T18:00:00Z')" "$(printf '2\t1\t0\t0')" "" "$(printf 'abc1234\tgreen')" "deploy: due; none recorded" draining "" "12 13" "$po_say" 2026-10-22T19:00:00Z)
eq "the JSON parses and carries the version" "1" "$(printf '%s' "$po_json" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.version)})')"
eq "the JSON's say matches the sentences" "yes" "$(printf '%s' "$po_json" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.say.waiting.startsWith("3 pull requests are open")&&j.open.length===3&&j.open[2].state==="red"&&j.building.current===909&&j.clashes[0].files[0]==="src/lib/dates.ts"&&j.landed[0].number===11&&j.checking[1]===13&&j.main.state==="green"?"yes":"no")})')"
# Spec 005, "Cost shows where a landing's time went": a landing's own lock and batch waits are sent, 0 when the queue did not track them.
eq "a landing's lock and batch waits are sent, 0 when the queue did not track them" "yes" "$(publish_json "" "" "" "" "$(printf '11\tFirst\tserial\t2026-10-22T18:00:00Z\tyes\t5\t9\t4\n12\tSecond\tbatch\t2026-10-22T18:05:00Z')" "" "" "" "" idle "" "" "" 2026-10-22T19:00:00Z | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(j.landed[0].lockSeconds===5&&j.landed[0].batchSeconds===9&&j.landed[0].gatherSeconds===4&&j.landed[1].gatherSeconds===0&&j.landed[1].lockSeconds===0&&j.landed[1].batchSeconds===0?"yes":"no")})')"
eq "a quote and a newline in a title survive" '"say \"hi\"\nthere"' "$(json_str "$(printf 'say "hi"
there')")"
po_body=$(publish_body "$po_say" "$po_open" "" "" "$po_json" yes)
eq "the first body explains the queue" "1" "$(printf '%s\n' "$po_body" | grep -c "This issue is the merge queue's own page")"
eq "a later body does not" "0" "$(publish_body "$po_say" "$po_open" "" "" "$po_json" no | grep -c "own page")"
eq "the body lists each open pull request with its sentence" "- #12 Add retries: green and waiting to merge" "$(printf '%s\n' "$po_body" | grep '^- #12')"
eq "the JSON block is read back out of the body" "yes" "$(published_json "$po_body" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{console.log(JSON.parse(s).version===1?"yes":"no")})')"
eq "the queue publishes as it drains and at its end" "2" "$(grep -c 'publish_now draining\|publish_now idle' "$mq_all")"
eq "the drain workflow may write issues" "1" "$(grep -c '^  issues: write' "$root/templates/.github/workflows/queue-drain.yml")"
eq "the queue label exists" "1" "$(grep -c 'mk "queue"' "$root/templates/scripts/labels.sh")"
# Rounds missed in a row and since when, kept in the queue's record (fixtures/clash-rounds).
. "$root/templates/scripts/ci/batch-lib.sh"
cr_dir="$root/tests/fixtures/clash-rounds"
eq "a change left out the first time starts at one round, now" "252	1	2026-10-31T09:00:00Z" "$(clash_rounds "$(cat "$cr_dir/none.record")" "252" 2026-10-31T09:00:00Z)"
eq "a change left out again counts one more round and keeps its first time; one left in leaves the record" "252	3	2026-10-30T18:00:00Z" "$(clash_rounds "$(cat "$cr_dir/two-rounds.record")" "252" 2026-10-31T09:00:00Z)"
eq "a round that leaves nothing out empties the record" "" "$(clash_rounds "$(cat "$cr_dir/two-rounds.record")" "" 2026-10-31T09:00:00Z)"
eq "a clash line gains its rounds and since from the record" "252	249	Water the beds on a schedule	src/lib/dates.ts	conflicts with #249	2	2026-10-30T18:00:00Z" "$(clash_with_rounds "$(printf '252\t249\tWater the beds on a schedule\tsrc/lib/dates.ts\tconflicts with #249')" "$(cat "$cr_dir/two-rounds.record")")"
eq "a clash line the record does not name is left as it is" "270	main			conflicts with main" "$(clash_with_rounds "$(printf '270\tmain\t\t\tconflicts with main')" "$(cat "$cr_dir/two-rounds.record")")"
cr_cl=$(awk -F'\t' 'NF >= 2 { printf "%s\t%s\t%s\t%s\t%s\tyes\t%s\t%s\n", $1, $2, $3, $4, $5, $6, $7 }' "$cr_dir/clashes")
eq "the published clash carries its rounds and since" "3|2026-10-30T18:00:00Z|1" "$(bm_json "" "$cr_cl" | bm_q '[j.clashes[0].rounds, j.clashes[0].since, j.version].join("|")')"
eq "a clash without rounds publishes nulls" "null|null" "$(bm_json "" "$bm_cl" | bm_q '[String(j.clashes[0].rounds), String(j.clashes[0].since)].join("|")')"
eq "the batch keeps the rounds record and publishes it with the clash" "2" "$(grep -c 'clash_rounds \|clash_with_rounds ' "$root/templates/scripts/ci/queue/batch.sh")"
eq "publish-state reads the rounds and since from the clashes file" "1" "$(grep -c '\$5, \$6, \$7; next' "$root/templates/scripts/ci/publish-state.sh")"
# A landing that moves the plugin's version is tagged, so its release starts.
rt_before='{
  "name": "garden-plugin",
  "version": "0.32.0",
  "dependencies": { "x": { "version": "9.9.9" } }
}'
rt_after=$(printf '%s' "$rt_before" | sed 's/"0.32.0"/"0.33.0"/')
eq "a version moved by the merge is tagged with the prefix" "plugin-v0.33.0" "$(release_tag "$rt_before" "$rt_after" plugin-v)"
eq "a merge that leaves the version is not tagged" "" "$(release_tag "$rt_before" "$rt_before" plugin-v)"
eq "a package that first appears is tagged" "plugin-v0.33.0" "$(release_tag "" "$rt_after" plugin-v)"
eq "a merge that removes the package is not tagged" "" "$(release_tag "$rt_before" "" plugin-v)"
eq "a workflow on such tags wants them" "yes" "$(release_tag_wanted "on:
  push:
    tags: ['plugin-v*']" plugin-v)"
eq "a project without such a workflow gets no tag" "no" "$(release_tag_wanted "on:
  push:
    branches: [main]" plugin-v)"
eq "every landing's deploy step tags first, with the queue's write token" "2" "$(grep -c 'tag_releases "\$1" "\$d_end"\|gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/tags/' "$root/templates/scripts/ci/queue/deploy.sh")"
# A retry is a flake only on the same head and body, with a test step failed.
eq "a rule check step is not a test" "yes" "$(rule_check_step 'Fail when a screen changes and its mock does not')"
eq "a test step is a test" "no" "$(rule_check_step 'Run the shell-1 part')"
eq "same head, same body, a test failed: a flake" "yes" "$(retry_is_flake "$(printf 'abc\tb1\tRun the shell-1 part')" abc b1)"
eq "a rule check on the body passed after the body was edited: not a flake" "no" "$(retry_is_flake "$(printf 'abc\tb1\tFail when a screen changes and its mock does not')" abc b2)"
eq "only rule checks failed, nothing changed: not a flake" "no" "$(retry_is_flake "$(printf 'abc\tb1\tFail when a file is deleted without a stated reason;Say what failed')" abc b1)"
eq "a new head commit fixed it: not a flake" "no" "$(retry_is_flake "$(printf 'abc\tb1\tRun the shell-1 part')" def b1)"
eq "no record of the failure: not a flake" "no" "$(retry_is_flake "" abc b1)"
eq "unread steps on the same head and body count as a test" "yes" "$(retry_is_flake "$(printf 'abc\tb1\t')" abc b1)"
rf_cl=$(flaky_log_add '' 2026-10-31 412 'job:checks' failed)
rf_cl=$(flaky_log_add "$rf_cl" 2026-10-31 412 'job:checks' cleared)
rf_cl=$(flaky_log_add "$rf_cl" 2026-10-31 412 'job:checks' passed)
eq "a cleared pass ends the failures before it without a flake" "" "$(flaky_offenders "$rf_cl" 1)"
eq "a pass is recorded cleared when retry_is_flake says no" "1" "$(grep -c 'rf_result=cleared' "$root/templates/scripts/ci/queue/runs.sh")"

# #4423: how long the batch took to gather and when its run was asked for, from its own batch.state.
eq "gathered: the batch says how long it took to put together and when its run started" "95|2026-10-26T07:40:00Z" "$(bm_json "$(batch_from_state "$(cat "$bm_dir/gathered.state")" 5 8 12 runner-2)" | bm_q '[j.batch.gatherSeconds, j.batch.startedAt].join("|")')"
eq "gathered: a batch that never said says nothing" "|" "$(bm_json "$bm_test" | bm_q '[j.batch.gatherSeconds, j.batch.startedAt].join("|")')"

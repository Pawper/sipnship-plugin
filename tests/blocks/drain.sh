section 'drain'
. "$root/templates/scripts/ci/batch-lib.sh"
open='41	false	MERGEABLE	green	main
42	false	MERGEABLE	pending	main
43	true	MERGEABLE	green	main
44	false	CONFLICTING	green	main
45	false	MERGEABLE	green	release
46	false	UNKNOWN	green	main
47	false	MERGEABLE	red	main
48	false	MERGEABLE	pending	main'
eq "green, not draft, not conflicting, aimed at main" "41
46" "$(drain_candidates "$open" main)"
eq "a pull request already tried is not picked again" "46" "$(drain_candidates "$open" main '41')"
eq "running ones are counted, drafts and other bases are not" "2" "$(drain_waiting "$open" main)"
eq "nothing open, nothing picked" "" "$(drain_candidates '' main)"
eq "red pull requests get one retry" "47" "$(drain_retry "$open" main '')"
eq "a red pull request already retried is not retried again" "" "$(drain_retry "$open" main '47')"
eq "a conflict needs attention at once" "44	has conflicts with main" "$(drain_attention "$open" main '')"
eq "red again after its retry needs attention" "44	has conflicts with main
47	failed CI twice" "$(drain_attention "$open" main '47')"
eq "drafts and other bases never need attention here" "" "$(drain_attention "43	true	CONFLICTING	red	main
45	false	CONFLICTING	red	release" main '43 45')"

# #5052: a change red on its newest commit, its one retry spent, with main ahead by a landing newer than that red run.
# Rows: pr, behind, main epoch, red run epoch, marked, main sha, held.
rb_rows=$(printf '61\tyes\t2000\t1000\t-\taaa\tno\n62\tyes\t2000\t1000\t-\taaa\tno\n63\tyes\t900\t1000\t-\taaa\tno\n64\tno\t2000\t1000\t-\taaa\tno\n')
eq "a red change behind a landing newer than its red run is picked, one at a time, the lowest first" "61" "$(red_behind_pick "$rb_rows")"
eq "a change already brought up to this landing, or one held or paused, is skipped" "62" "$(red_behind_pick "$(printf '61\tyes\t2000\t1000\taaa\taaa\tno\n62\tyes\t2000\t1000\t-\taaa\tno\n')")"
eq "a held change is never picked" "" "$(red_behind_pick "$(printf '61\tyes\t2000\t1000\t-\taaa\tyes\n')")"
eq "a landing older than the red run, or no gap behind main, picks nothing" "" "$(red_behind_pick "$(printf '63\tyes\t900\t1000\t-\taaa\tno\n64\tno\t2000\t1000\t-\taaa\tno\n')")"
eq "a new landing is brought in again once" "61" "$(red_behind_pick "$(printf '61\tyes\t3000\t1000\taaa\tbbb\tno\n')")"
eq "the mark a note leaves is read back" "abc123" "$(red_behind_marks "$(red_behind_note abc123)")"

# The hold is off by default: a drain lands what is green at once, and a
# change still in its checks is the next drain's. The words below are a
# project's that turned it on (QUEUE_HOLD_MINUTES above 0).
eq "by default one green with others running is not held: it lands now" "no no" "$(drain_hold 1 3) $(round_hold=yes drain_hold 2 1)"
# A green change a round leaves is named with why; one with no reason lands.
. "$root/templates/scripts/ci/queue/passed.sh"
po_open=$(printf '51\tfalse\tMERGEABLE\tgreen\tmain\n52\tfalse\tMERGEABLE\tgreen\tmain\n53\tfalse\tCONFLICTING\tgreen\tmain\n54\ttrue\tMERGEABLE\tgreen\tmain\n55\tfalse\tMERGEABLE\tgreen\trelease\n56\tfalse\tMERGEABLE\tpending\tmain\n')
eq "a green change already tried, with no kept reason, says so rather than point at a blank (#2398)" "52	this drain already tried it last round; the reason was not kept this time, and the next drain tries it again
53	it conflicts with main; its agent merges main in first" "$(drain_passed_over "$po_open" main 51 52 '' '')"
eq "with its real reason kept from the attempt, that is said instead" "52	the required check \"CI passed\" is pending on its head commit; GitHub refuses the merge until it passes" "$(drain_passed_over "$po_open" main 51 52 '' '' "$(printf '52\tthe required check "CI passed" is pending on its head commit; GitHub refuses the merge until it passes\n')" | sed -n 1p)"
# tried_why_of reads an attempt's own "#NUMBER OUTCOME: WHY" lines (batch_line), landed ones clearing
# any reason they had, so a reproduction built from a real drain's log is a fixture, not a guess.
tw_log=$(printf '#51 waiting: its checks are still running; waiting for them (up to 60 minutes), then merging\n#51 not merged: the required check "CI passed" is pending on its head commit; GitHub refuses the merge until it passes\n#52 merged serially: main moved only outside its classes\n')
eq "the last line for a pull request is kept, and one that landed carries an empty reason (cleared)" "51	the required check \"CI passed\" is pending on its head commit; GitHub refuses the merge until it passes
52	" "$(tried_why_of "$tw_log")"
eq "a pull request an attempt never mentions keeps its old reason; one it says landed clears it" "51	still red" "$(tried_why_merge "$(printf '51\tstill red\n52\tan old reason\n')" "$(printf '52\t\n')")"
# #2915: a drain found one green change and the next round said "Nothing is green yet", with no word of the first.
eq "a green change the attempt never named is said to go back, never left in silence" "  #2836 was green and picked, but the attempt said nothing of it; it is put back for the next round." "$(round_fates 2836 '')"
eq "one that landed says so, and one that did not says why" "  #51 did not land: GitHub refused the merge
  #52 landed." "$(round_fates '51 52' "$(printf '#51 not merged: GitHub refused the merge\n#52 merged serially: alone\n')")"
eq "a member merged into a batch branch is added to the batch, never said landed (#3599)" "  #61 was added to the batch; it lands when the batch does." "$(round_fates 61 "$(printf '#61 merged into the batch\n')")"
eq "and once the batch itself merged, it is landed" "  #61 landed." "$(round_fates 61 "$(printf '#61 merged into the batch\n#61 merged via batch #70\n')")"
eq "a drain out of working time says that, not a bare exit status" ", because the drain ran out of working time before it finished" "$(QUEUE_DRAIN_DEADLINE=1; child_end_words 61 "$(printf '1\tstarting\n')")"
eq "a batch with nothing built is never over its assembly time, a long assembly stops taking more (#3599)" "no yes yes no" "$(. "$root/templates/scripts/ci/queue/gather.sh"; b_merged=0; b_asm_start=1; a=$(batch_assembly_over && echo yes || echo no); b_merged=3; b=$(batch_assembly_over && echo yes || echo no); b_asm_start=$(date +%s); QUEUE_DRAIN_DEADLINE=$(( $(date +%s) + 60 )); c=$(batch_assembly_over && echo yes || echo no); QUEUE_DRAIN_DEADLINE=$(( $(date +%s) + 3000 )); d=$(batch_assembly_over && echo yes || echo no); echo "$a $b $c $d")"
# The assembly window counts the members' own work, not the queue's bookkeeping (#5458). The shape of the drain that cut a batch of one with six green:
# the cut's publish pass took 208 s, a member about 187 s of its own work, and a publish while members join 265 s (one follows every second member: the wait between them runs from a publish's end, #6016). A clock that is only a number (NOW).
as_sim() ( . "$root/templates/scripts/ci/queue/gather.sh"
  date() { if [ "$1" = +%s ]; then echo "$NOW"; else command date "$@"; fi; }
  batch_note() { :; }; publish_now() { NOW=$((NOW + PUB)); }; say() { SAID="$SAID$*|"; }
  NOW=1000; PUB=208; b_merged=0; b_asm_start=$NOW; b_asm_skip=0; SAID=""; unset QUEUE_DRAIN_DEADLINE; QUEUE_BATCH_PICTURE_SECONDS=100000
  batch_publish now
  PUB=265
  for as_i in 1 2 3 4 5 6; do
    if batch_assembly_over; then batch_assembly_say "$as_i" "1 2 3 4 5 6"; break; fi
    NOW=$((NOW + 187)); batch_moment building; batch_member_in; b_merged=$((b_merged + 1))
  done
  printf '%s|%s' "$b_merged" "$SAID" )
eq "six green, pictures sent beside the batch, members of about three minutes: the window takes what eight minutes of member work fits, and says what it left" "4|The batch stopped taking changes: 561 s of its 8 minutes went on merging, checking and waiting for 4 member(s) (0 s spent telling SipNShip are not counted); 2 green change(s) wait for the next batch.|" "$(as_sim)"
eq "the window starts at the first member's merge, with the bookkeeping before it forgotten" "1000 0 0" "$( . "$root/templates/scripts/ci/queue/gather.sh"; date() { if [ "$1" = +%s ]; then echo "$NOW"; else command date "$@"; fi; }; NOW=500; b_merged=0; b_asm_start=$NOW; b_asm_skip=300; NOW=1000; batch_member_in; echo "$b_asm_start $b_asm_skip $b_merged")"
eq "the drain's own deadline still ends it with three minutes left, whatever the window says" "yes" "$( . "$root/templates/scripts/ci/queue/gather.sh"; date() { if [ "$1" = +%s ]; then echo "$NOW"; else command date "$@"; fi; }; NOW=1000; b_merged=2; b_asm_start=1000; b_asm_skip=0; QUEUE_DRAIN_DEADLINE=1120; batch_assembly_over && echo yes || echo no)"
eq "the closing line is said once" "1" "$( . "$root/templates/scripts/ci/queue/gather.sh"; say() { echo "$*" >> "$SUITE_TMP_ROOT/as-said"; }; rm -f "$SUITE_TMP_ROOT/as-said"; b_merged=1; batch_assembly_say 2 "2 3"; batch_assembly_say 3 "2 3"; wc -l < "$SUITE_TMP_ROOT/as-said" | tr -d ' ')"
eq "a red part that judged nothing is started again once, a real failure is not (#3635)" "yes no" "$(. "$root/templates/scripts/ci/queue/gather.sh"; gh() { printf '##[error]Nothing in the change was judged; re-run this job.\n##[error]Process completed with exit code 1.\n'; }; a=$(batch_judged_nothing 1 && echo yes || echo no); gh() { printf '##[error]FAIL planter grid\n##[error]Nothing in the change was judged\n'; }; b=$(batch_judged_nothing 1 && echo yes || echo no); echo "$a $b")"
eq "and it reaches the drain's log through tried_why_record" "1" "$(say() { printf '%s\n' "$*"; }; flaky_dir=$SUITE_TMP_ROOT/fates; mkdir -p "$flaky_dir"; tried_why_record '' 5 2899 | grep -c '#2899 was green and picked')"
# #2865: a Land next the queue refused was never answered, so it read "Landing next" for hours.
eq "a refusal's reason is read from the attempt's own output" "it adds migration 0026_frost_alerts.sql, which is not in the manual in SETUP.md; run it, mark it Done in the manual on this branch, then queue it again" "$(request_refused "$(printf '#187 merged serially: alone\n#188 refused: it adds migration 0026_frost_alerts.sql, which is not in the manual in SETUP.md; run it, mark it Done in the manual on this branch, then queue it again\n')" 188)"
eq "a change that landed, or another's refusal, is no refusal" "|" "$(request_refused '#188 merged serially: alone' 188)|$(request_refused '#1880 refused: it releases 1.4.0' 188)"
eq "every path that lands a request (Land now alone, a proven one) answers a refusal, in both copies; Land next and Land now on several land in the round" "2 2" "$(grep -c 'request_refused "$rq_out"' "$root/templates/scripts/ci/queue/requests.sh" | tr -d ' ') $(grep -c 'request_refused "$rq_out"' "$root/../scripts/ci/queue/requests.sh" | tr -d ' ')"
eq "a draft, another base and a change in its checks are not named" """$(drain_passed_over "$po_open" main "$(printf '51\n52\n53')" '' '' '' | cut -f1 | tr '\n' ' ' | sed 's/ $//')"
eq "with main red, the green changes not landing say the fix lands first" "51	main is red (issue #60); the change that fixes it lands first" "$(drain_passed_over "$po_open" main '' '52 53' '' 60 | sed -n 1p)"
eq "with a rush standing, they say it lands first" "51	a rush change (#57) lands first, and this one right after" "$(drain_passed_over "$po_open" main '' '52 53' 57 '' | sed -n 1p)"
eq "a green change with no reason to stay has an empty reason" "51	" "$(drain_passed_over "$po_open" main '' '52 53' '' '' | sed -n 1p)"
po_dir=$SUITE_TMP_ROOT/passed; mkdir -p "$po_dir"
po_out=$(say() { printf '%s\n' "$*"; }; flaky_dir=$po_dir; open=$po_open; base=main; pick=52; tried=""; rush_now=""; rm_issue=""; round=1; passed_round; printf 'pick=%s n=%s\n' "$(printf '%s' "$pick" | tr '\n' ' ')" "$passed_n")
eq "a green change with no reason to stay is added to the round's landing, and said" "pick=51 52 n=1" "$(printf '%s\n' "$po_out" | tail -n 1)"
eq "the one in conflict is said in the log with its reason" "1" "$(printf '%s\n' "$po_out" | grep -c '^round 1: #53 is green and does not land in this round: it conflicts with main')"
eq "and kept for the Queue tab" "53" "$(cut -f1 "$po_dir/passed.tsv")"
eq "the Queue tab's row for it says why, and keeps its state" "53	Watering reminders	green	green, and not in this landing: it conflicts with main; its agent merges main in first" "$(passed_open_say "$(printf '53\tWatering reminders\tgreen\tgreen and waiting to merge\n56\tFrost alerts\twaiting\tstill running CI\n')" "$(cat "$po_dir/passed.tsv")" | sed -n 1p)"
eq "other rows are as they were" "56	Frost alerts	waiting	still running CI" "$(passed_open_say "$(printf '53\tWatering reminders\tgreen\tgreen and waiting to merge\n56\tFrost alerts\twaiting\tstill running CI\n')" "$(cat "$po_dir/passed.tsv")" | sed -n 2p)"
eq "the drain names what it leaves every round, and the publisher shows it" "1 1" "$(grep -c 'drain_main_rerun; redmain_round; passed_round;' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'passed_open_say "\$open_tsv"' "$root/templates/scripts/ci/publish-state.sh")"
# A round reads the kept reason of a pull request it already tried, from tried-why.tsv, so the round
# after the one above (where #52 lands and #51 is still only tried, not yet attempted) says why #51
# did not land last time instead of a placeholder (#2398).
po_dir2=$SUITE_TMP_ROOT/passed2; mkdir -p "$po_dir2"
printf '51\tits run is queued (a new attempt)\n' > "$po_dir2/tried-why.tsv"
po_out2=$(say() { printf '%s\n' "$*"; }; flaky_dir=$po_dir2; open=$po_open; base=main; pick=52; tried=51; rush_now=""; rm_issue=""; round=2; passed_round; printf 'pick=%s' "$(printf '%s' "$pick" | tr '\n' ' ')")
eq "the kept reason is said for the pull request already tried, not the placeholder" "1 0" "$(printf '%s\n' "$po_out2" | grep -c 'round 2: #51 is green and does not land in this round: its run is queued') $(printf '%s\n' "$po_out2" | grep -c 'the reason was not kept')"
eq "the drain records why a tried pull request did not land after every attempt" "1" "$(grep -c 'tried_why_record "\$round_out"' "$root/templates/scripts/ci/merge-queue.sh")"
# A change tried and not landed is counted across drains; after three tries it is marked for a fix agent or an ask, with the cost (#2412).
tm1=$(tries_merge "" "$(printf '51\tstill pending\n')" 130)
eq "a failed try is counted, with its minutes rounded up" "51	1	3" "$tm1"
eq "a second failed try adds one and the minutes" "51	2	6" "$(tries_merge "$tm1" "$(printf '51\tstill pending\n')" 180)"
eq "a landed change is dropped; one never mentioned keeps its count" "52	1	3" "$(tries_merge "$(printf '51\t2\t6\n52\t1\t3\n')" "$(printf '51\t\n')" 60)"
eq "a first failed try says when it tries again" "51	Could not land: still pending; trying again at 4:10 PM" "$(passed_could_not "$(printf '51\tstill pending\n')" "$(printf '51\t1\t3\n')" '4:10 PM')"
eq "the third failed try asks for a fix agent or an ask, with the minutes" "51	Could not land after 3 tries: still pending; it needs a fix agent or an ask, and the tries cost about 9 runner minutes" "$(passed_could_not "$(printf '51\tstill pending\n')" "$(printf '51\t3\t9\n')" '4:10 PM')"
eq "a change never tried keeps its reason" "53	it conflicts with main" "$(passed_could_not "$(printf '53\tit conflicts with main\n')" "$(printf '51\t3\t9\n')" '4:10 PM')"
eq "the Queue tab shows a could-not-land line as it is" "51	Pots	green	Could not land: still pending; trying again at 4:10 PM" "$(passed_open_say "$(printf '51\tPots\tgreen\tgreen and waiting to merge\n')" "$(printf '51\tCould not land: still pending; trying again at 4:10 PM\n')")"
# The fallback case's reason (tried-why.tsv) reaches the Queue tab card too (#2953); passed.tsv wins where both name a change.
eq "the publisher reads tried-why.tsv beside passed.tsv, in both copies" "1 1" "$(grep -c 'tried-why.tsv' "$root/templates/scripts/ci/publish-state.sh" | tr -d ' ') $(grep -c 'tried-why.tsv' "$root/../scripts/ci/publish-state.sh" | tr -d ' ')"
pa_dir=$SUITE_TMP_ROOT/passed3; mkdir -p "$pa_dir"; printf '53\tit conflicts with main\n' > "$pa_dir/passed.tsv"; printf '51\tits run is queued\n53\tstale reason\n' > "$pa_dir/tried-why.tsv"
pa_all=$({ cat "$pa_dir/passed.tsv" 2>/dev/null; awk -F'\t' 'NF >= 2 && $2 != "" { print $1 "\tCould not land: " $2 }' "$pa_dir/tried-why.tsv" 2>/dev/null; } | tr -d '\r' | awk -F'\t' '!s[$1]++')
eq "a change only the fallback case named carries its reason on its card" "51	Pots	green	Could not land: its run is queued" "$(passed_open_say "$(printf '51\tPots\tgreen\tgreen and waiting to merge\n')" "$pa_all")"
eq "passed.tsv's reason wins for a change both name" "it conflicts with main" "$(printf '%s\n' "$pa_all" | awk -F'\t' '$1 == 53 { print $2 }')"
eq "the published mode draining counts as a drain running""" "$(drain_due_reason "$(printf 'no\t0\tsuccess\t600\tdraining\t0\t1\t5000\t1000000\t2')")"
QUEUE_HOLD_MINUTES=10; export QUEUE_HOLD_MINUTES
eq "one green with others running: hold" "yes" "$(drain_hold 1 3)"
eq "two green: batch now, never one then the other" "no" "$(drain_hold 2 1)"
eq "three green: batch now" "no" "$(drain_hold 3 4)"
eq "nothing running: merge" "no" "$(drain_hold 1 0)"
eq "nothing green: nothing to hold" "no" "$(drain_hold 0 2)"

# A drain on a CI runner that only waits ends and frees the runner, saying
# what it waits on; one run by hand in a terminal waits as before.
. "$root/templates/scripts/ci/queue/wait.sh"
eq "by default no step holds, on a runner or in a terminal" "merge merge" "$(drain_wait_step end 1 2 60 1500 '' 0) $(drain_wait_step wait 1 2 60 1500 '' 0)"
eq "the 4:50 PM drain of that afternoon: one green, one in its checks, lands now" "merge" "$(drain_wait_step end 1 1 60 1500 '' 0)"
eq "on a runner the drain ends rather than wait" "end" "$(GITHUB_ACTIONS=true QUEUE_DRAIN_WAIT='' drain_wait_where)"
eq "in a terminal with no Queue drain workflow it waits" "wait" "$(GITHUB_ACTIONS='' QUEUE_DRAIN_WAIT='' QUEUE_DRAIN_WORKFLOW=/nowhere/queue-drain.yml drain_wait_where)"
eq "in a terminal of a project with the Queue drain workflow it ends too: a finished check starts the next drain" "end" "$(GITHUB_ACTIONS='' QUEUE_DRAIN_WAIT='' QUEUE_DRAIN_WORKFLOW="$root/templates/.github/workflows/queue-drain.yml" drain_wait_where)"
eq "QUEUE_DRAIN_WAIT chooses either way" "wait end" "$(GITHUB_ACTIONS=true QUEUE_DRAIN_WAIT=wait drain_wait_where) $(GITHUB_ACTIONS='' QUEUE_DRAIN_WAIT=end drain_wait_where)"
eq "on a runner, nothing green and others running: it ends" "end-wait" "$(drain_wait_step end 0 3 0 1500 '')"
eq "in a terminal: it waits two minutes" "wait" "$(drain_wait_step wait 0 3 0 1500 '')"
eq "on a runner, one green held for the others: it ends" "end-hold" "$(drain_wait_step end 1 2 60 1500 '')"
eq "in a terminal the hold waits" "hold" "$(drain_wait_step wait 1 2 60 1500 '')"
eq "two green: merge now, on a runner too" "merge merge" "$(drain_wait_step end 2 3 0 1500 '') $(drain_wait_step wait 2 3 0 1500 '')"
eq "one green, nothing running: merge" "merge" "$(drain_wait_step end 1 0 0 1500 '')"
eq "a hold past its bound merges" "merge" "$(drain_wait_step end 1 2 1500 1500 '')"
eq "others still running past the bound: stop" "stop stop" "$(drain_wait_step end 0 2 1500 1500 '') $(drain_wait_step wait 0 2 1500 1500 '')"
eq "nothing at all on a runner: done, with no minute's look" "done" "$(drain_wait_step end 0 0 0 1500 '')"
eq "in a terminal: one more look, then done" "look done" "$(drain_wait_step wait 0 0 0 1500 '') $(drain_wait_step wait 0 0 0 1500 1)"
# On a runner a drain never sleeps: whatever the counts and the round's hold, no step is a wait, a hold or a look.
dw_bad=""
for dw_g in 0 1 2 3; do for dw_w in 0 1 4; do for dw_h in 0 300 599 600 1500; do for dw_l in "" 1; do for dw_r in "" yes; do
  dw_s=$(round_hold=$dw_r drain_wait_step end $dw_g $dw_w $dw_h 1500 "$dw_l" 600)
  case "$dw_s" in wait|hold|look) dw_bad="$dw_bad $dw_g/$dw_w/$dw_h:$dw_s" ;; esac
done; done; done; done; done
eq "on a runner no combination of green, running and round hold sleeps" "" "$dw_bad"
eq "the round's hold ends a runner's drain too, and a member past the bound lands" "end-hold merge" "$(round_hold=yes drain_wait_step end 2 1 60 1500 '' 600) $(round_hold=yes drain_wait_step end 2 1 600 1500 '' 600)"
eq "a hold lasts as long as the green one has been green" "1600" "$(drain_held_for 5 1000 2600)"
eq "or the drain's own time when that is longer" "900" "$(drain_held_for 900 2500 2600)"
eq "no green time read: the drain's own time" "5" "$(drain_held_for 5 '' 2600)"
eq "so a green one past the bound is no longer held, on a runner" "merge" "$(drain_wait_step end 1 2 "$(drain_held_for 5 1000 2600)" 1500 '')"
# The hold has its own bound (QUEUE_HOLD_MINUTES, ten), apart from the drain's
# length: a batch's full run can outlast ten minutes, so it never cuts a drain.
eq "a hold past its own ten minutes merges, inside the drain's longer bound" "merge end-hold" "$(drain_wait_step end 1 2 600 1500 '' 600) $(drain_wait_step end 1 2 599 1500 '' 600)"
eq "the hold's bound never stops a wait for others" "end-wait stop" "$(drain_wait_step end 0 2 600 1500 '' 600) $(drain_wait_step end 0 2 1500 1500 '' 600)"
eq "the end line says what it waits on" "Nothing is green yet; waiting on 3 pull request(s) still running CI, whose checks are all queued for a runner. Ending here; a drain starts again when one of their checks finishes." "$(drain_end_line wait 3 yes)"
eq "a round that left green changes never says nothing is green" "Nothing more can land now (2 green, named above with why); waiting on 1 pull request(s) still running CI. Ending here; a drain starts again when one of their checks finishes." "$(passed_n=2 drain_end_line wait 1 no)"
eq "and for a hold, why the green one is held" "One pull request is green and 2 still running CI; it is held so a merge alone does not send them back round CI. Ending here to free this runner; a drain starts again when one of their checks finishes." "$(drain_end_line hold 2 no)"
# A change that only waits for the line, with no part started, is not "still running CI" (#4670).
eq "waiting words: all running CI, as before" "3 pull request(s) still running CI" "$(drain_waiting_say 3 0)"
eq "waiting words: none started, only waiting for the line" "1 pull request(s) waiting for the line to start their checks, none of them running yet" "$(drain_waiting_say 1 1)"
eq "waiting words: some of each" "2 pull request(s) still running CI and 1 waiting for the line to start their checks" "$(drain_waiting_say 3 1)"
eq "the end line says so" "Nothing is green yet; waiting on 1 pull request(s) waiting for the line to start their checks, none of them running yet. Ending here; a drain starts again when one of their checks finishes." "$(line_unstarted_n=1 drain_end_line wait 1 no)"
eq "the sign-off's waiting word is read as waiting" "yes no" "$(line_unstarted_say "$(printf "pending\tWaiting for SipNShip's line to check this change")") $(line_unstarted_say "$(printf 'success\tEvery check that ran is green.')")"
un_dir=$(mktemp -d); : > "$un_dir/unstarted-sha42"
eq "only the pending ones marked as waiting for the line are counted" "1" "$( pr_field() { printf 'sha%s' "$1"; }; flaky_dir=$un_dir; drain_unstarted "$open" main )"
rm -rf "$un_dir"
# The loop reads the step, and ends only between rounds: a batch the drain
# opened is waited for inside the batch, never left to a later drain.
mq_tpl="$root/templates/scripts/ci/merge-queue.sh"
eq "the drain loop takes its step from drain_wait_step and ends on end-hold and end-wait" "1 2" "$(grep -c 'step=\$(drain_wait_step ' "$mq_tpl") $(grep -c 'end-hold)\|end-wait)' "$mq_tpl")"
eq "the step is read before the round merges, never while its batch runs" "yes" "$(awk '/drain_wait_step /{ s = NR } /round_land "\$n" "\$pick"/{ b = NR } END { print (s && b && s < b) ? "yes" : "no" }' "$mq_tpl")"
eq "the batch still waits for its own full run, first and after a stopped part is started again" "12" "$(grep -c '^if batch_first_wait; then batch_ok=yes' "$root/templates/scripts/ci/queue/batch.sh")$(grep -c 'wait_for_run "\$batch_pr" "\$branch" || bw_code' "$root/templates/scripts/ci/queue/rescue.sh")"
eq "a batch an earlier run left open is settled by the next drain" "1 1 2" "$(grep -c 'old_batch_settle "\$bp"' "$mq_tpl") $(grep -c 'merged batch #\$1, left green by an earlier run' "$root/templates/scripts/ci/queue/old-batch.sh") $(grep -c 'is still running CI; its members' "$root/templates/scripts/ci/queue/old-batch.sh")"
eq "a batch in its full run ends the drain before anything else is merged or batched, so it is never superseded" "1 1 yes" "$(grep -c 'batch_in_run_ends "\$members" "\$round" && break' "$mq_tpl") $(grep -c '^batch_in_run_ends() {' "$root/templates/scripts/ci/queue/wait.sh") $(awk '/batch_in_run_ends "\$members"/{ g = NR } /listed=\$\(drop_members /{ d = NR } END { print (g && d && g < d) ? "yes" : "no" }' "$mq_tpl")"
eq "a batch left green by an earlier run tidies its members' worktrees too (the merge and the tidy are the shared old_batch_land, queue/old-batch.sh, #3576)" "1 1" "$(grep -c 'bsha=\$(old_batch_land_for "\$1" "\$bm" "\$bp_sha")' "$root/templates/scripts/ci/queue/old-batch.sh") $(grep -c 'tidy_worktree' "$root/templates/scripts/ci/queue/old-batch.sh")"
eq "the drain loads its waits" "1" "$(grep -c '\. "\$here/queue/wait.sh"' "$mq_tpl")"
eq "the hold is off by default, its own number, and bounds the hold, its words and its published limit" "1 1 1" "$(grep -c 'hold_minutes=\${QUEUE_HOLD_MINUTES:-0}' "$mq_tpl") $(grep -c '"$last_look" \$((hold_minutes \* 60)))' "$mq_tpl") $(grep -c 'hold_bound_said "$where" "$held_for" \$((hold_minutes \* 60)) .*drain_hold_note "$step" "$pick" "$held_for" \$((hold_minutes \* 60))$' "$mq_tpl")"
eq "the drain workflow sets the hold from a variable, off by default" "1" "$(grep -c "QUEUE_HOLD_MINUTES: \${{ vars.QUEUE_HOLD_MINUTES || '0' }}" "$root/templates/.github/workflows/queue-drain.yml")"

# A green change held for a batch says so: the time it is held until at the
# latest, as a log line and as the published "holds" (spec 001). The rule that
# holds it and the limit are unchanged; these only say it.
. "$root/templates/scripts/ci/publish-lib.sh"
hd_open=$(printf '188\tDates follow the builder time zone\tgreen\tgreen and waiting to merge\n189\tReminders for each bed\twaiting\tstill running CI\n190\tThe harvest chart loads faster\twaiting\tstill running CI\n191\tSign-in with Google\tred\tred\n')
hd_line=$(printf '188\t1793984400\t600\n')
eq "the bound is said in UTC, from when the change turned green, not as a promise of a minute" "no later than 17:10 UTC (10 minutes after it turned green)" "$(hold_bound_said end 300 600 1793984700)"
eq "in a terminal it counts from the drain's start" "no later than 18:25 UTC (90 minutes after this drain began)" "$(hold_bound_said wait 600 5400 1793984700)"
eq "the end line names the bound, and that the next drain lands it alone" "One pull request is green and 2 still running CI; it is held so a merge alone does not send them back round CI. It is held no later than 17:10 UTC (10 minutes after it turned green); once that time has passed, the next drain that runs lands it alone. Ending here to free this runner; a drain starts again when one of their checks finishes." "$(drain_end_line hold 2 no "$(hold_bound_said end 300 600 1793984700)")"
eq "the end line is as before when no bound is given" "One pull request is green and 2 still running CI; it is held so a merge alone does not send them back round CI. Ending here to free this runner; a drain starts again when one of their checks finishes." "$(drain_end_line hold 2 no)"
eq "the published hold: who, since when, until when at the latest, the limit, what it waits for" '[{"number":188,"heldSince":"2026-11-06T17:00:00Z","endsAt":"2026-11-06T17:10:00Z","limitMinutes":10,"waitingFor":[189,190]}]' "$(hold_json "$hd_open" "$hd_line")"
eq "the held row says it is held, and keeps its state" "188	Dates follow the builder time zone	green	green, held for a batch so a merge alone does not send the 2 changes still running CI back round CI" "$(hold_open_say "$hd_open" "$hd_line" | sed -n 1p)"
eq "the others' rows are as they were" "189	Reminders for each bed	waiting	still running CI" "$(hold_open_say "$hd_open" "$hd_line" | sed -n 2p)"
eq "green with nothing else running is not held: no hold is published" "[]" "$(hold_json "$(printf '188\tDates follow the builder time zone\tgreen\tg\n191\tSign-in with Google\tred\tred\n')" "$hd_line")"
eq "a hold line for a change that is no longer green publishes nothing" "[]" "$(hold_json "$(printf '188\tDates follow the builder time zone\twaiting\tw\n189\tReminders\twaiting\tw\n')" "$hd_line")"
eq "no hold line, no hold" "[]" "$(hold_json "$hd_open" "")"
eq "the hold is added to the state, which keeps its version" '{"version":1,"deploy":null,"holds":[]}' "$(hold_json_add '{"version":1,"deploy":null}' '[]' | tr -d '\n')"
hd_dir=$SUITE_TMP_ROOT/hold-note; mkdir -p "$hd_dir"
(flaky_dir=$hd_dir; drain_hold_note end-hold 188 300 1500)
eq "a round that holds writes the hold: the change, when its count began, the limit" "188 1500" "$(cut -f1,3 "$hd_dir/hold.tsv" | tr '\t' ' ' | tr -d '\n')"
(flaky_dir=$hd_dir; drain_hold_note merge 188 0 1500)
eq "a round that does not hold empties it" "0" "$(wc -c < "$hd_dir/hold.tsv" | tr -d ' ')"
eq "the drain notes every round and says the bound in its hold lines" "1 2" "$(grep -c 'drain_hold_note "\$step"' "$mq_tpl") $(grep -c '\$bound' "$mq_tpl")"
eq "the publisher adds the holds and says the held row" "1 1" "$(grep -c 'hold_json_add' "$root/templates/scripts/ci/publish-state.sh") $(grep -c 'hold_open_say' "$root/templates/scripts/ci/publish-state.sh")"
unset QUEUE_HOLD_MINUTES


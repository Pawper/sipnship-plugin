section 'a landing a drain starts never ends without a word, and a finished check on main starts a drain'
# #3152: a change left waiting for main's own check sat green for forty
# minutes, because that check finishing started no drain (the workflow only
# acted on a pull request's run). #3153: a landing the drain started ended
# under set -e with no word, since the child holds no lock and so no exit
# trap, and its last line never reached the round.
lq_wf=$(grep -v '^ *#' "$root/templates/.github/workflows/queue-drain.yml")
eq "both jobs also run when the default branch's own check finishes, green or red" "2 2" "$(printf '%s\n' "$lq_wf" | grep -c "workflow_run.head_branch == github.event.repository.default_branch") $(printf '%s\n' "$lq_wf" | grep -c "default_branch && (github.event.workflow_run.conclusion == 'success' || github.event.workflow_run.conclusion == 'failure')")"
eq "a pull request's own run still starts one only when it ended green or red" "2" "$(printf '%s\n' "$lq_wf" | grep -c ") && (github.event.workflow_run.conclusion == 'success'")"
eq "the drain names whose check it waits for: main's, and what happens when it passes" "1 0" "$(grep -c "main's own check is \$ms_word.* this lands when it passes" "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'its own check is' "$root/templates/scripts/ci/queue/serial.sh")"
# "Trying again at" is kept: the time it says is the frequent schedule's own
# stuck-green minutes, and a change green and unheld that long is a reason to start a drain.
eq "the time a card promises and the time the schedule acts on are one setting" "1 1" "$(grep -c 'QUEUE_DUE_STUCK_MINUTES:-10' "$root/templates/scripts/ci/queue/passed.sh") $(grep -c 'QUEUE_DUE_STUCK_MINUTES:-10' "$root/templates/scripts/ci/queue/rules-due.sh")"
eq "the schedule asks every ten minutes" "1" "$(printf '%s\n' "$lq_wf" | grep -c 'cron: "3,13,23,33,43,53 \* \* \* \*"')"
eq "a change green and unheld past those minutes, with no drain running, owes a drain" "1 change(s) have been green and unheld for over 10 minutes and did not land" "$(. "$root/templates/scripts/ci/queue/rules-due.sh"; drain_due_reason "$(printf 'no\t0\tsuccess\t900\tidle\t0\t1\t60\t1000\t1')")"
# The words for a landing that printed nothing carry how it ended.
lq_fates() { ( . "$root/templates/scripts/ci/queue/passed.sh"; round_fates "$@" ); }
eq "a landing that ended with no line says its exit status and last step" '  #7 was green and picked, but the attempt said nothing of it, and the landing ended with exit status 1 after the step "landing #7: recording its checks"; it is put back for the next round.' "$(lq_fates 7 '' "$(printf '1\tlanding #7: recording its checks')")"
eq "with no status kept, the words are as they were" '  #7 was green and picked, but the attempt said nothing of it; it is put back for the next round.' "$(lq_fates 7 '' '')"
eq "of two landings, the one whose last step names the change is read" '  #7 was green and picked, but the attempt said nothing of it, and the landing ended with exit status 1 after the step "landing #7: waiting for a quiet main"; it is put back for the next round.' "$(lq_fates 7 '' "$(printf '0\tlanding #8: merging it\n1\tlanding #7: waiting for a quiet main')")"
eq "a landing that did say what became of the change is read as before" '  #7 did not land: main is red' "$(lq_fates 7 '#7 not merged: main is red' "$(printf '1\tlanding #7: merging it')")"
# land_child keeps what a child printed, its exit status and its last step.
lc_dir=.scratch/land-child.$$; mkdir -p "$lc_dir"
printf '%s\n' 'echo "hello from the landing"' 'echo "landing #7: merging it" > "$flaky_dir/child.step"' 'exit 3' > "$lc_dir/child.sh"
lc_out=$(LIB="$root/templates/scripts/ci/queue/lone.sh" DIR="$lc_dir" sh -c '. "$LIB"; flaky_dir=$DIR; export flaky_dir; log_file=$DIR/log; land_child --serial 7' "$lc_dir/child.sh")
eq "land_child returns what the child printed" "hello from the landing" "$lc_out"
eq "land_child keeps the child's exit status and its last step" "$(printf '3\tlanding #7: merging it')" "$(cat "$lc_dir/child.status")"
# #3694: a landing's lines reach the run's log (stderr) as they are said, each with a clock time, and still come back whole.
lc_dir3=.scratch/land-live.$$; mkdir -p "$lc_dir3"
printf '%s\n' 'echo "first line"' 'n=0; while [ ! -f "$DIR/go" ] && [ "$n" -lt 100 ]; do n=$((n+1)); sleep 0.1; done' 'echo "last line"' > "$lc_dir3/slow.sh"
printf '%s\n' 'echo "early line"' 'echo "landing #7: assembling" > "$flaky_dir/child.step"' 'kill -9 $$' > "$lc_dir3/cut.sh"
lc_run() { LIB="$root/templates/scripts/ci/queue/lone.sh" DIR="$lc_dir3" sh -c '. "$LIB"; flaky_dir=$DIR; export flaky_dir DIR; log_file=$DIR/log; land_child --serial 7' "$1" > "$2" 2> "$3"; }
lc_run "$lc_dir3/slow.sh" "$lc_dir3/slow.out" "$lc_dir3/slow.err" & lc_pid=$!
lc_n=0; while ! grep -q 'first line' "$lc_dir3/slow.err" 2>/dev/null && [ "$lc_n" -lt 100 ]; do lc_n=$((lc_n+1)); sleep 0.1; done
lc_early=$(grep -c 'last line' "$lc_dir3/slow.err")
: > "$lc_dir3/go"; wait "$lc_pid"
eq "a landing's first line is in the log before its last is printed" "0" "$lc_early"
eq "each live line is marked and carries a clock time" "2" "$(grep -cE '^live [0-9]{2}:[0-9]{2}:[0-9]{2} (first|last) line$' "$lc_dir3/slow.err")"
eq "the returned text is the child's lines, unmarked" "first line
last line" "$(cat "$lc_dir3/slow.out")"
: > "$lc_dir3/child.status"
lc_run "$lc_dir3/cut.sh" "$lc_dir3/cut.out" "$lc_dir3/cut.err"
eq "a landing killed part way leaves its earlier lines in the log" "1" "$(grep -c 'early line' "$lc_dir3/cut.err")"
eq "its exit status and last step are kept as before" "$(printf '137\tlanding #7: assembling')" "$(tail -n 1 "$lc_dir3/child.status")"
rm -rf "$lc_dir3"
# A landing that ends under set -e says so, and leaves its last step.
lc_end=$(LIB="$root/templates/scripts/ci/queue/lone.sh" DIR="$lc_dir" sh -c 'set -e; . "$LIB"; flaky_dir=$DIR; queue_step="landing #7: merging it"; trap queue_child_exit EXIT; false' 2>&1)
eq "a landing that stops says its exit status and the step it was at" "merge-queue.sh stopped (exit 1) during: landing #7: merging it" "$lc_end"
# #3209: a line that does not say landed is never read as landed; a silent landing says how it ended; a stuck round owes a drain.
lq_pass() { ( . "$root/templates/scripts/ci/queue/passed.sh"; "$@" ); }
eq "an attempt's line with no colon and no landed word is not landed" "3205	left for later" "$(lq_pass tried_why_of "$(printf '#3205 left for later\n')")"
eq "such a line reaches the round's words as not landed" "  #3205 did not land: left for later" "$(lq_pass round_fates 3205 "$(printf '#3205 left for later\n')")"
lc_dir2=.scratch/land-silent.$$; mkdir -p "$lc_dir2"
printf '%s\n' 'exit 0' > "$lc_dir2/silent.sh"
lc_silent=$(LIB="$root/templates/scripts/ci/queue/lone.sh" DIR="$lc_dir2" sh -c '. "$LIB"; flaky_dir=$DIR; export flaky_dir; log_file=$DIR/log; land_child --batch 3205 3207' "$lc_dir2/silent.sh")
eq "a batch attempt that prints nothing says so for each change, never silence" '#3205 not tried: the landing printed nothing and ended with exit status 0 after the step "starting"
#3207 not tried: the landing printed nothing and ended with exit status 0 after the step "starting"' "$lc_silent"
eq "and the round reads those as not landed" "  #3205 did not land: the landing printed nothing and ended with exit status 0 after the step \"starting\"" "$(lq_pass round_fates 3205 "$lc_silent")"
eq "a round that tried green changes and moved nothing owes a drain while tries are left" "yes" "$(lq_pass drain_again_wanted "$(printf '3205\t1\t3\n')" 3205 3)"
eq "not once the tries are used up" "no" "$(lq_pass drain_again_wanted "$(printf '3205\t3\t9\n')" 3205 3)"
eq "nor for a change the drain did not try" "no" "$(lq_pass drain_again_wanted "$(printf '3205\t1\t3\n')" 3300 3)"
eq "and keeps that step for the drain" "landing #7: merging it" "$(cat "$lc_dir/child.step")"
rm -rf "$lc_dir"
# End to end, the way the drain runs it: a child, the drain's variables set,
# its output captured; a green change two commits behind main, main green, and
# a flaky test the queue has seen twice whose issue cannot be filed. That ended
# the landing with nothing printed and nothing merged.
lq_dir=$PWD/.scratch/landing.$$
sh "$root/tests/fixtures/queue-landing/build.sh" "$lq_dir" "$root/templates" "$root/tests/fixtures/queue-landing/flaky.tsv" >/dev/null 2>&1
lq_abs=$lq_dir
lq_out=$(cd "$lq_abs/r" && PATH="$lq_abs/bin:$PATH" STUB_LOG="$lq_abs/gh.log" STUB_ROOT="$lq_abs" QUEUE_IN_DRAIN=1 QUEUE_LOCKED=1 QUEUE_FROM_COPY=1 QUEUE_NO_REMOTE_LOCK=1 timeout 120 sh scripts/ci/merge-queue.sh --serial --base main 7 2>&1 | tr -d '\r')
eq "the landing prints a line about the change, never nothing" "yes" "$([ -n "$lq_out" ] && printf '%s\n' "$lq_out" | grep -q '^#7 ' && echo yes || echo no)"
eq "the change lands though the flaky test's issue could not be filed" "1" "$(grep -c -- '-X PUT repos/{owner}/{repo}/pulls/7/merge' "$lq_abs/gh.log")"
eq "the issue was asked for, so the case was the one that ended it" "yes" "$(grep -q -- '-X POST repos/{owner}/{repo}/issues' "$lq_abs/gh.log" && echo yes || echo no)"
rm -rf "$lq_dir"

# #4472: a landing that stopped with no word left no row, so no try was counted and no next drain started.
eq "a picked change its attempt never named gets a row saying how its landing ended" "$(printf '4466\tthe attempt said nothing of it, and the landing ended with exit status 1 after the step "landing #4466: deciding whether main moved under it"')" "$(lq_pass silent_tries 4466 '' "$(printf '1\tlanding #4466: deciding whether main moved under it')")"
eq "one the attempt did name gets none" "" "$(lq_pass silent_tries 7 '#7 not merged: main is red' '')"
lq_rec=.scratch/silent-try.$$; mkdir -p "$lq_rec"
printf '1\tlanding #4466: deciding whether main moved under it\n' > "$lq_rec/child.status"
lq_pass_rec() { ( . "$root/templates/scripts/ci/queue/passed.sh"; flaky_dir=$lq_rec; say() { :; }; tried_why_record "" 5 4466; cat "$lq_rec/tries.tsv" ); }
eq "recorded, the silent stop is one try" "4466	1	1" "$(lq_pass_rec)"
eq "and with a try left, the drain's end starts the next drain" "yes" "$(lq_pass drain_again_wanted "$(cat "$lq_rec/tries.tsv")" 4466 3)"
rm -rf "$lq_rec"

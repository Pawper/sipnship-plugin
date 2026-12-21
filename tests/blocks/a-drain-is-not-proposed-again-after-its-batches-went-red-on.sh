section 'a drain is not proposed again after its batches went red on the same commits (drive)'
. "$root/scripts/drive/red-batch-lib.sh"
rb_t=$(printf '\t')
rb_round=$(printf 'drain 71 72\t(green for 40 minutes; one drain lands them)\nstop: proposal ready for approval\n')
rb_shas=$(printf '71\taaa\n72\tbbb\n73\tccc\n')
rb_rows=$(printf '71\taaa\tmain1\ttest/palette.test.ts > keeps the rooftop bed colours\n72\tbbb\tmain1\ttest/palette.test.ts > keeps the rooftop bed colours\n')
rb_out=$(red_batch_goals "$rb_round" "$rb_rows" "$rb_shas" main1)
eq "two changes red alone on the same test and main: no drain" "0" "$(printf '%s\n' "$rb_out" | grep -c '^drain ')"
eq "the cause is named as a fix for main, with the test" "1" "$(printf '%s\n' "$rb_out" | grep -c '^fix-main batch.*test/palette.test.ts > keeps the rooftop bed colours')"
eq "the stop line stays last" "stop: proposal ready for approval" "$(printf '%s\n' "$rb_out" | tail -n 1)"
eq "main moved: the drain is proposed again" "drain 71 72" "$(red_batch_goals "$rb_round" "$rb_rows" "$rb_shas" main2 | sed -n 1p | cut -f1)"
eq "a new push takes that change back into the drain; the other still waits, named as a fix for its pull request" "drain 72 / 1" "$(red_batch_goals "$rb_round" "$rb_rows" "$(printf '71\taaa\n72\tzzz\n')" main1 | awk -F'\t' '/^drain /{ d = $1 } /^fix-pr /{ n++ } END { print d " / " n }')"
eq "a lone red change is named as a fix for its pull request" "1" "$(red_batch_goals "$rb_round" "$(printf '72\tbbb\tmain1\tjob tests (shell-1)\n')" "$rb_shas" main1 | grep -c '^fix-pr 72	.*job tests (shell-1)')"
eq "the others in the drain stay in it" "drain 71" "$(red_batch_goals "$rb_round" "$(printf '72\tbbb\tmain1\tjob tests (shell-1)\n')" "$rb_shas" main1 | sed -n 1p | cut -f1)"
eq "no red batch recorded: the round passes unchanged" "$rb_round" "$(red_batch_goals "$rb_round" "" "$rb_shas" main1)"
eq "the landing line for a blocked change loses it too" "0" "$(red_batch_goals "$(printf 'landing 71: green; the queue lands them, and a drain is proposed if they sit 15 minutes\nstop: x\n')" "$rb_rows" "$rb_shas" main1 | grep -c '^landing ')"
eq "the plan reads the queue's record and the approval reads the plan" "1" "$(grep -c 'red_batch_goals "$round" "$(cat .scratch/queue/red-batches.tsv' "$root/scripts/drive/plan.sh")"
# The queue's side: the same cause on two changes on one main is main's.
. "$root/templates/scripts/ci/queue/halve.sh"; . "$root/templates/scripts/ci/self-issue-lib.sh"
eq "two pull requests red on one test on one main: that test is the cause" "test/palette.test.ts > keeps the rooftop bed colours${rb_t}71 72" "$(red_batch_common "$rb_rows")"
eq "different tests: no common cause" "" "$(red_batch_common "$(printf '71\taaa\tmain1\ttest A\n72\tbbb\tmain1\ttest B\n')")"
eq "the same test on different mains: no common cause" "" "$(red_batch_common "$(printf '71\taaa\tmain1\ttest A\n72\tbbb\tmain2\ttest A\n')")"
eq "a lone red change is not main's" "" "$(red_batch_common "$(printf '71\taaa\tmain1\ttest A\n')")"
rb_dir=$(mktemp -d)
rb_main_cause() (
  flaky_dir=$rb_dir; main_red_issue() { printf '%s' "$rb_open"; }
  gh_write() { echo "FILED $*" | cut -c1-120 >> "$rb_dir/filed"; echo 4321; }
  gh() { :; } # no issue open yet
  state_label() { echo state:ready; }; project_label_form() { echo x; }
  red_batch_main_cause
)
printf '%s\n' "$rb_rows" > "$rb_dir/red-batches.tsv"
rb_open= rb_said=$(rb_main_cause)
eq "the queue says main is the likely cause and opens the red-main issue" "1 1" "$(printf '%s\n' "$rb_said" | grep -c 'main is the likely cause; opened the red-main issue #4321') $(grep -c FILED "$rb_dir/filed")"
rb_open=1815 rb_said=$(rb_main_cause)
eq "with the red-main issue already open it only says so" "1 1" "$(printf '%s\n' "$rb_said" | grep -c 'already open') $(grep -c FILED "$rb_dir/filed")"
# A red job's one line names the failing test, even when the last lines are something else.
. "$root/templates/scripts/ci/failure-lib.sh"
rb_log=$(printf 'RUN  v2\n FAIL  test/palette.test.ts > keeps the rooftop bed colours\nAssertionError: expected red\n'; i=0; while [ "$i" -lt 40 ]; do printf '.bed-%s { color: #3a7d44; }\n' "$i"; i=$((i + 1)); done)
rb_ann=$(failure_annotation tests 'Run the shell-1 part' "$(failure_lines "$rb_log" "$(printf '%s\n' "$rb_log" | tail -n 30)")")
eq "a failing test the last lines do not show leads the annotation" "1" "$(printf '%s\n' "$rb_ann" | grep -c 'FAIL  test/palette.test.ts > keeps the rooftop bed colours%0A')"
eq "a failing test the last lines show is not said twice" "1" "$(failure_lines "$rb_log" "$(printf '%s\n' "$rb_log" | head -n 5)" | grep -c 'test/palette.test.ts')"
eq "no failing test named: the last lines pass through" "x" "$(failure_lines "all fine" x)"
eq "the report reads the whole log for the failing tests" "1" "$(grep -c 'failure_lines "$(cat "$2")"' "$root/templates/scripts/ci/failure-report.sh")"


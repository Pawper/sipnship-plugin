# The run's setup, clearing the old run folders and merging the queue's texts, is one Node program
# (tests/suite-setup.mjs, #6752), tried here on folders of its own.
section 'the old run folders are cleared and the queue texts merged by one Node program (6752)'
ss_dir=$(mktemp -d)
mkdir -p "$ss_dir/run-1" "$ss_dir/run-2" "$ss_dir/other-3"
touch "$ss_dir/run-1/seed.txt"
touch -d '3 days ago' "$ss_dir/run-1" "$ss_dir/other-3" 2>/dev/null || touch -t 202001010000 "$ss_dir/run-1" "$ss_dir/other-3"
node "$root/tests/suite-setup.mjs" clear-old "$ss_dir"
eq "a run folder over a day old goes, a new one and a folder not named run stay" "other-3 run-2" \
  "$(ls "$ss_dir" | join_lines)"
node "$root/tests/suite-setup.mjs" clear-old "$ss_dir/none"
eq "a folder that is not there is no error" "0" "$?"
ss_ci="$root/templates/scripts/ci"
node "$root/tests/suite-setup.mjs" merge "$root" "$ss_dir/q.sh" "$ss_dir/b.sh"
eq "the batch text is the batch library then each rules file, sorted" "yes" \
  "$(cat "$ss_ci/batch-lib.sh" $(ls "$ss_ci"/queue/rules-*.sh | sort) | cmp -s - "$ss_dir/b.sh" && printf yes || printf no)"
eq "without its arguments the program says so and fails" "2" "$(node "$root/tests/suite-setup.mjs" merge 2>/dev/null; echo $?)"
eq "the queue text is its libraries in sourcing order, then the main script" "yes" \
  "$(q="$ss_ci/queue"; cat "$q/state.sh" "$q/rate-lib.sh" "$q/answer.sh" "$q/requests.sh" "$q/rush.sh" "$q/runs.sh" "$q/quiet-main.sh" "$q/choose.sh" "$q/held.sh" "$q/batch-held.sh" "$q/rerun.sh" "$q/rescue.sh" "$q/serial.sh" "$q/checkout.sh" "$q/batch.sh" "$q/tc-cache.sh" "$q/deploy.sh" "$q/attention.sh" "$q/wait.sh" "$q/passed.sh" "$q/lone.sh" "$ss_ci/merge-queue.sh" | cmp -s - "$ss_dir/q.sh" && printf yes || printf no)"
mkdir -p "$ss_dir/.scratch/tests-tmp/run-9/deeper" "$ss_dir/.scratch/tests-tmp/keep"
node "$root/tests/suite-setup.mjs" clean-root "$ss_dir/.scratch/tests-tmp/run-9/deeper"
node "$root/tests/suite-setup.mjs" clean-root "$ss_dir/.scratch/tests-tmp/keep"
eq "a folder inside a run's root, and one not named run, are left alone" "yes yes" \
  "$([ -d "$ss_dir/.scratch/tests-tmp/run-9/deeper" ] && printf yes) $([ -d "$ss_dir/.scratch/tests-tmp/keep" ] && printf yes)"
node "$root/tests/suite-setup.mjs" clean-root "$ss_dir/.scratch/tests-tmp/run-9"
eq "a run's own root is removed whole" "no" "$([ -d "$ss_dir/.scratch/tests-tmp/run-9" ] && printf yes || printf no)"

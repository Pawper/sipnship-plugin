section 'a batch the line failed where no change reaches is sent again once (6137)'
# Maya's rooftop-garden app: batch #900 carries #40 "Water the beds" (scripts/water.sh) and #42 "Shade the seedlings".
# The line's "shell-2" part failed on one test that is no fault of the machine; the line stopped "app" before it ran.
lr_t="$root/templates/scripts/ci"; lr_q="$lr_t/queue"; lr_dir=$(mktemp -d)
lr_rules=$(printf '%s\n' '!parts scripts,ci packages=sh check.sh' '!parts plugin shell-1=sh tests/run.sh --part shell-1; shell-2=sh tests/run.sh --part shell-2' 'plugin plugin/*' 'ci scripts/ci/*' 'scripts scripts/*' 'app packages/*')
lr_first=https://github.com/o/r/actions/runs/700; lr_second=https://github.com/o/r/actions/runs/800
# As the line's own job writes it: the whole part in one step, so no group before the error names a test step.
printf '%s\n' '2026-12-25T13:43:58.0Z ##[group]Place the parts on the Linux machine when one is online' '2026-12-25T13:43:58.0Z ##[endgroup]' \
  '2026-12-25T13:43:58.1Z Part shell-2: cd plugin && sh tests/run.sh --fail-fast --part shell-2' \
  '2026-12-25T13:43:58.2Z  FAIL  test/beds.test.ts > waters every bed' \
  '2026-12-25T13:43:58.25Z Part shell-2 ended with exit code 1: a test failed (exit 1).' \
  '2026-12-25T13:43:58.3Z ##[error]Process completed with exit code 1.' > "$lr_dir/test.log"
printf '%s\n' '2026-12-25T13:43:58.1Z ##[group]Check the rules' '2026-12-25T13:43:58.3Z ##[error]Process completed with exit code 1.' > "$lr_dir/rule.log"
sed 's/exit code 1: a test failed (exit 1)/exit code 124: it ran out of its time bound (exit 124)/' "$lr_dir/test.log" > "$lr_dir/ended.log"
# lr_heads PART RUN...: the head's words, newest first: each run's red sign-off, then the part's own.
lr_heads() {
  lr_part=$1; shift; : > "$lr_dir/statuses"
  for lr_u in "$@"; do printf 'CI passed\tfailure\tFailed: %s.\t%s#x\n' "$lr_part" "$lr_u" >> "$lr_dir/statuses"; done
  printf 'CI part: %s\tfailure\tFailed: %s.\t%s#x\n' "$lr_part" "$lr_part" "$lr_first" >> "$lr_dir/statuses"
}
# lr_do CODE: CODE in the queue's own functions with GitHub stubbed; a note posted is what the next read of notes gives.
lr_do() {
  ( . "$lr_t/lib.sh"; . "$lr_t/reach-lib.sh"; . "$lr_t/run-lib.sh"; . "$lr_q/rules-cause.sh"; . "$lr_q/line-batch.sh"; . "$lr_q/batch-land.sh"
    MACHINE_FAULTS_FILE="$lr_t/machine-faults.txt"; batch_pr=900; rules=$lr_rules; carried=$(printf '40\tWater the beds\n42\tShade the seedlings\n')
    say() { echo "$*"; }
    queue_note_post() { printf '%s\n' "$2" > "$lr_dir/note"; }
    gh_write() { printf '%s\n' "$*" >> "$lr_dir/calls"; }
    gh() { case "$*" in
      *issues/900/comments*) [ ! -f "$lr_dir/note" ] || cat "$lr_dir/note" ;;
      *pulls/40/files*) echo scripts/water.sh ;;
      *pulls/42/files*) echo "$lr_files42" ;;
      *actions/runs/700/jobs*) echo 71 ;;
      *jobs/71/logs*) cat "$lr_dir/$lr_log.log" ;;
      *statuses*) cat "$lr_dir/statuses" ;;
      *) return 1 ;;
    esac }
    lr_log=${lr_log:-test}; lr_files42=${lr_files42:-scripts/ci/shade.sh}; eval "$1" )
}
lr_again() { if lr_do 'line_again 900 abc >/dev/null'; then echo waits; else echo closes; fi; }

lr_heads shell-2 "$lr_first"
eq "a test in a part no change reaches is sent again, once, and the line is told" "waits 1 1 1" \
  "$(lr_again) $(grep -c 'only in tests (shell-2), which none of the changes in this batch reach' "$lr_dir/note") $(grep -c "^First run: $lr_first\$" "$lr_dir/note") $(grep -c 'labels\[\]=queue:line-again' "$lr_dir/calls")"
eq "the failed test is named on the batch" "1" "$(grep -c 'Second try test: test/beds.test.ts > waters every bed' "$lr_dir/note")"
eq "while no second result is in it is still waited for" "waits" "$(lr_again)"
lr_heads shell-2 "$lr_second" "$lr_first"
eq "the same part failing again closes the batch, both runs named" "closes 1" \
  "$(lr_again) $(lr_do 'batch_second_said 900' | grep -c "first run $lr_first, second run $lr_second")"
rm -f "$lr_dir/note" "$lr_dir/calls"; lr_heads shell-2 "$lr_first"
eq "a part a change reaches closes at once, with no note and no label" "closes no no" \
  "$(lr_files42=plugin/beds.sh; export lr_files42; lr_again) $([ -f "$lr_dir/note" ] && echo yes || echo no) $([ -f "$lr_dir/calls" ] && echo yes || echo no)"
eq "a rule check, a part that ended for another reason, or a log that cannot be read, closes at once" "closes closes closes" \
  "$(lr_log=rule lr_again) $(rm -f "$lr_dir/note"; lr_log=ended lr_again) $(rm -f "$lr_dir/note"; lr_heads shell-2 ''; lr_again)"
rm -rf "$lr_dir"

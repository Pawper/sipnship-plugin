section 'a batch the line failed for a timed-out test waits for the second run, once (6126)'
# The words and numbers of a real batch (#6122): the line's "app" part, job "dispatched (app) for #6122", failed on one
# browser test that ran out of time, and the line stopped the shell-2 part before it ran.
la_t="$root/templates/scripts/ci"; la_q="$la_t/queue"; la_dir=$(mktemp -d); mkdir -p "$la_dir/q"
la_first=https://github.com/o/r/actions/runs/51795014314; la_second=https://github.com/o/r/actions/runs/51800000000
printf '%s\n' '2026-12-25T13:43:58.1Z ##[group]Tests for this class' \
  '2026-12-25T13:43:58.2Z  FAIL  test/design-mock-fits-built.test.ts > fits its frame whole' \
  "2026-12-25T13:43:58.3Z $(printf '\033')[31m     → Test timed out in 60000ms." > "$la_dir/timeout.log"
printf '%s\n' '2026-12-25T13:43:58.2Z  FAIL  test/beds.test.ts > waters the beds' '2026-12-25T13:43:58.3Z AssertionError: expected 3 to be 4' > "$la_dir/real.log"
# la_heads RED_RUNS...: the head's words, newest first, as GitHub gives them after jq.
la_heads() {
  : > "$la_dir/statuses"
  for la_u in "$@"; do printf 'CI passed\tfailure\tFailed: app. Never ran: shell-2.\t%s#on-ad0\n' "$la_u" >> "$la_dir/statuses"; done
  printf 'CI part: shell-2\terror\tNot run: this change'"'"'s checks ended without it\t%s#on-ad0\nCI part: app\tfailure\tFailed: app. Passed: none.\thttps://github.com/o/r/actions/runs/51793786778#on-ad0\n' "$la_first" >> "$la_dir/statuses"
}
# la_do CODE: CODE in the queue's own functions, GitHub stubbed; a note posted is what the next read of notes gives.
la_do() {
  ( . "$la_q/rules-cause.sh"; . "$la_q/line-batch.sh"; . "$la_q/batch-land.sh"
    MACHINE_FAULTS_FILE="$la_t/machine-faults.txt"; batch_pr=900; say() { echo "$*"; }
    queue_note_post() { printf '%s\n' "$2" > "$la_dir/note"; }
    gh() { case "$*" in
      *issues/900/comments*) [ ! -f "$la_dir/note" ] || cat "$la_dir/note" ;;
      *pulls/900*) echo abc ;;
      *actions/runs/51793786778/jobs*) echo 160121016073 ;;
      *jobs/160121016073/logs*) cat "$la_dir/$la_log.log" ;;
      *'select(.context == "CI passed")'*) awk -F'\t' '$1 == "CI passed" { print $2 "\t" $3 }' "$la_dir/statuses"; ;;
      *statuses*) cat "$la_dir/statuses" ;;
      *) return 1 ;;
    esac }
    la_log=${la_log:-timeout}; eval "$1" )
}
la_again() { if la_do 'line_again 900 abc >/dev/null'; then echo waits; else echo closes; fi; }

la_heads "$la_first"
eq "a timed-out test is waited for, and said so on the batch in plain words" "waits 1 1" \
  "$(la_again) $(grep -c 'because of a test that ran out of time on a busy machine' "$la_dir/note") $(grep -c "^First run: $la_first\$" "$la_dir/note")"
eq "while no second result is in it is still waited for, and nothing more is noted" "waits" "$(la_again)"
la_heads "$la_second" "$la_first"
eq "the second run failing closes the batch, both runs named" "closes 1" \
  "$(la_again) $(la_do 'batch_second_said 900' | grep -c "first run $la_first, second run $la_second")"
la_heads "$la_first"; sed -i 's/line-again [0-9]* /line-again 1 /' "$la_dir/note"
eq "a second result that never comes is not waited past the queue's own wait" "closes" "$(la_again)"
rm -f "$la_dir/note"; la_heads "$la_second" "$la_first"
eq "a head already red twice is not waited on, even with the note unread" "closes" "$(la_again)"
rm -f "$la_dir/note"; la_heads "$la_first"
eq "a failure the list does not name closes at once, with no note" "closes no" \
  "$(la_log=real; la_again) $([ -f "$la_dir/note" ] && echo yes || echo no)"

# The wait itself: red for a timeout, then the second run's green; the batch is not closed in between.
la_heads "$la_first"; printf 'CI passed\tsuccess\tPassed: app.\t%s\n' "$la_second" > "$la_dir/next"
eq "the queue's wait for the line goes on past the first red and takes the second word" "0 1" \
  "$(la_do 'QUEUE_LINE_POLL_SECONDS=0; line_switch_live() { [ ! -f "$la_dir/next" ] || mv "$la_dir/next" "$la_dir/statuses"; echo on; }; line_batch_wait abc > "$la_dir/said"; echo $?') $(grep -c 'waiting for the line to run the failed parts once more' "$la_dir/said")"

# The list's timeout line is for the line's retry alone: a change's own cause reading never re-runs a hang for it.
la_cause() { ( . "$la_q/rules-cause.sh"; MACHINE_FAULTS_FILE="$la_t/machine-faults.txt"; outside_cause "$(printf 'app\tfailure\tTests for this class\t%s' "$1")" ); }
eq "a change's own checks are not re-run for a timed-out test; a lost runner still is" "|a runner lost mid-run" \
  "$(la_cause 'Test timed out in 60000ms.')|$(la_cause 'lost communication with the server')"
eq "the line reads the timeout from the same list" "1" "$(grep -c '^a test that ran out of time on a busy machine	Test timed out' "$la_t/machine-faults.txt")"
rm -rf "$la_dir"

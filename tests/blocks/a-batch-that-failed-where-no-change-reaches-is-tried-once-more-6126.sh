section 'a batch that failed only where no change reaches is tried once more (6126)'
# The sample project is Maya's rooftop-garden app: batch #900 carries #40 "Water the beds" and #42 "Shade the
# seedlings", both scripts; its "app" job fails on one test that timed out.
st_t="$root/templates/scripts/ci"; st_q="$st_t/queue"; st_dir=$(mktemp -d)
st_rules=$(printf '%s\n' '!parts scripts,ci packages=sh check.sh' '!parts plugin shell-1=sh tests/run.sh --part shell-1; shell-2=sh tests/run.sh --part shell-2' 'plugin plugin/*' 'ci scripts/ci/*' 'scripts scripts/*' 'app packages/*')
st_choice() { ( . "$st_t/lib.sh"; . "$st_t/reach-lib.sh"; . "$st_q/batch-land.sh"; second_try_choice "$(printf "$1")" "$(printf "$2")" "$st_rules" ); }
st_app='app\tTests for this class\t7'

eq "a timed-out test in a part no change reaches is tried again" "yes" "$(st_choice "$st_app" 'scripts/water.sh\nscripts/ci/shade.sh')"
eq "a failure in a part one change reaches is not" "no no no" \
  "$(st_choice "$st_app" 'scripts/water.sh\npackages/web/beds.ts') $(st_choice 'tests (packages)\tRun the packages part\t7' 'scripts/water.sh') $(st_choice 'tests (shell-2)\tRun the shell-2 part\t7' 'plugin/beds.sh')"
eq "a part none reaches is tried again, on either kind of machine" "yes yes" \
  "$(st_choice 'tests (shell-2)\tRun the shell-2 part\t7' 'packages/web/beds.ts') $(st_choice 'tests-linux (packages)\tRun the packages part\t7' 'packages/web/beds.ts')"
eq "a rule check, a step that is no test, a lost machine, an unknown part or file, or one reached job among several: never" "no no no no no no" \
  "$(st_choice 'checks\tFail when a change deletes a test\t7' 'scripts/water.sh') $(st_choice 'app\tType-check\t7' 'scripts/water.sh') $(st_choice 'app\t\t7' 'scripts/water.sh') $(st_choice 'tests (seeds)\tRun the seeds part\t7' 'scripts/water.sh') $(st_choice "$st_app" 'garden.txt') $(st_choice "$st_app\ntests (packages)\tRun the packages part\t8" 'scripts/water.sh')"

# The drain that wakes to a red batch, with GitHub stubbed: the run's attempt, its failed jobs, each change's files.
st_stub() {
  . "$st_t/lib.sh"; . "$st_t/reach-lib.sh"; . "$st_t/run-lib.sh"; . "$st_q/batch-land.sh"; . "$st_q/rules-batch.sh"; . "$st_q/wake-batch.sh"
  flaky_dir=$st_dir/q; mkdir -p "$flaky_dir"; round=1; settled=""; members=""; in_run=""; rules=$st_rules
  say() { echo "$*"; }
  queue_note_post() { printf '%s\n' "$2" >> "$st_dir/notes"; }
  close_pr() { printf 'closed %s: %s\n' "$1" "$2" >> "$st_dir/calls"; }
  gh_write() { printf '%s\n' "$*" >> "$st_dir/calls"; }
  latest_run() { printf '501\tcompleted\n'; }
  check_lines() { printf 'app\tfailure\nCI passed\tfailure\n'; }
  line_statuses() { :; }
  batch_red() { echo "batch_red $1" >> "$st_dir/calls"; }
  gh() {
    case "$*" in
      *"/issues/900/comments"*second-try*) awk '/merge-queue:second-try/ { f = 1 } /^Flake:/ { f = 0 } f' "$st_dir/notes" 2>/dev/null || true ;;
      *"/issues/900/comments"*) echo 0 ;;
      *"/pulls/900 "*head.ref*) echo batch-900 ;;
      *"/pulls/40/files"*) echo scripts/water.sh ;;
      *"/pulls/42/files"*) cat "$st_dir/files42" ;;
      *"/runs/501/jobs"*) printf 'app\tTests for this class\t7\nCI passed\tReport once for every job\t9\n' ;;
      *"/jobs/7/logs"*) echo '2026-12-25T13:50:00.1Z  FAIL  test/beds.test.ts > waters every bed' ;;
      *"/actions/runs/501 "*) echo "$(cat "$st_dir/attempt") https://github.test/garden/actions/runs/501" ;;
      *"/pulls/"*title*) echo "a change" ;;
    esac
  }
}
st_reset() { rm -rf "$st_dir"/*; echo scripts/shade.sh > "$st_dir/files42"; echo 1 > "$st_dir/attempt"; }
st_red() { ( st_stub; old_batch_red 900 "40 42" shaX; echo "in_run=[$(echo $in_run)]" ) 2>&1; }

st_reset; st_said=$(st_red)
eq "the failed jobs are run again once, the batch stays open and nothing is closed or halved" "1 0 0 1" \
  "$(grep -c '^run rerun 501 --failed' "$st_dir/calls") $(grep -c '^closed' "$st_dir/calls") $(grep -c '^batch_red' "$st_dir/calls") $(printf '%s\n' "$st_said" | grep -c 'in_run=\[900\]')"
eq "the batch's note says a second try was made, why, and which test failed" "1 1 1" \
  "$(grep -c 'none of the changes in this batch reach' "$st_dir/notes") $(grep -c 'runs/501/attempts/1' "$st_dir/notes") $(grep -c '^Second try test: test/beds.test.ts > waters every bed' "$st_dir/notes")"
( st_stub; batch_flake_record 900 )
eq "when it passes and lands, the test is recorded as flaky where the audit reads it" "1 1" \
  "$(grep -c '^Flaky test: test/beds.test.ts > waters every bed' "$st_dir/notes") $(grep -c 'labels\[\]=flaky-test' "$st_dir/calls")"

: > "$st_dir/calls"; echo 2 > "$st_dir/attempt"; st_red > /dev/null
eq "the same failure twice closes the batch, naming both runs, with no third try" "1 1 1 0" \
  "$(grep -c '^closed 900' "$st_dir/calls") $(grep '^closed 900' "$st_dir/calls" | grep -c 'runs/501/attempts/1, second try .*runs/501/attempts/2') $(grep -c '^batch_red' "$st_dir/calls") $(grep -c 'rerun' "$st_dir/calls")"

st_reset; echo packages/web/shade.ts > "$st_dir/files42"; st_red > /dev/null
eq "a failure in a part a change's files reach is not tried again: closed and halved as before" "0 1 1 0" \
  "$(grep -c 'rerun' "$st_dir/calls") $(grep -c '^closed 900' "$st_dir/calls") $(grep -c '^batch_red' "$st_dir/calls") $(grep -c 'second try' "$st_dir/calls")"
st_reset; ( st_stub; batch_flake_record 900 )
eq "a batch that landed with no second try records nothing" "" "$(cat "$st_dir/notes" "$st_dir/calls" 2>/dev/null)"

# The run that waits for its batch takes the same second try and lands when it passes.
st_reset
st_said=$( ( st_stub; rest_rollup_named() { echo failed; }; batch_rerun_wanted() { return 1; }; batch_again_wait() { echo waited; }; sleep() { :; }
  batch_pr=900; branch=batch-900; batch_sha=shaX; batch_ok=no; carried=$(printf '40\tWater the beds\n42\tShade the seedlings\n'); batch_try_again; echo "ok=$batch_ok" ) 2>&1 )
eq "a waiting run starts the failed jobs once, waits and finds it green" "1 1 1" \
  "$(grep -c '^run rerun 501 --failed' "$st_dir/calls") $(printf '%s\n' "$st_said" | grep -c '^waited') $(printf '%s\n' "$st_said" | grep -c '^ok=yes')"
rm -rf "$st_dir"

# A click in the browser that ran out of time (the screens part) gets the same one more run, and only the line's: the
# queue's own cause reading leaves it out, so a page that really covers a link is not excused again and again.
st_click='2026-12-25T14:19:27.8Z swap-check: could not drive the page: locator.click: Timeout 30000ms exceeded.'
st_said=$( (. "$st_q/rules-cause.sh"; export MACHINE_FAULTS_FILE="$st_t/machine-faults.txt"
  printf '%s\n' "$st_click" | machine_fault_clean | grep -ciE -- "$(sed -n 's/^a test that ran out of time on a click[^\t]*\t//p' "$MACHINE_FAULTS_FILE" | tr -d '\r')"
  printf '%s\n' "$st_click" | machine_fault_clean | grep -ciE -- "$(machine_fault_ere)") | tr '\n' ' ')
eq "a browser click that timed out is run once more by the line, and is no machine fault to the queue" "1 0 " "$st_said"

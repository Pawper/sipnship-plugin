#!/bin/sh
# Tests for the pure part of every script in this repository.
# Run from the repository root with: sh tests/run.sh
# Needs only sh and awk, like the scripts themselves.
#
#   --fail-fast   end at the first block with a failure, naming it and its
#                 failing lines (a pull request's run; main runs everything)
#   --touching FILE...   run only the parts with a block that names any of the
#                 files (paths as git prints them); says which, and the total
#   --block NAME  run only the one block called NAME (the name its section line
#                 gives): the way on when a whole part is not yours to run
#   --part NAME   run only one part: one of the names in tests/parts.txt (CI runs the
#                 three side by side); the prelude and summary run in each
#
# Where the machine has a Linux beside Windows (WSL), a block or part is tried
# there first, from a copy of the working tree as it stands, because Windows
# starts a block's many small processes 15 to 25 times slower; a block that
# fails or cannot run there is run the usual way and that is its result, and
# the run says which. Nothing is installed or set up. SIPNSHIP_TEST_PLACE=usual
# runs everything the usual way. See tests/linux-door.sh.

# A Linux CI runner starts its steps with SIGPIPE ignored, which a person's terminal never does: a writer into a
# pipe that closed then gets "I/O error" and goes on, where it should end, and a block that leans on the trap
# (a loop piped into head) never ends. The suite runs as a person's shell does, with the signal at its default;
# run.sh starts itself once again that way where env can (coreutils 8.31 or later), and says nothing.
if [ -z "${SIPNSHIP_PIPE_RESET:-}" ] && [ "$(uname -s 2>/dev/null)" = Linux ]; then
  SIPNSHIP_PIPE_RESET=1; export SIPNSHIP_PIPE_RESET
  if env --default-signal=PIPE true >/dev/null 2>&1; then exec env --default-signal=PIPE "${BASH:-sh}" "$0" "$@"; fi
fi

# A sandbox the suite makes with git init names its first branch as the machine's own settings say, "master" on a
# fresh Linux and "main" on a configured one; a clone of a bare repository then has no branch to check out. The suite
# says it once for every git it starts, unless the run was handed settings of its own.
if [ -z "${GIT_CONFIG_COUNT:-}" ]; then GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=init.defaultBranch GIT_CONFIG_VALUE_0=main; export GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0; fi

root=${RUN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
. "$root/hooks/scripts/lib.sh"
. "$root/hooks/scripts/budget-rest-lib.sh"
. "$root/hooks/scripts/agent-model-lib.sh"
. "$root/templates/status/lib.sh"
. "$root/templates/scripts/ci/lib.sh"
. "$root/templates/scripts/ci/git-bounded-lib.sh"
. "$root/tests/parts-lib.sh"
. "$root/tests/turn-lib.sh"
. "$root/tests/set-up-lib.sh"
. "$root/tests/linux-door.sh"
# Sourced again by their blocks; here too, so each part has them.
. "$root/templates/scripts/ci/batch-lib.sh"
. "$root/templates/scripts/ci/run-lib.sh"
. "$root/templates/scripts/ci/drain-unmatched-lib.sh"
. "$root/hooks/scripts/session-brief-lib.sh"
. "$root/hooks/scripts/session-brief-fast.sh"
. "$root/hooks/scripts/subscribed-lib.sh"

fail_fast=no
part=
block_only=
touching=
touched=
suite_start=$(date +%s)
# The drive's worktree check writes a probe folder; the suite never does beside the checkout.
export WORKTREE_ACCESS_CHECK=off
# design-check.sh's own watchdog (90s by default) is a production safety net
# against a real hang; these fixtures are tiny and the check normally finishes
# in well under a second, but on a busy build machine sharing this one with
# other parts, full checks and builds, a run can occasionally take long enough
# to trip a 90s budget anyway, which aborts the script early and reads back as
# an empty result rather than a hang (sipnship#3139: "a file deeper in the
# folder and .title set from script fail too" read 0 instead of 2 this way).
# The suite's own invocations get a much larger budget; a genuine infinite
# loop would still be caught, just later.
export DESIGN_CHECK_SECONDS=600
while [ $# -gt 0 ]; do
  case "$1" in
    --fail-fast) fail_fast=yes ;;
    --part) part=$2; shift ;;
    --part=*) part=${1#--part=} ;;
    --block) block_only=$2; shift ;;
    --block=*) block_only=${1#--block=} ;;
    --touching)
      touching=yes; shift
      while [ $# -gt 0 ]; do
        case "$1" in --*) break ;; esac
        touched="${touched:+$touched }$1"; shift
      done
      continue ;;
    *) printf 'unknown option: %s\n' "$1"; exit 2 ;;
  esac
  shift
done
# Main's full run (scripts/ci/test-parts.sh all) runs every block.
[ "$CI_FULL_RUN" = yes ] && fail_fast=no

# One temp root for the whole run, inside the project's ignored scratch
# area (which a machine's antivirus exclusions cover), never the system
# Temp folder: every file a test makes there leaves kernel records for as
# long as it exists. Every block's mktemp lands here through TMPDIR, and the
# run removes this root, and nothing else, when it ends or is interrupted.
# A part run by the outer process shares the outer run's root.
suite_tmp_clean() {
  case "$SUITE_TMP_ROOT" in
    */.scratch/tests-tmp/run-*/*) return 0 ;;
    */.scratch/tests-tmp/run-*) [ -d "$SUITE_TMP_ROOT" ] && [ ! -L "$SUITE_TMP_ROOT" ] && rm -rf "$SUITE_TMP_ROOT" ;;
  esac
  return 0
}
# Only the process that creates SUITE_TMP_ROOT owns it; a --part child that
# inherits it from a --touching parent (#2063) must release its turn on exit
# but never delete the root the other parts still need.
suite_tmp_owner=no
if [ -z "$SUITE_TMP_ROOT" ]; then
  suite_tmp_owner=yes
  tt_base=$(git -C "$root" rev-parse --show-toplevel 2>/dev/null) || tt_base=$root
  # The shell's own form of the path (git prints C:/..., and a colon splits a PATH).
  tt_base=$(cd "$tt_base" && pwd)
  tt_dir="$tt_base/.scratch/tests-tmp"
  mkdir -p "$tt_dir"
  # A run killed outright leaves its root; roots over a day old are not any
  # run's now.
  find "$tt_dir" -maxdepth 1 -type d -name 'run-*' -mtime +0 2>/dev/null | while IFS= read -r tt_old; do
    SUITE_TMP_ROOT=$tt_old suite_tmp_clean
  done
  SUITE_TMP_ROOT="$tt_dir/run-$$"
  mkdir -p "$SUITE_TMP_ROOT"
  : > "$SUITE_TMP_ROOT/.spawned"
  trap 'suite_tmp_clean' EXIT
  trap 'exit 130' INT TERM HUP
fi
TMPDIR=$SUITE_TMP_ROOT
# A test never writes into a real checkout's queue state (.scratch/queue): its
# picture (names, sizes, times) at the start is compared at the end. Nothing is
# compared while a queue holds that checkout, whose own writes are not the test's.
queue_picture() {
  qp_d="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null || echo "$root/..")/.scratch/queue"
  if [ -f "$qp_d/lock" ]; then echo skipped; return 0; fi
  if [ ! -d "$qp_d" ]; then echo absent; return 0; fi
  ls -l --time-style=+%s "$qp_d" 2>/dev/null | awk 'NR > 1 { print $5, $6, $7 }' | cksum
}
queue_picture_before=$(queue_picture)
# The root sits inside the project's own checkout; a folder a test makes there
# must not find that checkout as its parent repository.
GIT_CEILING_DIRECTORIES=$SUITE_TMP_ROOT
export TMPDIR SUITE_TMP_ROOT GIT_CEILING_DIRECTORIES
# A test never reaches the machine's own saved service sign-in (the filing scripts open through the service where one exists, #3439).
export SIPNSHIP_HOME="$SUITE_TMP_ROOT/no-sipnship-home"
# A block runs headless (#4503): no session bus and no display, so nothing it starts (a browser, gh) can ask the
# desktop keyring for a key and draw a prompt over a person screen; gh looks for its sign-in in the run own folder.
unset DBUS_SESSION_BUS_ADDRESS DISPLAY WAYLAND_DISPLAY
GH_CONFIG_DIR="$SUITE_TMP_ROOT/no-gh-config"; export GH_CONFIG_DIR

# The queue is one main script and a library a step (templates/scripts/ci/queue/).
# Blocks that read its text read these two files: the libraries in sourcing
# order, then the main script (so a function is defined before its call).
mq_all=$SUITE_TMP_ROOT/merge-queue.all.sh
cat "$root"/templates/scripts/ci/queue/state.sh "$root"/templates/scripts/ci/queue/rate-lib.sh "$root"/templates/scripts/ci/queue/requests.sh "$root"/templates/scripts/ci/queue/rush.sh "$root"/templates/scripts/ci/queue/runs.sh "$root"/templates/scripts/ci/queue/quiet-main.sh "$root"/templates/scripts/ci/queue/choose.sh "$root"/templates/scripts/ci/queue/held.sh "$root"/templates/scripts/ci/queue/rerun.sh "$root"/templates/scripts/ci/queue/rescue.sh "$root"/templates/scripts/ci/queue/serial.sh "$root"/templates/scripts/ci/queue/checkout.sh "$root"/templates/scripts/ci/queue/batch.sh "$root"/templates/scripts/ci/queue/tc-cache.sh "$root"/templates/scripts/ci/queue/deploy.sh "$root"/templates/scripts/ci/queue/attention.sh "$root"/templates/scripts/ci/queue/wait.sh "$root"/templates/scripts/ci/queue/passed.sh "$root"/templates/scripts/ci/queue/lone.sh "$root"/templates/scripts/ci/merge-queue.sh > "$mq_all"
bl_all=$SUITE_TMP_ROOT/batch-lib.all.sh
cat "$root"/templates/scripts/ci/batch-lib.sh "$root"/templates/scripts/ci/queue/rules-*.sh > "$bl_all"

# bounded SECONDS COMMAND...: run a command the suite starts (a nested suite
# above all) with a time bound, wait for it, and end it and its children when
# the bound passes. Its process is written down, with the start time and the
# command, so the end of the run can fail when anything the suite started is
# still running, and name it.
bounded() {
  b_secs=$1; shift
  timeout -k 5 "$b_secs" "$@" &
  b_pid=$!
  spawn_note "$b_pid" "$*"
  wait "$b_pid"
}

# spawn_id PID: the start time and command of a running process as ps names
# them, one line, or nothing when it is gone. A process number alone does not
# say whose process it is: the machine hands a number out again once its
# process ends, and the runners on one machine share them.
spawn_id() {
  si_row=$(ps -p "$1" -o lstart= -o comm= 2>/dev/null) || si_row=
  [ -n "$si_row" ] || si_row=$(ps -p "$1" 2>/dev/null | awk 'NR > 1 { print $7, $8 }')
  printf '%s\n' "$si_row" | tr -s ' \t' ' ' | sed 's/^ //; s/ $//'
}

# spawn_note PID COMMAND: write a process this suite started down as
# "pid TAB start-and-name TAB the command it was started with".
spawn_note() {
  printf '%s\t%s\t%s\n' "$1" "$(spawn_id "$1")" "$2" >> "$SUITE_TMP_ROOT/.spawned"
}

# spawned_alive: the processes this suite started that are still running, one
# line each: the pid, the process as ps names it, and what started it. Only a
# process still the one written down is named, and ended as it is named: a
# number that now belongs to another process (another job on the machine, the
# shell running this check, the shell that started it) is never ours, and is
# never ended. One on its way out is given a bounded moment (three seconds)
# before it is called left behind.
spawned_alive() {
  [ -f "$SUITE_TMP_ROOT/.spawned" ] || return 0
  while IFS="$(printf '\t')" read -r sa_pid sa_id sa_cmd; do
    [ -n "$sa_pid" ] || continue
    case "$sa_pid" in "$$"|"$PPID") continue ;; esac
    kill -0 "$sa_pid" 2>/dev/null || continue
    sa_now=$(spawn_id "$sa_pid")
    if [ -n "$sa_id" ] && [ "$sa_now" != "$sa_id" ]; then continue; fi
    sa_n=0
    while [ "$sa_n" -lt 6 ] && kill -0 "$sa_pid" 2>/dev/null; do sleep 0.5; sa_n=$((sa_n + 1)); done
    kill -0 "$sa_pid" 2>/dev/null || continue
    printf '%s %s (started as: %s)\n' "$sa_pid" "${sa_now:-unknown}" "${sa_cmd:-unknown}"
    kill -9 "$sa_pid" 2>/dev/null
  done < "$SUITE_TMP_ROOT/.spawned"
}
# door_usual_block NAME: one block the usual way, in this machine's own shell;
# its output and exit code are the block's own.
door_usual_block() {
  ub_file=$(mktemp)
  suite_text "$root/tests/run.sh" | block_script "$1" > "$ub_file"
  ub_ff=; [ "$fail_fast" = yes ] && ub_ff=--fail-fast
  RUN_ROOT=$root RUN_PART="block:$1" sh "$ub_file" $ub_ff
  ub_rc=$?
  mv "$ub_file" "$ub_file.done" 2>/dev/null || true
  return $ub_rc
}
if [ -n "$touching" ] && [ -z "$RUN_PART" ]; then
  if [ -z "$touched" ]; then printf 'touching: name at least one file\n'; exit 2; fi
  ff=; [ "$fail_fast" = yes ] && ff=--fail-fast
  tp=$(set -f; suite_text "$root/tests/run.sh" | parts_touching $touched)
  if [ -z "$tp" ]; then
    printf 'touching: no part of the suite names those files; nothing to run (sh tests/run.sh --part NAME runs one part)\n'
    exit 0
  fi
  printf 'touching: %s\n' "$(printf '%s' "$tp" | tr '\n' ' ' | sed 's/ $//')"
  tt_rc=0
  for tt_part in $tp; do
    tt_t=$(date +%s)
    printf '\n== part %s\n' "$tt_part"
    RUN_ROOT=$root sh "$root/tests/run.sh" --part "$tt_part" $ff || tt_rc=1
    printf 'part  %s: %ss\n' "$tt_part" "$(( $(date +%s) - tt_t ))"
  done
  printf '\ntotal  %ss for the parts above\n' "$(( $(date +%s) - suite_start ))"
  exit $tt_rc
fi
if [ -n "$block_only" ] && [ -z "$RUN_PART" ]; then
  if ! suite_text "$root/tests/run.sh" | suite_blocks | grep -qxF -- "$block_only"; then
    printf 'unknown block: %s (the name its section line gives)\n' "$block_only"
    exit 2
  fi
  # The machine's own Linux first, when it has one (tests/linux-door.sh); the usual way judges.
  if door_place; then
    door_run_blocks "$root" block "$block_only"; block_rc=$?
    [ "$block_rc" -ne 98 ] && exit "$block_rc"
  fi
  door_usual_block "$block_only"
  exit $?
fi
if [ -n "$part" ] && [ -z "$RUN_PART" ]; then
  if ! part_names | grep -qxF -- "$part"; then
    printf 'unknown part: %s (one of: %s)\n' "$part" "$(part_names | tr '\n' ' ' | sed 's/ $//')"
    exit 2
  fi
  # A whole part takes the machine's turn (tests/turn-lib.sh), and ends with the reason when it cannot.
  turn_take || exit 3
  trap 'turn_give; [ "$suite_tmp_owner" = yes ] && suite_tmp_clean; true' EXIT
  trap 'exit 130' INT TERM HUP
  # One door for a whole part. A chosen list (SUITE_BLOCKS: a change runs only some blocks) is made by the usual
  # road, never the Linux door: a few blocks are not worth a copy of the working tree made inside the Linux.
  if [ -z "${SUITE_BLOCKS+x}" ] && door_place; then
    # Block by block: the Linux where a block passes there, the usual way where not.
    part_names_list=$(parts_data | PICK_BLOCKS=${SUITE_BLOCKS:-} awk -v p="$part" -v only="${SUITE_BLOCKS+x}" '
      BEGIN { m = split(ENVIRON["PICK_BLOCKS"], w, "\n"); for (i = 1; i <= m; i++) pick[w[i]] = 1 }
      $1 == p { n = $0; sub(/^[^ ]+ /, "", n); if (only == "" || (n in pick)) print n }')
    if [ -n "$part_names_list" ]; then
      set -f; IFS='
'; set -- $part_names_list; unset IFS; set +f
      door_run_blocks "$root" part "$@"; part_rc=$?
      [ "$part_rc" -ne 98 ] && exit "$part_rc"
    fi
  fi
  part_file=$(mktemp)
  suite_text "$root/tests/run.sh" | part_script "$part" > "$part_file"
  ff=; [ "$fail_fast" = yes ] && ff=--fail-fast
  RUN_ROOT=$root RUN_PART=$part sh "$part_file" $ff
  part_rc=$?
  mv "$part_file" "$part_file.done" 2>/dev/null || true
  exit $part_rc
fi

pass=0
fail=0
block=
block_fails=
fx="$root/tests/fixtures"

# eq NAME EXPECTED ACTUAL
eq() {
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1))
    printf 'ok    %s\n' "$1"
  else
    fail=$((fail + 1))
    printf 'FAIL  %s\n      expected: %s\n      actual:   %s\n' "$1" "$2" "$3"
    block_failed "$(printf 'FAIL  %s\n      expected: %s\n      actual:   %s' "$1" "$2" "$3")"
  fi
}

# The blocks follow in order, each from its line  section 'NAME'. Split, each
# block is a file of its own under tests/blocks/, sourced on its own line here;
# tests/split-suite.mjs makes the split, and tests/parts-lib.sh reads the files
# back as the one script for a part or a block (suite_text).

. "$root/tests/blocks/json-field.sh"
. "$root/tests/blocks/split-commands.sh"
. "$root/tests/blocks/delete-reason.sh"
. "$root/tests/blocks/force-push-reason.sh"
. "$root/tests/blocks/full-sweep-reason.sh"
. "$root/tests/blocks/generated-page-reason.sh"
. "$root/tests/blocks/state-label-reason.sh"
. "$root/tests/blocks/batch-merge-reason.sh"
. "$root/tests/blocks/a-hermes-agent-meets-the-same-rules.sh"
. "$root/tests/blocks/a-hermes-reply-links-what-waits-on-the-builder.sh"
. "$root/tests/blocks/a-hermes-agent-files-an-issue-in-the-builders-own-words.sh"
. "$root/tests/blocks/a-hermes-helper-works-on-an-existing-issue-from-its-own.sh"
. "$root/tests/blocks/a-round-given-to-hermes-runs-one-job-and-stop-ends-it.sh"
. "$root/tests/blocks/a-hermes-helper-is-told-what-sipnship-will-check.sh"
. "$root/tests/blocks/sipnship-runs-a-helpers-tests-itself.sh"
. "$root/tests/blocks/a-code-change-carries-a-test-that-fails-without-it.sh"
. "$root/tests/blocks/sipnship-opens-the-change-for-a-helper.sh"
. "$root/tests/blocks/sipnship-sends-the-change-of-a-background-helper.sh"
. "$root/tests/blocks/batch-helpers.sh"
. "$root/tests/blocks/proven-once-the-landing-rules-with-gh-and-git-stubbed.sh"
. "$root/tests/blocks/a-list-commit-over-a-green-head-runs-no-test-part.sh"
. "$root/tests/blocks/proven-once-real-landings-through-the-queue-in-a-sandbox.sh"
. "$root/tests/blocks/timing-lines-of-the-drain.sh"
. "$root/tests/blocks/session-brief.sh"
. "$root/tests/blocks/the-machine-probe-line-in-the-brief.sh"
. "$root/tests/blocks/the-session-brief-inside-its-start-limit.sh"
. "$root/tests/blocks/the-queue-runs-a-test-file-with-its-own-runner.sh"
. "$root/tests/blocks/reading-a-run.sh"
. "$root/tests/blocks/the-queue-on-the-service-road-spec-006.sh"
. "$root/tests/blocks/requests-never-stop-the-drain-queue.sh"
. "$root/tests/blocks/a-pause-is-seen-before-anything-lands.sh"
. "$root/tests/blocks/the-drain-files-rule-requests-spec-016.sh"
. "$root/tests/blocks/runner-doctor.sh"
. "$root/tests/blocks/board-digest.sh"
. "$root/tests/blocks/clean-endings-hook-library.sh"
. "$root/tests/blocks/long-command-reason.sh"
. "$root/tests/blocks/daemon-stop-reason.sh"
. "$root/tests/blocks/worktrees.sh"
. "$root/tests/blocks/shared-code-and-ended-branches.sh"
. "$root/tests/blocks/project-drive.sh"
. "$root/tests/blocks/a-drive-look-reads-each-github-answer-once-2863.sh"
. "$root/tests/blocks/task-tier-and-agent-model-reason.sh"
. "$root/tests/blocks/workflow-model-reason.sh"
. "$root/tests/blocks/status-page.sh"
. "$root/tests/blocks/status-check.sh"
. "$root/tests/blocks/classify-paths.sh"
. "$root/tests/blocks/needs-rerun.sh"
. "$root/tests/blocks/diff-names-quiet-filter-2915-a-plugin-release-never-makes.sh"
. "$root/tests/blocks/update-inflight-block-update-inflight-record-2915-at-most.sh"
. "$root/tests/blocks/behind-overlap-behind-main-blocks-3701-a-change-behind-main.sh"
. "$root/tests/blocks/runs-on-diff-changed-2937-a-change-that-moves-which-machines.sh"
. "$root/tests/blocks/lone-split-2868-a-change-that-lands-alone-goes-first-and-the.sh"
. "$root/tests/blocks/state-label-from-body.sh"
. "$root/tests/blocks/spec-check-reason.sh"
. "$root/tests/blocks/a-change-runs-only-the-blocks-whose-files-it-touched.sh"
. "$root/tests/blocks/the-block-choice-tool-reads-a-projects-own-suite.sh"
. "$root/tests/blocks/a-change-drops-the-parts-with-no-chosen-block-and-a-miss-is-named.sh"
. "$root/tests/blocks/rerun-free-classes.sh"
. "$root/tests/blocks/board-mappings.sh"
. "$root/tests/blocks/workflow-breaks.sh"
. "$root/tests/blocks/drain-late.sh"
. "$root/tests/blocks/audit-helpers.sh"
. "$root/tests/blocks/setup-check-reason-and-has-crlf.sh"
. "$root/tests/blocks/quoted-text-is-text-and-nothing-waits-on-input.sh"
. "$root/tests/blocks/the-queue-leaves-no-issue-in-progress-behind.sh"
. "$root/tests/blocks/the-queue-counts-the-wait-from-ready-to-landed.sh"
. "$root/tests/blocks/a-change-to-shared-code-joins-the-batch-and-a-failed-batch.sh"
. "$root/tests/blocks/the-batch-checks-main-once-per-state-of-main.sh"
. "$root/tests/blocks/a-batch-is-gathered-quickly-and-says-what-each-step-took.sh"
. "$root/tests/blocks/merging-only-through-the-queue.sh"
. "$root/tests/blocks/drain.sh"
. "$root/tests/blocks/unsticking-a-pull-request-at-a-drains-end.sh"
. "$root/tests/blocks/a-stalled-queue-finds-its-own-way-back.sh"
. "$root/tests/blocks/releases-land-in-order-queue.sh"
. "$root/tests/blocks/held-steps-recorded-on-the-pull-request.sh"
. "$root/tests/blocks/check-runs-and-mergeable-state-through-rest.sh"
. "$root/tests/blocks/a-project-that-keeps-no-machine-for-landing.sh"
. "$root/tests/blocks/a-linux-machine-takes-parts-only-while-it-is-online.sh"
. "$root/tests/blocks/the-linux-build-machine-starts-with-no-window-and-keeps-a-short-log.sh"
. "$root/tests/blocks/a-test-run-asks-the-desktop-keyring-for-nothing.sh"
. "$root/tests/blocks/a-branch-named-like-a-batch-is-an-ordinary-change-and-a-marked-batch-is-a-batch.sh"
. "$root/tests/blocks/a-green-pull-request-starts-the-drain.sh"
. "$root/tests/blocks/the-queue-holds-no-machine-while-a-batch-is-in-its-run.sh"
. "$root/tests/blocks/a-landing-a-drain-starts-never-ends-without-a-word-and-a.sh"
. "$root/tests/blocks/the-queue-signs-in-as-its-own-app-or-with-the-workflow-token.sh"
. "$root/tests/blocks/the-drain-reads-with-its-own-token-and-merges-with-the-queue.sh"
. "$root/tests/blocks/board-calls-refused-for-a-rate-limit.sh"
. "$root/tests/blocks/pull-request-bodies-stray-closing-keywords.sh"
. "$root/tests/blocks/decisions-one-file-each.sh"
. "$root/tests/blocks/batches-and-the-drain-sharing-pull-requests.sh"
. "$root/tests/blocks/a-batch-anchored-on-the-earliest-pull-request.sh"
. "$root/tests/blocks/when-a-green-pull-request-needs-a-second-run.sh"
. "$root/tests/blocks/labels-over-rest-and-waiting-on-a-machine.sh"
. "$root/tests/blocks/serial-merges-enforced-by-the-queue.sh"
. "$root/tests/blocks/the-api-budget-and-one-queue-at-a-time.sh"
. "$root/tests/blocks/the-queue-lock-file-has-one-holder.sh"
. "$root/tests/blocks/the-package-a-file-belongs-to.sh"
. "$root/tests/blocks/numbering.sh"
. "$root/tests/blocks/decision-numbers-inside-a-file.sh"
. "$root/tests/blocks/env-lib.sh"
. "$root/tests/blocks/template-refresh.sh"
. "$root/tests/blocks/template-refresh-the-sync-in-a-throwaway-project.sh"
. "$root/tests/blocks/the-sync-knows-what-applies-and-keeps-an-edited-file-with.sh"
. "$root/tests/blocks/the-ci-template-is-three-jobs-on-a-pull-request-and-the.sh"
. "$root/tests/blocks/set-e-never-swallows-a-return-code.sh"
. "$root/tests/blocks/what-an-agent-did-after-a-refusal.sh"
. "$root/tests/blocks/one-design-source-for-every-platform.sh"
. "$root/tests/blocks/a-screen-and-its-mock-change-together.sh"
. "$root/tests/blocks/copy-from-the-mocks.sh"
. "$root/tests/blocks/token-names-a-stylesheet-defines-for-itself.sh"
. "$root/tests/blocks/the-mock-check-in-node-says-what-the-shell-says.sh"
. "$root/tests/blocks/a-screen-beside-its-mock.sh"
. "$root/tests/blocks/runner-watch.sh"
. "$root/tests/blocks/deploys-keeping-the-hosts-build-cpu-down.sh"
. "$root/tests/blocks/owner-console-node.sh"
. "$root/tests/blocks/drive-skill-scheduling.sh"
. "$root/tests/blocks/drive-release-goal.sh"
. "$root/tests/blocks/hook-counterparts.sh"
. "$root/tests/blocks/the-rules-apply-only-in-a-project-that-was-set-up.sh"
. "$root/tests/blocks/rule-switches-in-the-hooks.sh"
. "$root/tests/blocks/block-rule-switch.sh"
. "$root/tests/blocks/rule-switches-in-the-checks.sh"
. "$root/tests/blocks/the-rules-guard.sh"
. "$root/tests/blocks/the-test-parts-are-shared-out-by-measured-seconds.sh"
. "$root/tests/blocks/one-list-of-rules-builds-the-table.sh"
. "$root/tests/blocks/a-rule-switch-reaches-the-repository.sh"
. "$root/tests/blocks/the-delete-check.sh"
. "$root/tests/blocks/workspace-install.sh"
. "$root/tests/blocks/a-draft-tokens-file-seeded-from-the-mocks.sh"
. "$root/tests/blocks/deploy-targets.sh"
. "$root/tests/blocks/a-deploy-that-met-a-brief-provider-outage-tries-again.sh"
. "$root/tests/blocks/waits-for-a-runner-and-the-machine-line.sh"
. "$root/tests/blocks/the-plugin-only-email-notice-while-the-project-is-not.sh"
. "$root/tests/blocks/a-failing-job-says-what-failed-and-a-failed-check-cancels.sh"
. "$root/tests/blocks/main-is-gated-by-one-full-run-after-a-quiet-hour.sh"
. "$root/tests/blocks/full-runs-of-main-stand-aside-only-when-safe.sh"
. "$root/tests/blocks/a-hook-that-runs-out-of-time-is-named-bounded-and-logged.sh"
. "$root/tests/blocks/the-brief-says-when-the-installed-plugin-lags.sh"
. "$root/tests/blocks/no-test-fails-on-how-long-something-took.sh"
. "$root/tests/blocks/test-parts-only-for-the-classes-touched-side-by-side.sh"
. "$root/tests/blocks/drive-bundles-issues-by-the-files-they-touch.sh"
. "$root/tests/blocks/drive-publishes-its-rounds.sh"
. "$root/tests/blocks/drive-reads-auto-drive.sh"
. "$root/tests/blocks/drive-sets-right-an-in-progress-issue-nobody-works.sh"
. "$root/tests/blocks/drive-runs-rounds-of-units.sh"
. "$root/tests/blocks/temp-files-stay-in-the-run-and-nothing-it-starts-outlives-it.sh"
. "$root/tests/blocks/hotspots-size-limits-overlaps-and-job-time.sh"
. "$root/tests/blocks/quick-checks-before-a-push.sh"
. "$root/tests/blocks/quick-checks-that-run-out-of-time.sh"
. "$root/tests/blocks/quick-checks-name-a-long-step.sh"
. "$root/tests/blocks/quick-checks-side-by-side-in-ci.sh"
. "$root/tests/blocks/the-suite-runs-the-parts-a-change-touches-and-says-where-it.sh"
. "$root/tests/blocks/the-suite-split-one-file-a-block-reads-as-the-one-script-it.sh"
. "$root/tests/blocks/builds-that-find-a-place-and-the-rescue-of-a-build-stuck-on.sh"
. "$root/tests/blocks/a-part-of-mains-own-check-that-overruns-is-ended-and-tried.sh"
. "$root/tests/blocks/an-ask-with-choices-recommends-one.sh"
. "$root/tests/blocks/a-job-says-what-it-is-for.sh"
. "$root/tests/blocks/a-dispatched-run-never-reports-a-false-green.sh"
. "$root/tests/blocks/a-label-added-after-opening-is-read-live.sh"
. "$root/tests/blocks/a-release-by-the-builder-counts-as-their-read.sh"
. "$root/tests/blocks/a-dispatched-run-carries-every-part-its-change-s-own-run-carries.sh"
. "$root/tests/blocks/a-lock-between-processes-is-exclusive-where-the-code-runs.sh"
. "$root/tests/blocks/the-drive-reads-answers.sh"
. "$root/tests/blocks/a-timed-round-runs-on-a-model-that-fits-it.sh"
. "$root/tests/blocks/a-landing-wakes-the-drive.sh"
. "$root/tests/blocks/a-press-wakes-the-drive-on-the-builder-machine.sh"
. "$root/tests/blocks/wake-report-lib-which-word-started-each-round-and-how-long.sh"
. "$root/tests/blocks/the-look-bounds-the-plan-and-says-when-it-ran-out-of-time.sh"
. "$root/tests/blocks/nothing-connected.sh"
. "$root/tests/blocks/the-plan-reads-areas-like-publish-round-and-no-second.sh"
. "$root/tests/blocks/the-plan-names-the-files-of-a-held-change-once-drive.sh"
. "$root/tests/blocks/a-drain-is-not-proposed-again-after-its-batches-went-red-on.sh"
. "$root/tests/blocks/the-drive-reads-a-red-pull-request-nobody-works-a-stale-main.sh"
. "$root/tests/blocks/the-plan-names-a-release-already-underway-and-asks-nothing.sh"
. "$root/tests/blocks/the-drive-reads-every-open-pull-request-from-its-own-facts.sh"
. "$root/tests/blocks/the-drive-posts-a-file-by-its-contents-and-ignores-a-bare.sh"
. "$root/tests/blocks/the-drive-puts-priority-work-first-and-keeps-a-hopeless-ask.sh"
. "$root/tests/blocks/the-drive-checks-it-can-make-a-worktree-before-it-starts-an.sh"
. "$root/tests/blocks/the-worktrees-and-batch-folders-stay-out-of-the-windows.sh"
. "$root/tests/blocks/the-plan-reads-what-an-agent-said-is-left-of-an-issue-drive.sh"
. "$root/tests/blocks/hooks-in-node-the-same-verdicts-and-words.sh"
. "$root/tests/blocks/every-unattended-git-is-bound-in-time-and-ends-with-its.sh"
. "$root/tests/blocks/an-issue-never-waits-behind-one-whose-pull-request-is-held.sh"
. "$root/tests/blocks/one-issue-has-one-agent-a-claim-before-the-start-and-a-check.sh"
. "$root/tests/blocks/a-round-is-sized-by-its-work-never-by-free-runners-drive.sh"
. "$root/tests/blocks/the-plan-publishes-its-own-proposal-and-what-starts-is-what.sh"
. "$root/tests/blocks/a-hold-the-plan-works-out-fresh-is-never-carried-from-the.sh"
. "$root/tests/blocks/a-change-with-no-closes-line-a-closed-issue-an-idle-issue.sh"
. "$root/tests/blocks/a-part-red-with-no-failing-test-says-why-and-a-red-the-next.sh"
. "$root/tests/blocks/a-draft-held-for-the-builders-read-is-never-bundled-with.sh"
. "$root/tests/blocks/a-log-line-is-posted-as-the-app-when-the-project-is.sh"
. "$root/tests/blocks/a-note-on-an-ordinary-issue-is-posted-as-the-app-when-the.sh"
. "$root/tests/blocks/the-app-posts-the-drives-notes-and-a-fallback-is-said-on-the.sh"
. "$root/tests/blocks/the-claim-comment-itself-and-the-rolled-over-issue-are.sh"
. "$root/tests/blocks/an-issue-in-progress-with-no-live-agent-and-a-claim-from-an.sh"
. "$root/tests/blocks/a-red-change-that-ready-work-waits-on-is-looked-after-first.sh"
. "$root/tests/blocks/a-change-the-queue-will-not-land-sends-an-agent-with-the.sh"
. "$root/tests/blocks/an-agent-stays-with-its-change-until-its-checks-end-and-says.sh"
. "$root/tests/blocks/a-damaged-round-is-never-published-checks-wait-in-line-and-a.sh"
. "$root/tests/blocks/the-three-general-scripts-ship-deploy-here-part-step-and.sh"
. "$root/tests/blocks/a-look-never-waits-behind-an-agents-work-and-two-looks-never.sh"
. "$root/tests/blocks/a-project-sends-feedback-about-sipnship-with-the-plugin.sh"
. "$root/tests/blocks/a-run-that-never-started-is-not-a-run-in-flight-2772.sh"
. "$root/tests/blocks/a-standing-issue-rolls-over-before-githubs-2-500-comment-cap.sh"
. "$root/tests/blocks/a-test-process-that-crashes-is-run-again-once-and-never-read.sh"
. "$root/tests/blocks/no-machine-works-for-something-that-has-ended-3659.sh"
. "$root/tests/blocks/the-line-gives-a-batch-its-result-and-every-skipped-change-its-checks-once.sh"
. "$root/tests/blocks/a-release-builds-only-what-is-new-since-the-published-head.sh"
. "$root/tests/blocks/the-suite-tries-a-linux-beside-windows-first-and-the-usual-way-judges.sh"
. "$root/tests/blocks/the-line-lease-gives-the-checks-back-to-github.sh"
. "$root/tests/blocks/the-queue-reads-a-change-the-line-checked-by-the-lines-result.sh"
. "$root/tests/blocks/a-sign-off-the-line-checked-hands-over-and-the-line-decides-the-merge.sh"
. "$root/tests/blocks/a-change-whose-sign-off-handed-over-lands-on-the-line-result.sh"
. "$root/tests/blocks/the-line-places-a-part-on-the-kind-of-machine-that-can-run-it.sh"
. "$root/tests/blocks/the-line-lease-is-looked-at-in-a-small-run-of-its-own.sh"
. "$root/tests/blocks/one-part-a-run-and-the-sign-off-reads-them-all.sh"
. "$root/tests/blocks/a-job-of-the-workflow-runs-here-as-github-runs-it.sh"
. "$root/tests/blocks/a-change-to-the-rules-gets-a-full-run-and-every-caller-agrees.sh"
. "$root/tests/blocks/a-change-on-a-branch-named-like-a-batch-is-no-batch.sh"
. "$root/tests/blocks/a-change-proven-red-alone-is-held-back-with-what-is-stacked-on.sh"
. "$root/tests/blocks/a-batch-never-carries-a-change-held-for-a-read.sh"
# --- end of blocks: the summary, kept in every part.
eq "no test wrote into the checkout's own queue state" "$queue_picture_before" "$([ "$queue_picture_before" = skipped ] && echo skipped || queue_picture)"
eq "no process started by this suite is still running" "" "$(spawned_alive)"
block_end
stop_if_red
printf '\ntotal  %ss over %s blocks%s\n' "$(( $(date +%s) - suite_start ))" "${block_count:-0}" "${slow_blocks:+; slow (over two minutes): $slow_blocks}"
printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]

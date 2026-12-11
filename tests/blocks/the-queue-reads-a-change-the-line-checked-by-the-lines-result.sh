section 'the queue reads a change the line checked by what the line says'
# scripts/ci/queue/line-read.sh, as pr_rollup (queue/state.sh) and required_on
# (queue/runs.sh) call it (spec 009, "The line for runners"). With the switch
# on, a change's own run skips its checks and its "CI passed" fails on
# purpose; the line's result is a commit status of the same name. The queue
# reads that result: waiting while the line has not said, green when it says
# passed, red only when a check failed, and never red because the line could
# not check it. A head whose run really ran reads as it always did. A fake gh
# stands for GitHub (tests/line-lease-lib.sh); Maya's rooftop-garden app.
. "$root/tests/line-lease-lib.sh"
ll_setup
. "$root/templates/scripts/ci/queue/line-batch.sh"
. "$root/templates/scripts/ci/queue/line-read.sh"
lr_tab=$(printf '\t')

eq "a head whose own sign-off failed with its checks skipped was left to the line, as did one that passed by handing over; a real failure and nothing were not" "yes yes no yes no" "$(line_left_lines "classify${lr_tab}skipped
checks${lr_tab}skipped
CI passed${lr_tab}failure") $(line_left_lines "classify${lr_tab}completed${lr_tab}skipped
CI passed${lr_tab}completed${lr_tab}failure") $(line_left_lines "classify${lr_tab}success
checks${lr_tab}failure
CI passed${lr_tab}failure") $(line_left_lines "classify${lr_tab}skipped
CI passed${lr_tab}success") $(line_left_lines "")"

# lr_read SHA STATES LINES: line_read for a head, the fake GitHub holding STATES
# as its "CI passed" statuses (newest first), under sh -e: "WORD|LOG".
lr_read() {
  : > "$ll_dir/log"; rm -f "$ll_dir/gh/states-$1"
  [ -z "$2" ] || printf '%s\n' "$2" > "$ll_dir/gh/states-$1"
  (
    export PATH="$ll_dir/bin:$PATH" LL_LOG="$ll_dir/log" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow
    set -e
    lr_word=$(line_read "$3" "$1")
    printf '%s|%s' "$lr_word" "$(tr '\n' ';' < "$ll_dir/log")"
  )
}
lr_left="classify${lr_tab}skipped
checks${lr_tab}skipped
CI passed${lr_tab}failure"
eq "a change the line passed reads green" "green|statuses cccc41;" "$(lr_read cccc41 "success" "$lr_left")"
eq "a change one of whose checks failed in the line reads red" "red|statuses cccc42;" "$(lr_read cccc42 "failure${lr_tab}Failed: water schedule" "$lr_left")"
eq "a change the line has not answered yet, or is still checking, reads pending" "pending|statuses cccc43; pending|statuses cccc44;" "$(lr_read cccc43 "" "$lr_left") $(lr_read cccc44 "pending" "$lr_left")"
eq "a change the line could not check is never read red: it waits, blamed for nothing" "pending|statuses cccc45;" "$(lr_read cccc45 "failure${lr_tab}Needs what a dispatched run cannot do yet: app screens." "$lr_left")"
eq "a head whose own run really ran is read as before: nothing from the line, and no read of statuses" "|" "$(lr_read cccc46 "success" "classify${lr_tab}success
CI passed${lr_tab}failure")"

# The two gates, as the queue calls them, with the checks the fake GitHub shows.
cat > "$ll_dir/bin/gh" <<'LRGHEOF'
#!/bin/sh
case "$*" in
  *commits/*/check-runs*) cat "$LL_DIR/checks" ;;
  *commits/*/statuses*) cat "$LL_DIR/states" 2>/dev/null ;;
  *) exit 1 ;;
esac
LRGHEOF
chmod +x "$ll_dir/bin/gh"
. "$root/templates/scripts/ci/queue/runs.sh" 2>/dev/null || true
. "$root/templates/scripts/ci/queue/rules-drain.sh"
. "$root/templates/scripts/ci/queue/state.sh"
# lr_gates STATUS_STATE CHECK_ROWS: required_on and the rollup rule on one head.
lr_gates() {
  printf '%s\n' "$2" > "$ll_dir/checks"; rm -f "$ll_dir/states"
  [ -z "$1" ] || printf '%s\n' "$1" > "$ll_dir/states"
  (
    export PATH="$ll_dir/bin:$PATH" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow
    gh_err=/dev/null
    check_lines() { tr -d '\r' < "$ll_dir/checks" | awk -F'\t' '{ print $1 "\t" ($3 != "" ? $3 : $2) }'; }
    printf '%s %s' "$(required_on dddd41)" "$(pr_rollup dddd41)"
  )
}
lr_rows=$(printf 'classify\tcompleted\tskipped\nchecks\tcompleted\tskipped\nCI passed\tcompleted\tfailure')
lr_ran=$(printf 'classify\tcompleted\tsuccess\nchecks\tcompleted\tfailure\nCI passed\tcompleted\tfailure')
eq "the queue lands a change the line passed, waits for one it has not answered, and calls red only what failed" "passed green pending pending failed red" "$(lr_gates success "$lr_rows") $(lr_gates "" "$lr_rows") $(lr_gates "failure${lr_tab}Failed: water schedule" "$lr_rows")"
eq "a change whose own run really failed stays red, whatever the line's status says" "failed red" "$(lr_gates success "$lr_ran")"
# The drain leaves a run the line was left to alone (queue/rules-rerun.sh): a re-run of failed jobs starts no skipped job.
. "$root/templates/scripts/ci/queue/rules-rerun.sh"
lr_skip="classify${lr_tab}skipped${lr_tab}${lr_tab}
checks${lr_tab}skipped${lr_tab}${lr_tab}
CI passed${lr_tab}failure${lr_tab}Stop here when the checks this change needs did not run${lr_tab}"
lr_real="classify${lr_tab}success${lr_tab}${lr_tab}
checks${lr_tab}failure${lr_tab}Run the tests${lr_tab}
CI passed${lr_tab}failure${lr_tab}Stop here${lr_tab}"
eq "a run whose checks were left to the line is told apart from one that really ran" "yes no no" "$(run_left_to_line "$lr_skip") $(run_left_to_line "$lr_real") $(run_left_to_line "")"
eq "the drain skips a line-skipped run and still re-runs a real failure" "skip rerun" "$(red_rerun "$lr_skip" 41 aaaa41 1 | cut -d' ' -f1) $(red_rerun "$lr_real" 41 aaaa41 1 | cut -d' ' -f1)"
rm -rf "$ll_dir"

section 'a change whose sign-off handed over lands on the line result'
# scripts/ci/queue/line-read.sh, signoff-line.sh and line-batch.sh (spec 009, "The
# line for runners"). While the switch is on, a change's own run skips its checks
# and its sign-off hands over: it passes, with a waiting status under the same
# name. A queue that read only the check runs would call that green and land a
# change nobody had checked. The queue reads the line's result instead: waiting
# until the line has said, green on its pass, red only when a check failed, and
# never red because the line could not check it. A head whose run really ran is
# read as it always was. A fake gh stands for GitHub (tests/line-lease-lib.sh);
# Maya's rooftop-garden app.
. "$root/tests/line-lease-lib.sh"
ll_setup
hl_tab=$(printf '\t')
. "$root/templates/scripts/ci/queue/runs.sh" 2>/dev/null || true
. "$root/templates/scripts/ci/queue/rules-drain.sh"
. "$root/templates/scripts/ci/queue/state.sh"
. "$root/templates/scripts/ci/queue/line-read.sh"
cat > "$ll_dir/bin/gh" <<'HLGHEOF'
#!/bin/sh
case "$*" in
  *commits/*/check-runs*) cat "$LL_DIR/checks" ;;
  *commits/*/statuses*) cat "$LL_DIR/states" 2>/dev/null ;;
  *) exit 1 ;;
esac
HLGHEOF
chmod +x "$ll_dir/bin/gh"
hl_handed="classify${hl_tab}completed${hl_tab}skipped
checks${hl_tab}completed${hl_tab}skipped
CI passed${hl_tab}completed${hl_tab}success"
hl_ran="classify${hl_tab}completed${hl_tab}success
checks${hl_tab}completed${hl_tab}success
CI passed${hl_tab}completed${hl_tab}success"
hl_ranred="classify${hl_tab}completed${hl_tab}success
checks${hl_tab}completed${hl_tab}failure
CI passed${hl_tab}completed${hl_tab}failure"
# hl_gates STATUSES CHECK_ROWS: required_on, the rollup and the proof of parts on one head, under sh -e: "REQUIRED ROLLUP PROOF".
hl_gates() {
  printf '%s\n' "$2" > "$ll_dir/checks"; rm -f "$ll_dir/states"
  [ -z "$1" ] || printf '%s\n' "$1" > "$ll_dir/states"
  (
    export PATH="$ll_dir/bin:$PATH" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow
    gh_err=/dev/null
    check_lines() { tr -d '\r' < "$ll_dir/checks" | awk -F'\t' '{ print $1 "\t" ($3 != "" ? $3 : $2) }'; }
    proof_missing() { echo "tests (shell-2)"; }
    printf '%s %s %s' "$(required_on eeee41)" "$(pr_rollup eeee41)" "$(line_proof_missing docs "" "$(cat "$ll_dir/checks")" "eeee41" | head -n 1 | tr -d '\n')"
  )
}
eq "a change whose sign-off handed over waits while the line has said nothing, or is still checking it" "pending pending  pending pending " "$(hl_gates "" "$hl_handed") $(hl_gates "pending${hl_tab}Waiting for SipNShip's line to check this change" "$hl_handed")"
eq "it is green only when the line passed it, and red only when a check failed in the line" "passed green  failed red " "$(hl_gates "success${hl_tab}Every check that ran is green." "$hl_handed") $(hl_gates "failure${hl_tab}Failed: water schedule" "$hl_handed")"
eq "a change the line could not check is never read red: it waits, blamed for nothing" "pending pending " "$(hl_gates "failure${hl_tab}Needs what a dispatched run cannot do yet: app screens." "$hl_handed")"
eq "a head whose own run really ran is read as before, whatever statuses it carries, and its parts are still asked of it" "passed green tests (shell-2) failed red tests (shell-2)" "$(hl_gates "pending" "$hl_ran") $(hl_gates "success" "$hl_ranred")"

# A head can carry both kinds of run: the pull request's own run, which ran its checks, and a run started by dispatch (a batch of a
# project with no queue app), whose checks are skipped by design. With no word from the line it is read as it always was, never
# waiting for a status that will not come; once the line has said something, its word decides.
hl_both="classify${hl_tab}completed${hl_tab}success
checks${hl_tab}completed${hl_tab}success
classify${hl_tab}completed${hl_tab}skipped
checks${hl_tab}completed${hl_tab}skipped
CI passed${hl_tab}completed${hl_tab}success"
hl_bothred="classify${hl_tab}completed${hl_tab}success
checks${hl_tab}completed${hl_tab}failure
classify${hl_tab}completed${hl_tab}skipped
checks${hl_tab}completed${hl_tab}skipped
CI passed${hl_tab}completed${hl_tab}failure"
eq "a head with its own run that ran and a dispatched run, and no word from the line, is read as it was: green when its run passed, red when it failed" "passed green tests (shell-2) failed red tests (shell-2)" "$(hl_gates "" "$hl_both") $(hl_gates "" "$hl_bothred")"
eq "the same head with the line's waiting status waits, and with its pass is green: the line's word decides" "pending pending  passed green " "$(hl_gates "pending${hl_tab}Waiting for SipNShip's line to check this change" "$hl_both") $(hl_gates "success${hl_tab}Every check that ran is green." "$hl_both")"

# The sign-off started again after the switch went off writes its own result over the waiting one, a failure as well as a pass.
hl_bin="$ll_dir/sbin"; mkdir -p "$hl_bin"
cat > "$hl_bin/gh" <<'HLSGHEOF'
#!/bin/sh
case "$*" in
  *"-f state="*)
    for a in "$@"; do case "$a" in state=*|description=*|context=*) printf '%s ' "$a" >> "$LL_DIR/slog" ;; esac; done
    printf '\n' >> "$LL_DIR/slog" ;;
  *commits/*/statuses*) cat "$LL_DIR/sstates" 2>/dev/null ;;
esac
HLSGHEOF
chmod +x "$hl_bin/gh"
# hl_settle STATES [failed]: signoff-line.sh settle as the sign-off step runs it: "WHAT WAS WRITTEN".
hl_settle() {
  : > "$ll_dir/slog"; rm -f "$ll_dir/sstates"
  [ -z "$1" ] || printf '%s\n' "$1" > "$ll_dir/sstates"
  PATH="$hl_bin:$PATH" LL_DIR=$ll_dir GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/signoff-line.sh" settle aaaa41 ${2:+"$2"} >/dev/null 2>&1 || printf 'exit %s ' $?
  tr '\n' ';' < "$ll_dir/slog"
}
hl_wait="pending${hl_tab}Waiting for SipNShip's line to check this change"
eq "a re-run whose checks failed writes its failure over the waiting result, so none is left behind" "state=failure context=CI passed description=Failed: a check in this run failed. ;" "$(hl_settle "$hl_wait" failed)"
eq "and still writes nothing over the line's own word, or over a head with no status" " " "$(hl_settle "success${hl_tab}Passed: core." failed) $(hl_settle "" failed)"
hl_yml="$root/templates/.github/workflows/ci.yml"
eq "the sign-off job writes that failure in a run that really ran its checks" "1" "$(grep -c "if: failure() && needs.checks.result != 'skipped' && needs.classify.result != 'skipped'" "$hl_yml")"

# A queue run whose time is up leaves a batch the line is still checking open, and closes one the line failed.
# hl_leave STATUSES: batch_time_up_leave on a batch head whose own run handed over, under sh -e: "EXIT|WHAT IT SAID".
hl_leave() {
  printf '%s\n' "$hl_handed" > "$ll_dir/checks"; rm -f "$ll_dir/states"
  [ -z "$1" ] || printf '%s\n' "$1" > "$ll_dir/states"
  (
    export PATH="$ll_dir/bin:$PATH" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow
    mkdir -p "$ll_dir/flaky"; hl_rc=0; hl_out=$(sh -e -c '. "$1"; . "$2"; . "$3"; . "$4"; . "$5"; . "$6"; batch_line() { :; }; flaky_dir=$7; carried=""; bw_up=yes; bw_why=time; batch_sha=c50; batch_pr=9; batch_time_up_leave' sh \
      "$root/templates/scripts/ci/queue/rules-drain.sh" "$root/templates/scripts/ci/queue/runs.sh" "$root/templates/scripts/ci/queue/state.sh" "$root/templates/scripts/ci/queue/line-read.sh" "$root/templates/scripts/ci/queue/open-batches.sh" "$root/templates/scripts/ci/queue/line-batch.sh" "$ll_dir/flaky" 2>&1) || hl_rc=$?
    printf '%s|%s' "$hl_rc" "$(printf '%s' "$hl_out" | grep -c 'stays open')"
  )
}
eq "a batch the line is still checking is left open when the run's time is up; one the line failed is not" "0|1 0|1 1|0" "$(hl_leave "") $(hl_leave "pending${hl_tab}Waiting for SipNShip's line to check this change") $(hl_leave "failure${hl_tab}Failed: water schedule")"
rm -rf "$ll_dir"
ll_setup
# A batch's own run hands over too: the line's failure closes it with what the line said, and the line's pass lands it.
# hl_take STATES: batch_line_take for a batch whose own run (77) passed by handing over, under sh -e: "CODE|NOTE".
hl_take() {
  printf '%s\n' "$1" > "$ll_dir/gh/states-c50"
  printf 'pull_request\n%s\n' "$hl_handed" > "$ll_dir/gh/view-77"
  : > "$ll_dir/log"
  (
    export PATH="$ll_dir/bin:$PATH" LL_LOG="$ll_dir/log" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow QUEUE_LINE_POLL_SECONDS=1
    sh -e -c '. "$1"; say() { :; }; wait_minutes=30; batch_sha=c50; run_id=77; bw_code=0; bpo_said=""; batch_line_take; echo "$bw_code ${bw_line:-no}|$bpo_said"' sh "$root/templates/scripts/ci/queue/line-batch.sh" 2>&1
  )
}
. "$root/templates/scripts/ci/queue/rules-line.sh"
. "$root/templates/scripts/ci/queue/line-batch.sh"
eq "a batch that handed over is landed on the line's pass" "0 yes|" "$(hl_take success)"
eq "a batch the line failed is closed saying what the line said, never that it did not finish in time" "1 yes|The batch failed in SipNShip's line: water schedule. Nothing merged; closed so the next batch starts clean. The member pull requests are untouched." "$(hl_take "failure${hl_tab}Failed: water schedule")"

rm -rf "$ll_dir"

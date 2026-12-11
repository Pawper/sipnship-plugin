section 'a sign-off the line checked hands over and the line decides the merge'
# scripts/ci/signoff-line.sh and ci.yml's sign-off job (spec 009, "The line for
# runners"). While the switch is on, a change's own sign-off writes a waiting
# status under the name "CI passed" and passes, so GitHub holds the merge for
# everyone until the line's result is green, administrator or not. A fake gh
# stands for GitHub; Maya's rooftop-garden app.
sl_dir=$(mktemp -d "$root/../.scratch/sl.XXXXXX")
mkdir -p "$sl_dir/bin"
cat > "$sl_dir/bin/gh" <<'SLGHEOF'
#!/bin/sh
case "$*" in
  *"-f state="*)
    for a in "$@"; do case "$a" in state=*|description=*|context=*) printf '%s ' "$a" >> "$SL_DIR/log" ;; esac; done
    printf '\n' >> "$SL_DIR/log" ;;
  *commits/*/statuses*) cat "$SL_DIR/states" 2>/dev/null ;;
esac
SLGHEOF
chmod +x "$sl_dir/bin/gh"
sl_tab=$(printf '\t')
sl_waiting="pending${sl_tab}Waiting for SipNShip's line to check this change"
# sl_run MODE STATES: signoff-line.sh as the sign-off step runs it, the head's "CI passed" statuses as STATES (newest first): "EXIT|WHAT WAS WRITTEN".
sl_run() {
  : > "$sl_dir/log"; rm -f "$sl_dir/states"
  [ -z "$2" ] || printf '%s\n' "$2" > "$sl_dir/states"
  sl_code=0
  PATH="$sl_dir/bin:$PATH" SL_DIR=$sl_dir GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/signoff-line.sh" "$1" aaaa41 >/dev/null 2>&1 || sl_code=$?
  printf '%s|%s' "$sl_code" "$(tr '\n' ';' < "$sl_dir/log")"
}
eq "handing over writes a waiting status under the same name when the line has said nothing yet" "0|state=pending context=CI passed description=Waiting for SipNShip's line to check this change ;" "$(sl_run wait "")"
eq "handing over never writes over the line's own word, whether it passed, failed or is waiting" "0| 0| 0|" "$(sl_run wait "success${sl_tab}Passed: core.") $(sl_run wait "failure${sl_tab}Failed: water schedule.") $(sl_run wait "$sl_waiting")"
eq "a sign-off that really ran writes its own result over the waiting one" "0|state=success context=CI passed description=Every check that ran is green. ;" "$(sl_run settle "$sl_waiting")"
eq "and over nothing else: not the line's pass, not its failure, not a head with no status" "0| 0| 0|" "$(sl_run settle "success${sl_tab}Passed: core.") $(sl_run settle "failure${sl_tab}Failed: water schedule.") $(sl_run settle "")"
eq "a commit that is not a full id, or a word that is not wait or settle, is refused" "2 2" "$(PATH="$sl_dir/bin:$PATH" SL_DIR=$sl_dir sh "$root/templates/scripts/ci/signoff-line.sh" wait "" >/dev/null 2>&1; printf '%s' $?) $(PATH="$sl_dir/bin:$PATH" SL_DIR=$sl_dir sh "$root/templates/scripts/ci/signoff-line.sh" later aaaa41 >/dev/null 2>&1; printf '%s' $?)"

# The workflow: it hands over only when the checks or the classify job were left to the line, and fails for any other skipped part, as before.
sl_yml="$root/templates/.github/workflows/ci.yml"
eq "the sign-off hands over when its checks or classify job were skipped, and still stops when the tests alone were" "1 1" "$(grep -c "if: needs.checks.result == 'skipped' || needs.classify.result == 'skipped'$" "$sl_yml") $(grep -c "if: needs.checks.result != 'skipped' && needs.classify.result == 'success' && needs.classify.outputs.parts != '\[\]' && needs.tests.result == 'skipped'" "$sl_yml")"
eq "the sign-off settles only in a run that ran its checks" "1" "$(grep -c "if: success() && needs.checks.result != 'skipped' && needs.classify.result != 'skipped'" "$sl_yml")"
rm -rf "$sl_dir"

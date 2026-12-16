section 'pr-checks gives the word of the line for a change it checked'
# scripts/pr-checks.sh while SipNShip's line is on (#4560): a change's own sign-off passes by handing over, and the
# line's word decides. A fake gh stands for GitHub, answering from files; Maya's rooftop-garden app. Everything runs in
# a child shell, so no name is left behind for the blocks after this one.
pk_dir=$(mktemp -d "$root/../.scratch/pk.XXXXXX")
mkdir -p "$pk_dir/bin"
cat > "$pk_dir/bin/gh" <<'PKGHEOF'
#!/bin/sh
case "$*" in
  *"pulls/41"*) echo aaaa41 ;;
  *"actions/runs?head_sha="*) echo 7001 ;;
  *"actions/runs/7001/jobs"*) cat "$PK_DIR/jobs" ;;
  *"commits/aaaa41/statuses"*unique_by*) cat "$PK_DIR/words" ;;
  *"commits/aaaa41/statuses"*) [ ! -f "$PK_DIR/unreadable" ] || exit 1; cat "$PK_DIR/status" ;;
  *) : ;;
esac
PKGHEOF
chmod +x "$pk_dir/bin/gh"
pk_tab=$(printf '\t')
# pk_case JOBS WORDS STATUS: pr-checks.sh as an agent runs it, "EXIT|the words it said" with the check lines left out.
pk_case() {
  printf '%b' "$1" > "$pk_dir/jobs"; printf '%b' "$2" > "$pk_dir/words"; printf '%b' "$3" > "$pk_dir/status"
  pk_code=0
  pk_out=$(cd "$pk_dir" && PATH="$pk_dir/bin:$PATH" PK_DIR=$pk_dir GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/pr-checks.sh" 41 2>/dev/null) || pk_code=$?
  printf '%s|%s' "$pk_code" "$(printf '%s\n' "$pk_out" | grep -v '^  ' | grep -v '^Line:' | tr '\n' ' ')"
}
pk_left='classify\tskipped\t1\nchecks\tskipped\t2\nCI passed\tsuccess\t3\n'
pk_ran='classify\tsuccess\t1\nchecks\tsuccess\t2\nCI passed\tsuccess\t3\n'
pk_say="This change's checks were left to SipNShip's line, which decides: its own sign-off passing is not the answer."
eq "a sign-off that handed over while the line has not spoken is waiting, not green, and says the line decides" "2|$pk_say The line has not finished, so this change is waiting; it is not failed. pending " "$(pk_case "$pk_left" 'CI passed\tin_progress\t0\n' 'pending\tWaiting for SipNShip'"'"'s line to check this change\n')"
eq "a part still going is named as the page shows it" "2|$pk_say The line has not finished, so this change is waiting; it is not failed. Still waiting: CI part: water schedule. What passed so far: CI part: checks. pending " "$(pk_case "$pk_left" 'CI part: checks\tsuccess\t0\nCI part: water schedule\tin_progress\t0\nCI passed\tin_progress\t0\n' 'pending\tWaiting for SipNShip'"'"'s line to check this change\n')"
eq "a check that failed in the line is red and names the failed part" "1|$pk_say The line failed it. Failed: CI part: water schedule. What passed: CI part: checks. red " "$(pk_case "$pk_left" 'CI part: checks\tsuccess\t0\nCI part: water schedule\tfailure\t0\nCI passed\tfailure\t0\n' 'failure\tFailed: water schedule.\n')"
eq "a line that could not check it is waiting, never red" "2|$pk_say The line has not finished, so this change is waiting; it is not failed. pending " "$(pk_case "$pk_left" 'CI passed\tfailure\t0\n' 'failure\tNever ran: water schedule.\n')"
eq "a pass says what passed, not that every test ran" "0|$pk_say The line passed it. What passed: CI part: checks, CI part: water schedule. green " "$(pk_case "$pk_left" 'CI part: checks\tsuccess\t0\nCI part: water schedule\tsuccess\t0\nCI passed\tsuccess\t0\n' 'success\tPassed: checks water schedule.\n')"
eq "a pass that names no part says so" "0|$pk_say The line passed it, naming no test part on this commit: only what its own words say ran was checked. green " "$(pk_case "$pk_left" 'CI passed\tsuccess\t0\n' 'success\tPassed: checks.\n')"
touch "$pk_dir/unreadable"
eq "words that cannot be read are never green" "2|$pk_say The line has not finished, so this change is waiting; it is not failed. pending " "$(pk_case "$pk_left" 'CI passed\tin_progress\t0\n' '')"
rm -f "$pk_dir/unreadable"
eq "a change whose own run really ran is read as before, with no word of the line" "0|green " "$(pk_case "$pk_ran" 'CI passed\tsuccess\t0\n' 'success\tPassed.\n')"
eq "a project with no line files reads as before: the check lines and the rollup alone" "0|green " "$(mkdir -p "$pk_dir/bare" && cp -R "$root/templates/scripts/." "$pk_dir/bare/" && rm -f "$pk_dir/bare/ci/queue/line-read.sh" "$pk_dir/bare/ci/queue/line-batch.sh"; printf '%b' "$pk_left" > "$pk_dir/jobs"; printf '%b' 'CI passed\tsuccess\t0\n' > "$pk_dir/words"; printf '%b' 'success\tPassed.\n' > "$pk_dir/status"; pk_code=0; pk_out=$(cd "$pk_dir" && PATH="$pk_dir/bin:$PATH" PK_DIR=$pk_dir GH_REPO=maya/rooftop-garden sh "$pk_dir/bare/pr-checks.sh" 41 2>/dev/null) || pk_code=$?; printf '%s|%s' "$pk_code" "$(printf '%s\n' "$pk_out" | grep -v '^  ' | tr '\n' ' ')")"
rm -rf "$pk_dir"

section 'a test process that crashes is run again once, and never read as a failed test (#3664)'
tc=$(mktemp -d)
printf '%s\n' 'n=$(cat "$1" 2>/dev/null || echo 0); echo $((n+1)) > "$1"' 'case "$2" in' \
  'crash) echo "Error: Worker exited unexpectedly"; exit 1 ;;' \
  'crashonce) [ "$n" -eq 0 ] && { echo "Error: Worker exited unexpectedly"; exit 1; }; echo "Tests  5 passed"; exit 0 ;;' \
  'fail) echo " FAIL  a.test.ts > adds"; echo "Tests  1 failed | 4 passed"; echo "Error: Worker exited unexpectedly"; exit 1 ;;' \
  'esac' > "$tc/fake.sh"
tcr() { rm -f "$tc/count" "$tc/retries"; TEST_CRASH_RETRY_LOG="$tc/retries" sh "$root/../scripts/ci/test-crash-retry.sh" t sh "$tc/fake.sh" "$tc/count" "$1" 2>&1; echo "rc=$?"; }
tc_out=$(tcr crashonce)
eq "a crash and then a pass passes, saying it ran again" "yes rc=0 2" "$(printf '%s' "$tc_out" | grep -q 'running it again once' && printf yes) $(printf '%s' "$tc_out" | tail -n 1) $(cat "$tc/count")"
eq "the retry is counted in the log" "1" "$(wc -l < "$tc/retries" | tr -d ' \r')"
tc_out=$(tcr crash)
eq "a second crash fails the part and says the process crashed twice" "yes rc=1 2" "$(printf '%s' "$tc_out" | grep -q 'the test process crashed twice' && printf yes) $(printf '%s' "$tc_out" | tail -n 1) $(cat "$tc/count")"
tc_out=$(tcr fail)
eq "a failed assertion is never retried" "rc=1 1 no" "$(printf '%s' "$tc_out" | tail -n 1) $(cat "$tc/count") $([ -f "$tc/retries" ] && echo yes || echo no)"
mv "$tc" "$tc.done" 2>/dev/null || true
block_end


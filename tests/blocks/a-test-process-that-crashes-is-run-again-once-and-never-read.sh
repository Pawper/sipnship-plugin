section 'a test process that crashes is run again once, and never read as a failed test (#3664)'
tc=$(mktemp -d)
printf '%s\n' 'n=$(cat "$1" 2>/dev/null || echo 0); echo $((n+1)) > "$1"' 'case "$2" in' \
  'crash) echo "Error: Worker exited unexpectedly"; exit 1 ;;' \
  'crashonce) [ "$n" -eq 0 ] && { echo "Error: Worker exited unexpectedly"; exit 1; }; echo "Tests  5 passed"; exit 0 ;;' \
  'lostonce) echo "Tests  5 passed"; [ "$n" -eq 0 ] && { echo "The batch file cannot be found."; exit 1; }; exit 0 ;;' \
  'lostlate) echo "Tests  5 passed"; echo "The batch file cannot be found."; exit 1 ;;' \
  'lost) echo "The batch file cannot be found."; exit 1 ;;' \
  'lostfail) echo " FAIL  a.test.ts > adds"; echo "Tests  1 failed | 4 passed"; echo "The batch file cannot be found."; exit 1 ;;' \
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
# Windows losing the .cmd file the test program was started by is the run's fault, never the change's (#5589).
tc_out=$(tcr lostonce)
eq "passed tests whose starter file vanished are run again, in plain words, and pass" "yes rc=0 2" "$(printf '%s' "$tc_out" | grep -q 'a problem with the run, not the change' && printf yes) $(printf '%s' "$tc_out" | tail -n 1) $(cat "$tc/count")"
tc_out=$(tcr lostlate)
eq "lost again after every test passed, it is still not the change's failure" "yes rc=0 2" "$(printf '%s' "$tc_out" | grep -q "not the change's failure" && printf yes) $(printf '%s' "$tc_out" | tail -n 1) $(cat "$tc/count")"
tc_out=$(tcr lost)
eq "lost twice with no test run, it is named a problem with the run" "yes rc=75 2" "$(printf '%s' "$tc_out" | grep -q 'A problem with the run, not the change' && printf yes) $(printf '%s' "$tc_out" | tail -n 1) $(cat "$tc/count")"
tc_out=$(tcr lostfail)
eq "a failed test beside the lost file is a failed test" "rc=1 1" "$(printf '%s' "$tc_out" | tail -n 1) $(cat "$tc/count")"
# The step that reads every screen, field and rule: a stand-in package runner that loses its file, in Maya's app.
if [ -f "$root/../scripts/ci/cross-cutting.sh" ]; then
  mkdir -p "$tc/app/scripts/ci" "$tc/app/packages/beds/test" "$tc/app/packages/beds/node_modules" "$tc/app/packages/beds/src" "$tc/bin"
  cp "$root/../scripts/ci/cross-cutting.sh" "$root/../scripts/ci/test-crash-retry.sh" "$tc/app/scripts/ci/"
  printf 'packages/beds/src/*\tpackages/beds/test/beds.test.ts\n' > "$tc/app/scripts/ci/cross-cutting.txt"
  : > "$tc/app/packages/beds/test/beds.test.ts"
  printf '#!/bin/sh\necho "The batch file cannot be found."\nexit 1\n' > "$tc/bin/npx"; chmod +x "$tc/bin/npx"
  tc_out=$(cd "$tc/app" && git init -q -b main && git -c core.autocrlf=false add -A && git -c user.email=t@t -c user.name=t commit -qm base &&
    echo beds > packages/beds/src/beds.ts && git -c core.autocrlf=false add packages/beds/src && git -c user.email=t@t -c user.name=t commit -qm beds &&
    PATH="$tc/bin:$PATH" TEST_CRASH_RETRY_LOG="$tc/retries" GITHUB_ACTIONS= sh scripts/ci/cross-cutting.sh 2>&1; echo "rc=$?")
  eq "a lost starter file never carries the words for a missing field meaning" "yes 0 rc=1" "$(printf '%s' "$tc_out" | grep -q 'A problem with the run, not the change' && printf yes) $(printf '%s\n' "$tc_out" | grep -c 'plain meaning') $(printf '%s\n' "$tc_out" | tail -n 1)"
fi
mv "$tc" "$tc.done" 2>/dev/null || true
block_end


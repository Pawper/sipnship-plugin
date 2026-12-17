section 'owner console (node)'
if command -v node >/dev/null 2>&1; then
  . "$root/tests/node-run-lib.sh"
  node_run "$root/tests/console.log" --test-timeout=300000 --test-reporter tap "$root"/console/test/*.test.js
  console_rc=$node_run_rc
  console_left=$node_run_left
  if [ "$console_rc" -ne 0 ] && [ "$(console_crash_only "$root/tests/console.log")" = yes ]; then
    # A file crashed the process outright, not an assertion of its own: rare,
    # and which file it lands on moves around under load (Windows
    # STATUS_ACCESS_VIOLATION, #2897). Retried once before the block fails.
    printf 'retry  a test file crashed the process outright, not an assertion: retrying once\n'
    node_run "$root/tests/console.log" --test-timeout=300000 --test-reporter tap "$root"/console/test/*.test.js
    console_rc=$node_run_rc
    console_left=$node_run_left
  fi
  # A test file whose tests were over but left a program running was ended by the run, with what it started; it is a failure
  # of that file, named here with the program, whatever its tests said.
  if [ -n "$console_left" ]; then
    fail=$((fail + 1))
    printf 'FAIL  a console test file left a program running (it was ended):\n%s\n' "$console_left"
    block_failed "$(printf 'FAIL  a console test file left a program running (it was ended):\n%s' "$console_left")"
  fi
  if [ "$console_rc" -eq 0 ]; then
    node_count=$(sed -n 's/^# pass \([0-9]*\).*/\1/p' "$root/tests/console.log" | tr -d '\r')
    pass=$((pass + ${node_count:-0}))
    printf 'ok    %s console tests\n' "${node_count:-0}"
  else
    fail=$((fail + 1))
    printf 'FAIL  console tests, see tests/console.log\n'
    grep -E '^# (fail|pass)' "$root/tests/console.log"
    # The failing case by name, with its message, in this run's own log.
    console_why=$(sh "$root/tests/console-failures.sh" "$root/tests/console.log")
    printf '%s\n' "$console_why"
    block_failed "$(printf 'FAIL  console tests\n%s' "$console_why")"
  fi
  mv "$root/tests/console.log" "$root/tests/console.log.last"
else
  printf 'skip  node is not installed, so the console tests did not run\n'
fi


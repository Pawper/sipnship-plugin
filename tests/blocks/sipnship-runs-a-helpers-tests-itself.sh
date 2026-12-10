# What a Hermes helper says it did is held against what ran: a report with no tool call is marked unverified, and
# the tests for the files it changed are run by SipNShip (scripts/checks/run-tests.js, shared with the Claude side).
section 'SipNShip runs the tests a helper changed'
rt_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
rt_dir=$(mktemp -d "${TMPDIR:-/tmp}/rt-XXXXXX")

eq "the tests for a changed file are run here: passed, failed, none named, no runner, a committed change, and the sign-in is out of reach" \
  "nothing=ok passed=ok named=ok signin=ok failed=ok notest=ok notrun=ok committed=ok" \
  "$(node "$(rt_m "$root/tests/hermes-run-tests-cases.js")" "$(rt_m "$rt_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

rt_py=""
for rt_p in python3 python py; do "$rt_p" -c 'pass' >/dev/null 2>&1 && { rt_py=$rt_p; break; }; done
if [ -z "$rt_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  node "$(rt_m "$root/tests/hermes-run-tests-cases.js")" "$(rt_m "$rt_dir/two")" fixture >/dev/null 2>&1
  eq "a report from a helper that ran nothing is marked unverified, the test sentence and the reply carry SipNShip's own run" \
    "none=ok unrecorded=ok refused=ok ran=ok marked=ok left=ok noresults=ok tests=ok proof=ok missing=ok claim=ok goal=ok sent=ok reply=ok once=ok other=ok watch=ok" \
    "$("$rt_py" "$(rt_m "$root/tests/hermes-checks-cases.py")" "$(rt_m "$rt_dir/two")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

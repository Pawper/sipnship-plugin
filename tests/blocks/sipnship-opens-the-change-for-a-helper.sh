# A helper's small change that passes is committed, pushed and opened as a pull request by SipNShip's own step
# (scripts/checks/open-change.js, shared with the Claude side), never by the agent; large or sensitive changes and
# changes with no failing-first test stay in the work copy. The Python caller only asks and reports.
section 'SipNShip opens the change for a helper'
oc_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
oc_dir=$(mktemp -d "${TMPDIR:-/tmp}/oc-XXXXXX")

eq "a small passing change with a new test is filed, pushed and opened; a big, long, sensitive, protected or untested change, or a red one, is not sent and nothing reaches GitHub" \
  "opened=ok branch=ok order=ok words=ok commit=ok many=ok long=ok touchy=ok outside=ok hooks=ok nothing=ok notest=ok red=ok quiet=ok checked=ok title=ok" \
  "$(node "$(oc_m "$root/tests/hermes-open-change-cases.js")" "$(oc_m "$oc_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

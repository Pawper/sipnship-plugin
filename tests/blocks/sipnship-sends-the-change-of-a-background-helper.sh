# A helper sent to the background, that commits its own work on a named issue, is still tested and sent by SipNShip:
# the plugin acts when Hermes says the helper stopped, not on a tool result that may hold only "dispatched".
section 'SipNShip sends the change of a background helper'
bh_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
bh_dir=$(mktemp -d "${TMPDIR:-/tmp}/bh-XXXXXX")
bh_py=""
for bh_p in python3 python py; do "$bh_p" -c 'pass' >/dev/null 2>&1 && { bh_py=$bh_p; break; }; done
if [ -z "$bh_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "a helper that ran in the background and committed its own work is tested, proven and opened as one change closing the named issue, once, and the reply says so" \
    "moment=ok dispatched=ok reply=ok branch=ok issue=ok title=ok once=ok commit=ok marked=ok" \
    "$(node "$(bh_m "$root/tests/hermes-background-cases.js")" "$(bh_m "$bh_dir/one")" "$bh_py" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

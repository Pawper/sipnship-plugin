# The tests SipNShip runs on a helper's work copy (run-tests.js, failing-first.js) start in one sandbox where the machine can make
# one (Linux, WSL): no sign-in, no network, only that copy to read or change, a time limit that kills it, nothing left running
# (#4673). Each is tried by a stand-in test program that tries it, with a control that shows the stand-in could have seen it.
# Where there is no sandbox the tests run as before with their protections, and the result says so in plain words; that is
# tried on every machine. The sandbox cases need Linux with bubblewrap and are named only where they can run. Stand-ins only.
section 'a helper'"'"'s tests run in a sandbox where the machine has one'
hb_dir=$(mktemp -d "${TMPDIR:-/tmp}/hb-XXXXXX")
hb_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hb_cases="$(hb_m "$root/tests/hermes-sandbox-cases.js")"
if [ "$(node "$hb_cases" "$(hb_m "$hb_dir/names")" names | tr -d '\r' | wc -w)" -lt 18 ]; then
  printf 'NOT RUN: the sandbox cases need Linux with bubblewrap and user spaces switched on; the cases for a machine without one ran. Run this block on Ubuntu.\n'
fi
eq "the tests run in a sandbox that holds no sign-in, other file, network or way out, and say where they ran; with no sandbox they run as before and say so" \
  "$(node "$hb_cases" "$(hb_m "$hb_dir/names")" names | tr -d '\r')" \
  "$(node "$hb_cases" "$(hb_m "$hb_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

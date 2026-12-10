# The words a hand-off gives a Hermes helper carry the failing-first rule, with and without a named issue (hermes/__init__.py).
section 'a Hermes helper is told what SipNShip will check'
hb_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hb_dir=$(mktemp -d "${TMPDIR:-/tmp}/hb-XXXXXX"); git init -q "$hb_dir/p" 2>/dev/null
hb_py=""
for hb_p in python3 python py; do "$hb_p" -c 'pass' >/dev/null 2>&1 && { hb_py=$hb_p; break; }; done
if [ -z "$hb_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "a hand-off tells the helper its work folder and that a code change needs a new test that fails without it, with no issue named, with one named, and for every task" \
    "folder=ok told=ok goal=ok named-told=ok named-words=ok every-task=ok" \
    "$("$hb_py" "$(hb_m "$root/tests/hermes-brief-cases.py")" "$(hb_m "$hb_dir/p")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

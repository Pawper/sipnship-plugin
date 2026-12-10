# A hand-off that names an issue gives the helper that issue's own words (hermes/issue.py).
section 'a Hermes helper works on an existing issue from its own words'
hi_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hi_dir=$(mktemp -d "${TMPDIR:-/tmp}/hi-XXXXXX"); git init -q "$hi_dir/p" 2>/dev/null
hi_py=""
for hi_p in python3 python py; do "$hi_p" -c 'pass' >/dev/null 2>&1 && { hi_py=$hi_p; break; }; done
if [ -z "$hi_py" ]; then
  echo "skipped: no Python on this machine (Hermes brings its own; the adapter runs only inside it)"
else
  eq "a hand-off naming an issue gives the helper that issue's words as data, drops the coordinator's retelling, remembers the issue to close, and refuses one that is closed or busy" \
    "named=ok several=ok words=ok title=ok read=ok copy=ok closes=ok closed=ok busy=ok plain=ok" \
    "$("$hi_py" "$(hi_m "$root/tests/hermes-issue-cases.py")" "$(hi_m "$hi_dir/p")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi

# A code change is sent up only with a new test that fails without it, shown by SipNShip's own three runs
# (scripts/checks/failing-first.js, shared with the Claude side); the work copy is put back exactly after each.
section 'a code change carries a test that fails without it'
ff_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
ff_dir=$(mktemp -d "${TMPDIR:-/tmp}/ff-XXXXXX")

eq "a new test that fails without the change is proof; no test, a test that passes anyway, a red test, a reworded old test are not; a new file that cannot load counts; no code needs none; a commit counts" \
  "proven=ok notest=ok passes=ok red=ok old=ok load=ok nocode=ok committed=ok" \
  "$(node "$(ff_m "$root/tests/hermes-failing-first-cases.js")" "$(ff_m "$ff_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

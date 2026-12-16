# A change a Hermes agent wrote is never tested on this computer: a mark set by the round makes run-tests.js and failing-first.js
# refuse, the change opens held (queue:hold and the full checks on from the first call, the hold read back, closed if absent),
# only the files the issue names and their tests may change, and the words say what was not shown. Stand-ins only.
section 'nothing a Hermes agent wrote runs on this computer'
rg_guard() { if command -v cygpath >/dev/null 2>&1; then node "$(cygpath -m "$root/tests/hermes-real-folder-guard.js")"; else node "$root/tests/hermes-real-folder-guard.js"; fi; }
rg_before=$(rg_guard)
nr_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
nr_dir=$(mktemp -d "${TMPDIR:-/tmp}/nr-XXXXXX")

eq "the mark stops both scripts, a Hermes change opens held without a test run and says so, a lost hold closes it, only named files and their tests pass, a round marks the opening, and a project whose checks run no tests is left for Claude" \
  "run-tests-refuses=ok failing-first-refuses=ok runner-refuses-in-process=ok control-runs-without-the-mark=ok opened-without-running=ok held-from-the-start=ok hold-read-back=ok words-on-the-change=ok words-in-the-outcome=ok commit-says-not-run=ok mark-put-back=ok no-hold-closes=ok other-file=ok new-config=ok new-setup-file=ok setup-named-by-the-issue=ok folders-own-config=ok another-packages-test=ok no-file-named=ok round-marks-the-opening=ok no-ci-tests-left-for-claude=ok" \
  "$(node "$(nr_m "$root/tests/hermes-no-run-cases.js")" "$(nr_m "$nr_dir/one")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

# A test never writes to SipNShip's real Hermes root for rounds, on this computer or on a build machine: nothing in it was created,
# changed or removed while this block ran.
eq "nothing in SipNShip's real Hermes folder for rounds was created or changed by this block" "$rg_before" "$(rg_guard)"

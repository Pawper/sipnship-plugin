section 'test parts: only for the classes touched, side by side, stopping at the first red'
# A pull request that touches this machinery runs its parts as their own choice (SUITE_BLOCKS, SUITE_DEALT_PART); the cases below set what they need.
unset TOUCHED_OWN TEST_TOUCHED_FILES SUITE_BLOCKS SUITE_DEALT_PART
pj_fx="$root/tests/fixtures/parts"
pj_classes=$(cat "$pj_fx/classes.txt")
pj_matrix() { parts_matrix "$(class_parts "$(classify_paths "$(cat "$pj_fx/paths-$1.txt")" "$pj_classes")" "$pj_classes")"; }
eq "a class with three parts is three matrix entries" '["beds","watering","sensors"]' "$(pj_matrix web-only)"
eq "a class with no parts is no entry" '[]' "$(pj_matrix docs-only)"
eq "a change touching two classes runs the parts of both" '["beds","watering","sensors","endings"]' "$(pj_matrix two-classes)"
eq "an unclassified path runs every part" '["beds","watering","sensors","endings"]' "$(pj_matrix unclassified)"
eq "main's full run takes every part, with its command" "4 sh scripts/ci/line-endings.sh" "$(class_parts all "$pj_classes" | grep -c .) $(class_parts all "$pj_classes" | awk -F '\t' '$1 == "endings" { print $2 }')"
eq "a project with no parts lines builds no matrix" '[]' "$(parts_matrix "$(class_parts 'app ci other' "$(grep -v '^!parts' "$pj_fx/classes.txt")")")"
eq "a name given twice runs once" '["a"]' "$(parts_matrix "$(class_parts 'x y' "$(printf '!parts x a=one\n!parts y a=two')")")"
eq "the template's classes.txt has no parts, so a new project runs as before" '[]' "$(parts_matrix "$(class_parts other "$(cat "$root/templates/scripts/ci/classes.txt")")")"
mp_f=$(mktemp); sed -n '/^machine_probe()/,/^}/p' "$root/templates/scripts/ci/test-parts.sh" > "$mp_f"
eq "the probe says what a start of sh and of git cost, in milliseconds" "yes" "$(sh -c '. "$1"; machine_probe' sh "$mp_f" | grep -Eq '^a start of sh takes [0-9]+ ms and a start of git [0-9]+ ms$' && echo yes)"
eq "a part prints the probe before its tests, so a slow machine is told from a slow test" "1" "$(grep -c 'echo "Machine probe: ' "$root/templates/scripts/ci/test-parts.sh")"
eq "test-parts.sh, the classify step and the tests job are in the template" "2 1 1" "$(grep -c 'test-parts.sh matrix' "$root/templates/.github/workflows/ci.yml") $(grep -c "fromJSON(needs.classify.outputs.win_parts || needs.gate.outputs.win_parts || '\[\]')" "$root/templates/.github/workflows/ci.yml") $(grep -cx 'scripts/ci/test-parts.sh' "$root/templates/OWNED.txt")"
pj_ci="$root/templates/.github/workflows/ci.yml"
pj_tests=$(awk '$0 == "  tests:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci")
pj_full=$(awk '$0 == "  full:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci")
pj_gate=$(awk '$0 == "  gate:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci")
eq "main's gate takes every part as the same matrix, not one serial job" "1 1 0 0" "$(printf '%s\n' "$pj_gate" | grep -c 'test-parts.sh matrix all') $(printf '%s\n' "$pj_tests" | grep -c "fail-fast: \${{ github.event_name == 'pull_request' }}") $(printf '%s\n' "$pj_tests" | grep -c "^    if: github.event_name == 'pull_request'") $(printf '%s\n' "$pj_full" | grep -c 'test-parts.sh')"
eq "the gate's parts go to the end, and a red gate opens or adds to the red-main issue (through the one script)" "1 1 1 1" "$(printf '%s\n' "$pj_tests" | grep -c "CI_FULL_RUN: \${{ github.event_name != 'pull_request' && 'yes' || '' }}") $(grep -c '^    needs: \[full, tests, tests-linux\]' "$pj_ci") $(grep -c '^    needs: \[gate, full, tests, tests-linux\]' "$pj_ci") $(grep -c 'report-red.sh result' "$pj_ci")"
eq "main gets no run on push: an hourly schedule and a by-hand run instead" "0 1 1" "$(sed -n '/^on:/,/^[a-z]/p' "$pj_ci" | grep -c '^  push:') $(grep -c "^    - cron: '0 \* \* \* \*'" "$pj_ci") $(grep -c '^  workflow_dispatch:' "$pj_ci")"
eq "the quiet time lives in one place, read by the gate script" "1 1 0" "$(grep -c 'GATE_QUIET_MINUTES: 60' "$pj_ci") $(grep -c 'GATE_QUIET_MINUTES:-60' "$root/templates/scripts/ci/gate.sh") $(grep -c -e '-lt 60' -e ':-60' -e '"60"' "$root/templates/scripts/ci/gate-lib.sh")"
eq "no test or app job runs on a push or a schedule but through the gate" "1 1 1 1" "$(printf '%s\n' "$pj_tests" | grep -c '^    needs: \[gate, classify\]') $(awk '$0 == "  checks:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci" | grep -c "^    if: github.event_name == 'pull_request'") $(awk '$0 == "  classify:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci" | grep -c "^    if: github.event_name == 'pull_request'") $(awk '$0 == "  app:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci" | grep -c '^    needs: classify')"
eq "a run's jobs join the line together: no job waits on checks but CI passed" "1" "$(grep -c '^    needs:.*checks' "$pj_ci")"
eq "classify gives the matrix its parts; checks keeps only its own classes" "1 0" "$(awk '$0 == "  classify:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci" | grep -c 'test-parts.sh matrix "\$classes"') $(awk '$0 == "  checks:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci" | grep -c 'test-parts.sh matrix')"
eq "the tests job has a plain name, the part in its step" "1 0 1" "$(printf '%s\n' "$pj_tests" | grep -cx '    name: tests') $(printf '%s\n' "$pj_tests" | grep -c '^    name: .*matrix') $(printf '%s\n' "$pj_tests" | grep -c 'name: Run the ${{ matrix.part }} part')"

pj_repo="$root/../scripts/ci/classes.txt"
if [ -f "$pj_repo" ] && grep -q '^!parts plugin' "$pj_repo"; then
  pj_rc=$(cat "$pj_repo")
  for pj_case in web-only:'[]' plugin:'["queue-console","shell-2","shell-1-4","shell-3","shell-5","shell-6","shell-7"]' ci:'["queue-console","shell-2","shell-1-4","shell-3","shell-5","shell-6","shell-7","packages"]' unclassified:'["queue-console","shell-2","shell-1-4","shell-3","shell-5","shell-6","shell-7","packages","web"]'; do
    pj_name=${pj_case%%:*}
    eq "this repository's suite for a $pj_name change" "${pj_case#*:}" "$(parts_matrix "$(class_parts "$(classify_paths "$(cat "$pj_fx/paths-$pj_name.txt")" "$pj_rc")" "$pj_rc")")"
  done
  eq "each of this repository's plugin parts stops at the first red, and a pull request asks for seven machines, not nine (#3981: the proving-once tests have a job of their own)" "7 9" "$(class_parts plugin "$pj_rc" | grep -c 'run.sh --fail-fast --part') $(class_parts plugin "$pj_rc" | grep -o 'run.sh --fail-fast --part' | wc -l | tr -d ' ')"
  pj_repo_matrix() { parts_matrix "$(class_parts "$(classify_paths "$(cat "$pj_fx/paths-$1.txt")" "$pj_rc")" "$pj_rc")"; }
  eq "a service change is the service class and runs the packages part, the service's checks beside core's" 'service ["packages"]' "$(classify_paths "$(cat "$pj_fx/paths-service.txt")" "$pj_rc") $(pj_repo_matrix service)"
  eq "a core change is the core class and runs core's and the service's parts, since the service imports core" 'core ["packages"]' "$(classify_paths "$(cat "$pj_fx/paths-core.txt")" "$pj_rc") $(pj_repo_matrix core)"
  eq "a change to the lock file runs the service and core parts too" '["packages"]' "$(pj_repo_matrix deps)"
  eq "a web-only change runs neither the service's nor core's parts" '[]' "$(pj_repo_matrix web-only)"
  eq "a script outside the plugin and CI runs the shell parts and the packages part (#5099: a package test may read it)" 'scripts ["queue-console","shell-2","shell-1-4","shell-3","shell-5","shell-6","shell-7","packages"]' "$(classify_paths "$(cat "$pj_fx/paths-scripts.txt")" "$pj_rc") $(pj_repo_matrix scripts)"
  eq "a design-only change (a mock) runs only the packages part (#5099)" 'design ["packages"]' "$(classify_paths "$(cat "$pj_fx/paths-design.txt")" "$pj_rc") $(pj_repo_matrix design)"
  eq "a plugin-only change runs neither the service's nor core's parts" "0" "$(pj_repo_matrix plugin | grep -c -e packages -e web)"
  eq "an unclassified path runs the packages part with the rest" "1" "$(pj_repo_matrix unclassified | tr ',' '\n' | grep -c packages)"
  eq "the packages part and the web part each install the packages first, then run each check as a named step" "2 2 1" "$(class_parts all "$pj_rc" | grep -c 'install-packages.sh && ') $(class_parts all "$pj_rc" | grep -c 'tsc --noEmit -p packages/') $(class_parts all "$pj_rc" | grep -c 'vitest run packages/')"
  # A web test once failed on main for two hours while main's own run
  # skipped it (sipnship#1982): the web package's type-check and tests are
  # "main-web" class parts, a class no path names, so they join main's full
  # run (every part of every class) without ever joining a pull request's
  # own matrix beside its "app" job.
  eq "main's full run also carries the web package's own type-check and tests" '["queue-console","shell-2","shell-1-4","shell-3","shell-5","shell-6","shell-7","packages","web"]' "$(parts_matrix "$(class_parts all "$pj_rc")" "$pj_rc")"
  eq "a web-only change never runs them on its own pull request; classify never names main-web" "0" "$(pj_repo_matrix web-only | grep -c web)"
  # The matrix starts the longest part first; parts-order-check.sh holds the order and a length for every part (it never fails a part for being slow).
  eq "this repository's parts are listed longest first, each with a length" "0" "$(sh "$root/../scripts/ci/parts-order-check.sh" >/dev/null 2>&1; echo $?)"
  pj_ord=$(mktemp -d); cp "$root/../scripts/ci/parts-order-check.sh" "$root/../scripts/ci/lib.sh" "$pj_ord/"
  sed 's/shell-3=[0-9][0-9]*/shell-3=5000/' "$pj_repo" > "$pj_ord/classes.txt"
  eq "a long part listed after a short one fails the order check, naming it" "1 yes" "$(sh "$pj_ord/parts-order-check.sh" >/dev/null 2>"$pj_ord/err"; printf "%s " "$?"; grep -q 'shell-3 (5000 s) is listed after shell-1-4' "$pj_ord/err" && echo yes || echo no)"
  sed 's/ shell-3=[0-9][0-9]*//' "$pj_repo" > "$pj_ord/classes.txt"
  eq "a part with no length fails the order check, naming it" "1 yes" "$(sh "$pj_ord/parts-order-check.sh" >/dev/null 2>"$pj_ord/err"; printf "%s " "$?"; grep -q 'shell-3 has no length' "$pj_ord/err" && echo yes || echo no)"
  # The faults a full run found on main are caught on the pull request (#2184): suite-parts-check.sh reads the suite's files and runs none of it.
  eq "this repository's suite blocks, parts and part commands pass the suite-parts check" "0" "$(sh "$root/../scripts/ci/suite-parts-check.sh" >/dev/null 2>&1; echo $?)"
  pj_sp=$(mktemp -d); mkdir -p "$pj_sp/tests"; cp "$root/tests/parts-lib.sh" "$pj_sp/tests/"
  printf "#!/bin/sh\nsection 'garden beds'\n:\nsection 'watering'\n:\n# --- end of blocks\n" > "$pj_sp/tests/run.sh"
  printf 'beds garden beds\nwet watering\n' > "$pj_sp/tests/parts.txt"
  printf '!parts plugin beds=cd plugin && sh tests/run.sh --part beds; wet=sh scripts/ci/there.sh\n' > "$pj_sp/classes.txt"
  mkdir -p "$pj_sp/top/scripts/ci" "$pj_sp/top/plugin/tests"; : > "$pj_sp/top/scripts/ci/there.sh"; : > "$pj_sp/top/plugin/tests/run.sh"
  pj_spc() { SUITE_ROOT="$pj_sp" SUITE_TOP="$pj_sp/top" CLASSES_FILE="$pj_sp/classes.txt" sh "$root/../scripts/ci/suite-parts-check.sh" 2>&1; }
  eq "a suite whose blocks are each in one part and whose commands run passes" "0" "$(pj_spc >/dev/null; echo $?)"
  printf "section 'drying rack'\n:\n" >> "$pj_sp/tests/run.sh"
  eq "a block named in no part fails on the pull request, naming it" "1 yes" "$(pj_spc > "$pj_sp/out"; printf '%s ' "$?"; grep -q 'named in no part: drying rack' "$pj_sp/out" && echo yes || echo no)"
  printf 'wet drying rack\nwet garden beds\n' >> "$pj_sp/tests/parts.txt"
  eq "a block named in two parts fails, naming it" "1 yes" "$(pj_spc > "$pj_sp/out"; printf '%s ' "$?"; grep -q 'named in 2 parts: garden beds' "$pj_sp/out" && echo yes || echo no)"
  printf 'beds garden beds\nwet watering\nwet drying rack\nwet old block\n' > "$pj_sp/tests/parts.txt"
  eq "a line of the parts file that names no block fails, naming it" "1 yes" "$(pj_spc > "$pj_sp/out"; printf '%s ' "$?"; grep -q '  old block' "$pj_sp/out" && echo yes || echo no)"
  printf 'beds garden beds\nwet watering\nwet drying rack\n' > "$pj_sp/tests/parts.txt"
  printf "#!/bin/sh\nsection 'garden beds'\nif true; then\nsection 'watering'\nsection 'drying rack'\n" > "$pj_sp/tests/run.sh"
  eq "a suite file that does not parse fails, naming it" "1 yes" "$(pj_spc > "$pj_sp/out"; printf '%s ' "$?"; grep -q 'plugin/tests/run.sh does not parse under sh' "$pj_sp/out" && echo yes || echo no)"
  printf "#!/bin/sh\nsection 'garden beds'\nsection 'watering'\nsection 'drying rack'\n" > "$pj_sp/tests/run.sh"
  printf '!parts plugin beds=cd plugin && sh tests/run.sh --part bogus; wet=sh scripts/ci/missing.sh\n' > "$pj_sp/classes.txt"
  eq "a part command naming a script that is not there, or a part that does not exist, fails, naming each" "1 yes yes" "$(pj_spc > "$pj_sp/out"; printf '%s ' "$?"; grep -q 'no part called bogus' "$pj_sp/out" && printf 'yes '; grep -q 'scripts/ci/missing.sh is not there' "$pj_sp/out" && echo yes)"
  eq "the web part installs the packages first, then runs the type-check and the tests as named steps" "1" "$(class_parts all "$pj_rc" | awk -F'\t' '$1 == "web" && index($2, "install-packages.sh && ")' | grep -c .)"
  pj_ci_repo="$root/../.github/workflows/ci.yml"
  pj_pr_on=$(for pj_j in checks app tests screens; do awk -v j="  $pj_j:" '$0 == j {f=1; next} /^  [a-z-]*:$/ {f=0} f && /^    runs-on:/' "$pj_ci_repo"; done)
  eq "every pull-request job asks for the machines by one expression (the quick checks and the app build put the Linux machine first, in front of it): a batch or rush test head for any machine (#3733), a change for the ordinary ones, any machine when none is kept; the test parts of the scheduled run of main leave the kept machines to the queue (#4844)" "3 4 4 1" "$(printf '%s\n' "$pj_pr_on" | grep -c "vars.CI_KEEP_RUNNER == 'on' && ((startsWith(github.head_ref, 'batch-') || startsWith(github.head_ref, 'rush-')) && '\[\"self-hosted\",\"windows\"\]' || '\[\"self-hosted\",\"windows\",\"pr\"\]') || '\[\"self-hosted\",\"windows\"\]'") $(printf '%s\n' "$pj_pr_on" | sort -u | grep -c .) $(printf '%s\n' "$pj_pr_on" | sort -u | grep -c "github.event_name == 'pull_request' && vars.CI_KEEP_RUNNER == 'on'") $(grep -c "a batch's run may take any machine" "$root/templates/scripts/ci/RUNNERS.md")"
  # The last check of a change has a place of its own where ci.yml gives it one (tests/signoff-place.sh).
  . "$root/tests/signoff-place.sh"
  eq "the gate, classify and main's jobs take any runner" "0" "$(for pj_j in gate classify full report-red report-green; do awk -v j="  $pj_j:" '$0 == j {f=1; next} /^  [a-z-]*:$/ {f=0} f && /^    runs-on:/' "$pj_ci_repo"; done | grep -c 'CI_KEEP_RUNNER')"
  # A run started by hand on a branch other than main (to check it fully
  # before merging) is never read as main going red or green: report-red
  # and report-green's own "if" also asks for main's own ref (sipnship#2204).
  eq "report-red and report-green only ever report for a run on main's own commit, in this repository and the template" "1 1 1 1" "$(awk '$0 == "  report-red:" {f=1; next} /^  [a-z-]*:$/ {f=0} f && /^    if:/' "$pj_ci_repo" | grep -c "github.ref == 'refs/heads/main'") $(awk '$0 == "  report-green:" {f=1; next} /^  [a-z-]*:$/ {f=0} f && /^    if:/' "$pj_ci_repo" | grep -c "github.ref == 'refs/heads/main'") $(awk '$0 == "  report-red:" {f=1; next} /^  [a-z-]*:$/ {f=0} f && /^    if:/' "$pj_ci" | grep -c "github.ref == 'refs/heads/main'") $(awk '$0 == "  report-green:" {f=1; next} /^  [a-z-]*:$/ {f=0} f && /^    if:/' "$pj_ci" | grep -c "github.ref == 'refs/heads/main'")"
  eq "a core change also runs the web job, and the tests job carries the Mote's token" "1 1" "$(grep -c "^    if: github.event_name == 'pull_request' && needs.classify.outputs.full == 'yes' && (.*classes, 'core')" "$pj_ci_repo") $(awk '$0 == "  tests:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci_repo" | grep -c 'GH_PACKAGES_TOKEN')"
  # A change under the web package always runs its own pull request's app
  # job straight away, never deferred to the batch-first cheap gate
  # (sipnship#1982's second case, PR #1983's styles-and-test change), unless
  # the builder asked to hold it.
  pj_classify_repo=$(awk '$0 == "  classify:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci_repo")
  # The quick checks run on the Linux build machine while one is online and idle and "checks" is listed for it
  # (scripts/ci/linux-machine.sh placed checks), read by the classify job as the run starts.
  pj_checks_repo=$(awk '$0 == "  checks:" {f=1; next} /^  [a-z-]*:$/ {f=0} f' "$pj_ci_repo")
  eq "the quick checks wait only on classify, ask for the Linux machine when it said yes and take the same shell either way" "1 1 1 1" "$(printf '%s\n' "$pj_checks_repo" | grep -c '^    needs: classify$') $(printf '%s\n' "$pj_checks_repo" | grep -c "needs.classify.outputs.checks_linux == 'yes' && '\[\"self-hosted\",\"linux\",\"linux-build\"\]'") $(printf '%s\n' "$pj_checks_repo" | grep -c "shell: \${{ needs.classify.outputs.checks_linux == 'yes' && 'bash --noprofile --norc -eo pipefail {0}'") $(printf '%s\n' "$pj_classify_repo" | grep -c 'checks_linux')"
  eq "a change under packages/web forces its own pull request's full run" "1 1" "$(printf '%s\n' "$pj_classify_repo" | grep -c "grep -q '\^packages/web/'") $(printf '%s\n' "$pj_classify_repo" | grep -c 'queue:hold')"
fi
eq "a web-only change is app and docs" "app docs" "$(classify_paths "$(cat "$pj_fx/paths-web-only.txt")" "$pj_classes" | tr ' ' '\n' | sort | tr '\n' ' ' | sed 's/ $//')"
pj_blocks=$(suite_text "$root/tests/run.sh" | suite_blocks)
eq "every block of the suite is named in exactly one part, in tests/parts.txt" "" "$(printf '%s\n' "$pj_blocks" | while IFS= read -r b; do c=$(parts_data | awk -v b="$b" '{ n = $0; sub(/^[^ ]+ /, "", n); if (n == b) c++ } END { print c + 0 }'); [ "$c" = 1 ] || echo "$b"; done)"
eq "every line of tests/parts.txt names a block of the suite" "" "$(parts_data | sed 's/^[^ ]* //' | while IFS= read -r b; do printf '%s\n' "$pj_blocks" | grep -qxF -- "$b" || echo "$b"; done)"
eq "the parts are the first column of tests/parts.txt, and no block list is kept in the library" "$(parts_data | awk '{ print $1 }' | sort -u | tr '\n' ' ')0" "$(part_names | sort | tr '\n' ' ')$(grep -c 'parts_queue_blocks' "$root/tests/parts-lib.sh")"
pj_pf="$pj_fx/parts.txt"
eq "the file gives the part names in its order" "beds wet console" "$(PARTS_FILE=$pj_pf part_names | tr '\n' ' ' | sed 's/ $//')"
eq "a block the file names nowhere belongs to no part" "beds||wet" "$(PARTS_FILE=$pj_pf part_of 'garden beds')|$(PARTS_FILE=$pj_pf part_of 'watering schedule')|$(PARTS_FILE=$pj_pf part_of 'drain')"
eq "a block named nowhere runs in none of the parts" "0" "$(for p in beds wet console; do PARTS_FILE=$pj_pf part_script $p < "$pj_fx/suite.sh"; done | grep -c "section 'watering schedule'")"
eq "each part keeps the prelude and the summary, and only its own blocks" "1 1 1 0" "$(unset SUITE_BLOCKS SUITE_DEALT_PART; t=$(PARTS_FILE=$pj_pf part_script wet < "$pj_fx/suite.sh"); { printf '%s\n' "$t" | grep -c '^pass=0'; printf '%s\n' "$t" | grep -c 'stop_if_red'; printf '%s\n' "$t" | grep -c "section 'drain'"; printf '%s\n' "$t" | grep -c "section 'garden beds'"; } | tr '\n' ' ' | sed 's/ $//')"
if [ -f "$pj_repo" ] && grep -q '^!parts plugin' "$pj_repo"; then
  eq "the matrix runs every part of tests/parts.txt, once, grouped into fewer jobs" "$(part_names | sort | tr '\n' ' ')" "$(class_parts plugin "$pj_rc" | grep -o -e '--part [a-z0-9-]*' | sed 's/^--part //' | sort | tr '\n' ' ')"
fi
eq "every block of the suite falls in a part the file lists" "" "$(printf '%s\n' "$pj_blocks" | while IFS= read -r b; do part_names | grep -qxF -- "$(part_of "$b")" || echo "$b"; done)"
eq "the wet part keeps the prelude, its block and the summary" "1 0 1 0 1" "$(unset SUITE_BLOCKS SUITE_DEALT_PART; PARTS_LIB=x; t=$(PARTS_FILE=$pj_pf part_script wet < "$pj_fx/suite.sh"); for s in '^pass=0' "garden beds" "section 'drain'" 'owner console' 'stop_if_red'; do printf '%s\n' "$t" | grep -c "$s"; done | tr '\n' ' ' | sed 's/ $//')"
eq "the console part keeps only the console block" "0 1" "$(unset SUITE_BLOCKS SUITE_DEALT_PART; t=$(PARTS_FILE=$pj_pf part_script console < "$pj_fx/suite.sh"); printf '%s\n' "$t" | grep -c 'watering' | tr '\n' ' '; printf '%s\n' "$t" | grep -c 'owner console')"
pj_out=$(PARTS_LIB="$root/tests/parts-lib.sh" FAIL_FAST=yes sh "$pj_fx/suite.sh"; echo "rc $?")
eq "with --fail-fast the run stops after the first failing block, naming it" "1 2 0 rc 1" "$(printf '%s\n' "$pj_out" | grep -c 'Stopped at the first failing block: watering schedule') $(printf '%s\n' "$pj_out" | grep -c '^FAIL  the morning round waters the herbs$') $(printf '%s\n' "$pj_out" | grep -c 'the queue drains') $(printf '%s\n' "$pj_out" | tail -n 1)"
pj_out=$(PARTS_LIB="$root/tests/parts-lib.sh" sh "$pj_fx/suite.sh"; echo "rc $?")
eq "without it every block runs" "1 0 rc 1" "$(printf '%s\n' "$pj_out" | grep -c 'the queue drains') $(printf '%s\n' "$pj_out" | grep -c 'Stopped at') $(printf '%s\n' "$pj_out" | tail -n 1)"
pj_lim='# seconds, then the block
90 watering schedule

120 the queue drains'
eq "a block the limits file names gets its limit" "90" "$(block_limit 'watering schedule' "$pj_lim")"
eq "any other block gets 60 seconds" "60" "$(block_limit 'garden beds' "$pj_lim")"
eq "a block over its limit warns, naming its time, and passes" "1 1 0" "$(block='garden beds'; block_start=$(( $(date +%s) - 61 )); fail=0; block_fails=; GITHUB_ACTIONS=; pj_o=$(block_end; echo "fail=$fail"); printf '%s\n' "$pj_o" | grep -c '^WARN  the block "garden beds" took 6[0-9]s, over its limit of 60s' | tr '\n' ' '; printf '%s\n' "$pj_o" | grep -c '^fail=0$' | tr '\n' ' '; printf '%s\n' "$pj_o" | grep -c '^FAIL')"
eq "on CI the warning is also an annotation naming the block" "1" "$(block='garden beds'; block_start=$(( $(date +%s) - 61 )); fail=0; block_fails=; pj_o=$(GITHUB_ACTIONS=true block_end); printf '%s\n' "$pj_o" | grep -c '^::warning title=A slow test block::"garden beds" took 6[0-9]s, over its limit of 60s$')"
eq "a block far over its limit still passes, warning" "1 1 0" "$(block='garden beds'; block_start=$(( $(date +%s) - 300 )); fail=0; block_fails=; GITHUB_ACTIONS=; pj_o=$(block_end; echo "fail=$fail"); printf '%s\n' "$pj_o" | grep -c '^WARN  the block "garden beds" took 30[0-9]s, over its limit of 60s' | tr '\n' ' '; printf '%s\n' "$pj_o" | grep -c '^fail=0$' | tr '\n' ' '; printf '%s\n' "$pj_o" | grep -c '^FAIL')"
eq "a block within its limit prints its time and passes" "1 0" "$(block='garden beds'; block_start=$(date +%s); fail=0; pj_o=$(block_end; echo "fail=$fail"); printf '%s\n' "$pj_o" | grep -c '^time  garden beds: [01]s (limit 60s)$' | tr '\n' ' '; printf '%s\n' "$pj_o" | grep -c '^FAIL')"
eq "an unknown part is refused" "2" "$(bounded 120 env RUN_PART= sh "$root/tests/run.sh" --part garden >/dev/null 2>&1; echo $?)"
pj_out=$(bounded 120 env RUN_PART= CI_FULL_RUN=yes sh "$root/tests/run.sh" --fail-fast --part nothing-here 2>&1; echo "rc $?")
eq "main's full run still refuses an unknown part" "rc 2" "$(printf '%s\n' "$pj_out" | tail -n 1)"


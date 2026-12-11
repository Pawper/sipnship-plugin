section 'a change to the rules gets a full run and every caller agrees'
# scripts/ci/rules-edit-lib.sh and the callers of full_run_decide (#4001, spec
# 009, "A change is proven once"). A change that turns "!prove-once" on edits
# classes.txt: its own run reads its own copy of the rules and the queue reads
# main's, so it gets a full run of its own, whichever copy is read, and lands
# on it. Every place that decides whether a run is a full one gives it the
# rules and the files, so none says otherwise. Maya's rooftop-garden app.
. "$root/templates/scripts/ci/rules-edit-lib.sh"
re_on=$(printf '%s\n' '!own-run' '!prove-once')

eq "a change that edits the rules is told apart from one that does not" "yes yes no no no" "$(rules_edited 'scripts/ci/classes.txt') $(rules_edited 'packages/web/src/beds.ts
scripts/ci/classes.txt') $(rules_edited 'scripts/ci/classes.txt.bak') $(rules_edited 'plugin/templates/scripts/ci/classes.txt') $(rules_edited '')"
eq "turning the switch on or off runs in full on its own, whichever copy of the rules decided the rest" "yes yes" "$(full_run_with_rules "$(full_run_decide pr-water-beds '' 'ci' "$re_on")" 'state:ready' 'scripts/ci/classes.txt') $(full_run_with_rules "$(full_run_decide pr-water-beds '' 'ci' '')" 'state:ready' 'scripts/ci/classes.txt')"
eq "another change to CI under the switch is still proven in its batch, and a full run stays full" "no yes" "$(full_run_with_rules "$(full_run_decide pr-water-beds '' 'ci' "$re_on")" 'state:ready' '.github/workflows/ci.yml') $(full_run_with_rules yes '' 'docs/beds.md')"
eq "a change held for the builder runs only its rule checks, the rules edit included" "no" "$(full_run_with_rules no 'queue:hold' 'scripts/ci/classes.txt')"

# Every caller: the classify job, the queue's serial landing, the package type-check and the audit all give the
# rules (the fourth word) and the files to the decision, so a change to CI itself is never a full run in one place
# and not in another.
re_bad=""
for re_f in .github/workflows/ci.yml scripts/ci/queue/serial.sh scripts/ci/pkg-typecheck.sh scripts/ci/skipped-parts-audit.sh; do
  re_p="$root/../$re_f"; [ -f "$re_p" ] || continue
  re_n=$(grep -c 'full_run_decide ' "$re_p" || true)
  re_ok=$(grep 'full_run_decide ' "$re_p" | grep -v '^[[:space:]]*#' | grep -c 'full_run_decide .*\("$rules"\|classes.txt\)' || true)
  re_w=$(grep -c 'full_run_with_rules' "$re_p" || true)
  [ "$re_n" = 0 ] || { [ "$re_w" -ge 1 ] && [ "$re_ok" -ge 1 ]; } || re_bad="$re_bad $re_f"
done
eq "every caller of the full-run decision gives it the rules and the files of the change" "" "$re_bad"
eq "the shipped copies of the callers carry the same" "1 1 1" "$(grep -c 'full_run_with_rules' "$root/templates/.github/workflows/ci.yml") $(grep -c 'full_run_with_rules' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'full_run_with_rules' "$root/templates/scripts/ci/skipped-parts-audit.sh")"

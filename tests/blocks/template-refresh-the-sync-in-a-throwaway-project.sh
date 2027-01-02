section 'template refresh, the sync in a throwaway project'
# Slow, and kept (#5632): the project is a throwaway, and no other job runs the sync end to end.
. "$root/tests/sync-sandbox-lib.sh"
# A filled workflow the project edited is not kept whole: a template step
# its copy lacks is carried in by name, and its own steps stay.
cs_tpl=$(filled_text "$(cat "$root/templates/.github/workflows/ci.yml")" '[self-hosted, windows]' bash)
cs_p=$(cat "$fixtures_sync/ci-lacks-steps.yml")
eq "the steps a job lacks are named" "yes" "$(missing_steps "$cs_tpl" "$cs_p" | grep -qxF "$(printf 'checks\tFail when a screen changes and its mock does not')" && echo yes || echo no)"
eq "a job the project lacks is not a step it lacks" "0" "$(missing_steps "$cs_tpl" "$cs_p" | grep -c '^app	')"
eq "a step the project has is not missing" "0" "$(missing_steps "$cs_tpl" "$cs_p" | grep -c 'Classify the change')"
cs_out=$(carry_steps "$cs_tpl" "$cs_p")
eq "after carrying, the job lacks nothing" "" "$(missing_steps "$cs_tpl" "$cs_out" | grep '^checks	')"
eq "its own step and its runner are kept" "1 2" "$(printf '%s\n' "$cs_out" | grep -c 'name: Our own lint') $(printf '%s\n' "$cs_out" | grep -c 'runs-on: \[self-hosted, windows\]')"
eq "a carried step lands after the one before it in the template" "Classify the change|Run the quick checks side by side" "$(printf '%s\n' "$cs_out" | sed -n 's/^      [ -]*name: //p' | sed -n '1,2p' | tr '\n' '|' | sed 's/|$//')"
eq "the next job is untouched" "Report once for every job" "$(printf '%s\n' "$cs_out" | awk '/^  ci-passed:/{f=1} f && /name:/{sub(/.*name: /,""); print; exit}')"
eq "carrying into a complete copy changes nothing" "same" "$([ "$(carry_steps "$cs_tpl" "$cs_tpl")" = "$cs_tpl" ] && echo same || echo differs)"
ss_d=$(ss_new)
cp "$fixtures_sync/ci-lacks-steps.yml" "$ss_d/.github/workflows/ci.yml"
mkdir -p "$ss_d/scripts/ci"
for gf in pr-text.sh check-log.sh mock-check.sh; do cp "$root/templates/scripts/ci/$gf" "$ss_d/scripts/ci/$gf"; done
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_dry=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" 2>&1)
eq "the dry run names the step ci.yml lacks" "1" "$(printf '%s\n' "$ss_dry" | grep -c 'step:     .github/workflows/ci.yml job checks lacks the template.s step "Fail when a screen changes and its mock does not"')"
(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit >/dev/null 2>&1)
eq "and --apply carries it into ci.yml, keeping its own step" "1 1" "$(grep -c 'Fail when a screen changes and its mock does not' "$ss_d/.github/workflows/ci.yml") $(grep -c 'Our own lint' "$ss_d/.github/workflows/ci.yml")"

# A workflow's machines: the summary says each one it moved, and a project's own line keeps it where it is (Maya's roof).
eq "a line in the declined-steps file names a workflow's own machines" "ubuntu-latest [self-hosted, windows]" "$(d=$(mktemp -d); mkdir -p "$d/.claude"; printf 'Pick the beds\nruns-on audit.yml ubuntu-latest\n' > "$d/.claude/declined-steps.txt"; cd "$d" && echo "$(workflow_runs_on .github/workflows/audit.yml '[self-hosted, windows]') $(workflow_runs_on .github/workflows/board-sync.yml '[self-hosted, windows]')"; rm -rf "$d")"
eq "a workflow whose machines changed is said in plain words, one that stayed is not" "1 0" "$(runner_moved ubuntu-latest '[self-hosted, windows]' .github/workflows/audit.yml | grep -c 'audit.yml ran on ubuntu-latest and now runs on \[self-hosted, windows\]') $(runner_moved ubuntu-latest ubuntu-latest .github/workflows/audit.yml | wc -l | tr -d ' ')"
ss_d=$(ss_new)
mkdir -p "$ss_d/.claude"
printf 'jobs:\n  checks:\n    runs-on: [self-hosted, windows]\n    defaults:\n      run:\n        shell: bash\n' > "$ss_d/.github/workflows/ci.yml"
printf 'runs-on audit.yml ubuntu-latest\n' > "$ss_d/.claude/declined-steps.txt"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_out=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit --only audit,core,board 2>&1)
eq "a kept choice is written as the project recorded it, and the other workflows follow ci.yml" "1 0" "$(grep -c 'runs-on: ubuntu-latest' "$ss_d/.github/workflows/audit.yml" 2>/dev/null) $(grep -c 'runs-on: ubuntu-latest' "$ss_d/.github/workflows/board-sync.yml" 2>/dev/null)"
rm -rf "$ss_d"

# A template step whose body is only a placeholder is not carried into a
# copy that replaced it with its own steps; the report says so.
pl_p=$(cat "$fixtures_sync/ci-replaced-placeholder.yml")
eq "a placeholder step is named, marked as one" "full	Run everything	placeholder" "$(missing_steps "$cs_tpl" "$pl_p" | grep 'Run everything')"
eq "a placeholder step is not carried" "0" "$(carry_steps "$cs_tpl" "$pl_p" | grep -c 'Run everything')"
eq "the copy's own steps stay when a placeholder is skipped" "same" "$([ "$(carry_steps "$cs_tpl" "$pl_p")" = "$pl_p" ] && echo same || echo differs)"
ss_d=$(ss_new)
cp "$fixtures_sync/ci-replaced-placeholder.yml" "$ss_d/.github/workflows/ci.yml"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_dry=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" 2>&1)
eq "the dry run says the placeholder is not carried" "1" "$(printf '%s\n' "$ss_dry" | grep -c 'step:     .github/workflows/ci.yml job full lacks the template.s step "Run everything"; placeholder, not carried')"
(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit >/dev/null 2>&1)
eq "and --apply leaves it out of ci.yml" "0" "$(grep -c 'Run everything\|replace with' "$ss_d/.github/workflows/ci.yml")"

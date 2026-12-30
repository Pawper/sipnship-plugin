section 'template refresh, the sync in a throwaway project'
# Slow, and kept (#5632): the project is a throwaway, and no other job runs the sync end to end.
. "$root/scripts/sync/sync-lib.sh"; . "$root/scripts/sync/sync-steps-lib.sh"; . "$root/scripts/sync/sync-runs-on.sh"
. "$root/scripts/sync/known-lib.sh"
fixtures_sync="$root/tests/fixtures/sync"
ss_new() {
  ss_d=$(mktemp -d)
  git -C "$ss_d" init -q -b main
  git -C "$ss_d" config user.email t@example.com; git -C "$ss_d" config user.name t
  mkdir -p "$ss_d/scripts" "$ss_d/.github/workflows"
  cp "$root/templates/scripts/board-lib.sh" "$ss_d/scripts/board-lib.sh"
  echo "$ss_d"
}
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
# A step is carried only where its job has what it needs; one that would fail
# there is said with what is missing, and provides no id to a later one.
hs_t='jobs:
  checks:
    permissions:
      actions: write
    env:
      BASE: x
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - id: pick
        name: Pick the beds
        run: sh scripts/beds.sh "$BASE"
      - name: Water the picked beds
        if: needs.plan.outputs.beds != '"''"'
        run: echo ${{ steps.pick.outputs.bed }}
      - name: Stop the hose
        run: sh scripts/ci/failure-report.sh cancel'
hs_p='jobs:
  checks:
    steps:
      - name: Our own lint
        run: echo ours'
hs_d=$(mktemp -d)
hs_out=$(cd "$hs_d" && held_steps "$hs_t" "$hs_p")
eq "a step running a script lacks the script, a checkout and its env" "1" "$(printf '%s\n' "$hs_out" | grep -c 'Pick the beds.*the script scripts/beds.sh; an actions/checkout step; "BASE" under env')"
eq "one reading another job and an uncarried step's id lacks both" "1" "$(printf '%s\n' "$hs_out" | grep -c 'Water the picked beds.*a job called plan; a step with id pick')"
eq "one that cancels the run lacks the grant" "1" "$(printf '%s\n' "$hs_out" | grep -c 'Stop the hose.*"actions: write" under permissions')"
hs_ok='permissions:
  actions: write
jobs:
  plan:
    outputs:
      beds: x
  checks:
    needs: [plan]
    env:
      BASE: x
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 2'
mkdir -p "$hs_d/scripts/ci"; : > "$hs_d/scripts/beds.sh"
eq "a job that has it all holds nothing back, a script being written counted" "" "$(cd "$hs_d" && held_steps "$hs_t" "$hs_ok" scripts/ci/failure-report.sh)"
eq "a declined step is not asked, and gives no id to the next" "1" "$(cd "$hs_d" && held_steps "$hs_t" "$hs_ok" scripts/ci/failure-report.sh 'Pick the beds' | grep -c 'Water the picked beds.*a step with id pick')"
eq "a skipped step is not carried, and the one after it still is" "0 1" "$(o=$(carry_steps "$hs_t" "$hs_p" "$(printf 'checks\tPick the beds')"); echo "$(printf '%s\n' "$o" | grep -c 'name: Pick the beds') $(printf '%s\n' "$o" | grep -c 'name: Water the picked beds')")"
eq "a step under one name with another body is named as kept" "$(printf 'checks\tPick the beds')" "$(kept_bodies "$hs_t" 'jobs:
  checks:
    steps:
      - name: Pick the beds
        run: echo mine')"
eq "and the same body, comments aside, is not" "" "$(kept_bodies "$hs_t" "$(printf '%s\n' "$hs_t" | sed 's/^      - name: Stop the hose/      # a note\n&/')")"
rm -rf "$hs_d"

# The report for a project's own files: a declined step stays declined, the
# kept body and the unnamed step are said, and a retired file is named for the
# delete check. The setup step matches a manual of the project's own.
ss_d=$(ss_new)
mkdir -p "$ss_d/.claude" "$ss_d/scripts/ci"
cp "$fixtures_sync/ci-lacks-steps.yml" "$ss_d/.github/workflows/ci.yml"
printf '      - name: Fail when a setup file changed without docs/setup.md\n        run: echo ours\n' > "$ss_d/step"
sed -i "/name: Our own lint/{
h
r $ss_d/step
}" "$ss_d/.github/workflows/ci.yml"
rm -f "$ss_d/step"
printf 'manual docs/setup.md\n' > "$ss_d/scripts/ci/setup-paths.txt"
printf 'Fail when a screen changes and its mock does not\n' > "$ss_d/.claude/declined-steps.txt"
for gf in step-names-check.sh delete-check.sh; do cp "$root/templates/scripts/ci/$gf" "$ss_d/scripts/ci/$gf"; done
cp "$fixtures_sync/runner-watch-retired.yml" "$ss_d/.github/workflows/runner-watch.yml"
printf 'on: push\njobs:\n  water:\n    runs-on: [self-hosted, windows]\n    steps:\n      - run: echo beds\n' > "$ss_d/.github/workflows/water.yml"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_dry=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" 2>&1)
eq "a declined step is not offered" "0 1" "$(printf '%s\n' "$ss_dry" | grep -c 'template.s step "Fail when a screen changes and its mock does not"') $(printf '%s\n' "$ss_dry" | grep -c '1 template step(s) declined')"
eq "the setup step under the project's own manual counts as there" "0" "$(printf '%s\n' "$ss_dry" | grep -c 'lacks the template.s step "Fail when a setup file changed')"
eq "a step that would fail there is not carried, and says what it needs" "1" "$(printf '%s\n' "$ss_dry" | grep -c 'step "Report once for every job"\|step "Fail when a text file has CRLF endings"; not carried.*line-endings.sh')"
eq "the project's unnamed script step is warned of" "1" "$(printf '%s\n' "$ss_dry" | grep -c 'warning:  .github/workflows/water.yml:6:')"
eq "a retired file comes with the line the delete check asks for" "1" "$(printf '%s\n' "$ss_dry" | grep -c 'Deletes: .github/workflows/runner-watch.yml')"
eq "the queue's start of CI is said only where the queue is" "0" "$(printf '%s\n' "$ss_dry" | grep -c 'no workflow_dispatch trigger')"
(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit >/dev/null 2>&1)
eq "and --apply carries neither the declined step nor the renamed one" "0 1" "$(grep -c 'its mock does not' "$ss_d/.github/workflows/ci.yml") $(grep -c 'name: Fail when a setup file changed' "$ss_d/.github/workflows/ci.yml")"
rm -rf "$ss_d"

# The rules step comes with its page.
ss_d=$(ss_new)
mkdir -p "$ss_d/.claude" "$ss_d/scripts/ci"
printf 'jobs:\n  checks:\n    runs-on: [self-hosted, windows]\n    steps:\n      - uses: actions/checkout@v4\n      - name: Fail when the table of what enforces each rule is stale\n        run: sh scripts/rules.sh check\n' > "$ss_d/.github/workflows/ci.yml"
cp "$root/templates/scripts/rules.sh" "$ss_d/scripts/rules.sh"; cp "$root/templates/.claude/rules.txt" "$ss_d/.claude/rules.txt"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit >/dev/null 2>&1)
eq "--apply builds and stages the rules page, and the check passes" "A 0" "$(git -C "$ss_d" status --porcelain -- docs/enforcement.md | cut -c1) $(cd "$ss_d" && sh scripts/rules.sh check >/dev/null 2>&1; echo $?)"
rm -rf "$ss_d"

# A filled workflow must read back as a released version, whatever the
# project's runner and shell: the fill leaves comments alone, the
# templates hold no literal line a fill could produce, and a workflow an
# earlier sync filled with its comments still matches.
km_known=$(cat "$root/templates/KNOWN.txt")
km_bad=""
for km_wf in audit board-sync state-label deploy queue-drain runner-watch runner-check; do
  [ -f "$root/templates/.github/workflows/$km_wf.yml" ] || continue
  for km_sh in bash "'C:\\PROGRA~1\\Git\\bin\\bash.exe --noprofile --norc -eo pipefail {0}'"; do
    km_t=$(filled_text "$(cat "$root/templates/.github/workflows/$km_wf.yml")" "[self-hosted, windows]" "$km_sh")
    [ "$(known_match "$km_known" ".github/workflows/$km_wf.yml" "$km_t" "[self-hosted, windows]" "$km_sh")" = yes ] || km_bad="$km_bad $km_wf($km_sh)"
  done
done
eq "every filled workflow reads back as the plugin's, with a bash or a Windows shell" "" "$km_bad"
eq "a comment that names the placeholders is not filled" "# RUNS_ON and RUN_SHELL here
    runs-on: [self-hosted]
    shell: bash" "$(filled_text "$(printf '# RUNS_ON and RUN_SHELL here\n    runs-on: RUNS_ON\n    shell: RUN_SHELL')" '[self-hosted]' bash)"
km_old=$(fill_placeholder "$(fill_placeholder "$(cat "$root/templates/.github/workflows/audit.yml")" RUNS_ON '[self-hosted, windows]')" RUN_SHELL bash)
eq "a workflow an earlier sync filled, comments included, still matches" "yes" "$(known_match "$km_known" .github/workflows/audit.yml "$km_old" '[self-hosted, windows]' bash)"
km_host=$(filled_text "$(cat "$root/templates/.github/workflows/audit.yml")" ubuntu-latest bash)
eq "a workflow filled for a hosted runner is the plugin's in a project that moved to its own" "yes no" "$(known_match "$km_known" .github/workflows/audit.yml "$km_host" '[self-hosted, windows]' bash) $(known_match "$km_known" .github/workflows/audit.yml "$(filled_text "$(cat "$root/templates/.github/workflows/audit.yml")" '[self-hosted, garden]' bash)" '[self-hosted, windows]' bash)"
eq "but a changed one does not" "no" "$(known_match "$km_known" .github/workflows/audit.yml "$(printf '%s\n      - run: echo mine\n' "$km_old")" '[self-hosted, windows]' bash)"
# On the guard path Deploy has nothing to do, and its scheduled plan still
# starts on a hosted machine: deploy.yml is neither offered nor kept.
eq "the deploy path is read from deploy.json" "guard" "$(deploy_path_of '{ "path": "guard", "appRoot": "." }')"
ss_d=$(ss_new)
printf 'jobs:\n  checks:\n    runs-on: [self-hosted, windows]\n    defaults:\n      run:\n        shell: bash\n' > "$ss_d/.github/workflows/ci.yml"
mkdir -p "$ss_d/.claude" "$ss_d/scripts/ci"
printf '{\n  "path": "guard",\n  "appRoot": ".",\n  "intervalMinutes": 0\n}\n' > "$ss_d/.claude/deploy.json"
for gf in deploy-lib.sh deploy-health.sh deploy-gate.sh lib.sh; do cp "$root/templates/scripts/ci/$gf" "$ss_d/scripts/ci/$gf"; done
filled_text "$(cat "$root/templates/.github/workflows/deploy.yml")" "[self-hosted, windows]" bash > "$ss_d/.github/workflows/deploy.yml"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_dry=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" 2>&1)
eq "a guard-path project's plugin deploy.yml is said to go, once" "1 0" "$(printf '%s\n' "$ss_dry" | grep -c 'deploy:   .github/workflows/deploy.yml goes') $(printf '%s\n' "$ss_dry" | grep -c 'missing:  .github/workflows/deploy.yml\|differs:  .github/workflows/deploy.yml')"
ss_out=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1)
eq "and --apply removes it, staged" "1 no D" "$(printf '%s\n' "$ss_out" | grep -c 'removed:  .github/workflows/deploy.yml') $([ -f "$ss_d/.github/workflows/deploy.yml" ] && echo yes || echo no) $(git -C "$ss_d" status --porcelain -- .github/workflows/deploy.yml | cut -c1-1)"
git -C "$ss_d" reset -q --hard; git -C "$ss_d" checkout -q main
git -C "$ss_d" rm -q .github/workflows/deploy.yml; git -C "$ss_d" commit -q -m "no deploy workflow"
ss_dry=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --only deploy 2>&1)
eq "a guard-path project is not offered deploy.yml" "1 0" "$(printf '%s\n' "$ss_dry" | grep -c 'deploy:   .github/workflows/deploy.yml is not offered') $(printf '%s\n' "$ss_dry" | grep -c 'missing:  .github/workflows/deploy.yml')"
eq "a placeholder inside a longer name is left alone" "vars.DEPLOY_RUNS_ON and [self-hosted]" "$(fill_placeholder 'vars.DEPLOY_RUNS_ON and RUNS_ON' RUNS_ON '[self-hosted]')"
eq "an ampersand in the value is literal" "runs-on: a & b" "$(fill_placeholder 'runs-on: RUNS_ON' RUNS_ON 'a & b')"
eq "every occurrence on a line is filled" "x [self-hosted] y [self-hosted]" "$(fill_placeholder 'x RUNS_ON y RUNS_ON' RUNS_ON '[self-hosted]')"
eq "lines without the name are untouched" "a
b" "$(fill_placeholder 'a
b' RUNS_ON z)"
eq "a backspace byte is a control byte" "yes" "$(control_bytes "$(printf 'shell: C:\bin')")"
eq "tabs and newlines are not" "no" "$(control_bytes "$(printf 'a\tb\nc')")"
eq "a Windows checkout is the same text" "yes" "$(same_text "$(printf 'a\r\nb\r\n')" "$(printf 'a\nb')")"
eq "a changed line is not" "no" "$(same_text 'a
b' 'a
c')"
tplyml='name: CI
on: [push]
jobs:
  classify:
    runs-on: x
  numbering-check:
    runs-on: x
  ci-passed:
    name: CI passed
    needs: [classify]'
projyml='name: CI
jobs:
  classify:
    runs-on: x
  ci-passed:
    runs-on: x
env:
  numbering-check: not a job'
eq "jobs a workflow defines" "classify
numbering-check
ci-passed" "$(workflow_jobs "$tplyml")"
eq "jobs the project's ci.yml lacks" "numbering-check" "$(missing_jobs "$tplyml" "$projyml")"
eq "a default belongs to the feature it sits under" "core:.claude/numbering.txt design:design/tokens.json" "$(printf 'core:%s design:%s' "$(default_paths "$(printf 'scripts/ci/lib.sh\ndefault .claude/numbering.txt\nfeature design\nscripts/design/design-lib.sh\ndefault design/tokens.json')" core)" "$(default_paths "$(printf 'scripts/ci/lib.sh\ndefault .claude/numbering.txt\nfeature design\nscripts/design/design-lib.sh\ndefault design/tokens.json')" design)")"
eq "every default without a feature" "2" "$(default_paths "$(printf 'default a\nfeature d\ndefault b')" | wc -l | tr -d ' ')"
eq "lines the project's file lacks, comments ignored" "tasks.md merge=union" "$(missing_lines '# comment
* text=auto eol=lf
tasks.md merge=union' '* text=auto eol=lf')"

eq "a ci.yml with one job per rule is reported" "classify
line-endings
status-page" "$(split_checks "$(printf 'jobs:\n  classify:\n    x: 1\n  line-endings:\n    x: 1\n  status-page:\n    x: 1\n  app:\n    x: 1\n')")"
eq "a ci.yml with one checks job is not" "" "$(split_checks "$(printf 'jobs:\n  checks:\n    x: 1\n  app:\n    x: 1\n')")"
eq "the template itself is not" "" "$(split_checks "$(cat "$root/templates/.github/workflows/ci.yml")")"
eq "sync points a split ci.yml, and one without pull-requests: read, at the migration page" "2" "$(grep -c 'plugin/CI-MIGRATION.md' "$root/scripts/sync/sync-templates.sh")"
eq "the migration page ships with the plugin" "yes" "$([ -f "$root/CI-MIGRATION.md" ] && echo yes || echo no)"

# What a sync report keeps for the brief's "setup is current" item (#2703):
# older splits from edited when the known list judged the files, and the
# item reads "beyond the list" rather than a guessed count when the
# installed plugin has no known-hash list to judge by at all. Missing, left
# out and kept-as-a-family ride beside them (#2767).
. "$root/scripts/sync/sync-shipped.sh"
ks_d=$(mktemp -d)
git -C "$ks_d" init -q -b main; git -C "$ks_d" config user.email t@example.com; git -C "$ks_d" config user.name t; git -C "$ks_d" commit -q --allow-empty -m start
ks_head=$(git -C "$ks_d" rev-parse HEAD)
ks_json() { (cd "$ks_d" && only="" && apply=no && changed="a.sh b.sh" && edited="b.sh" && missing="c.sh" && known="$1" && left_out="$2" && kept_all="$3" && version=9.9.9 && keep_shipped && cat .git/sipnship-shipped.json); }
eq "older (one changed, one missing) splits from edited, with the head and version" "{\"head\":\"$ks_head\",\"version\":\"9.9.9\",\"older\":2,\"edited\":1,\"missing\":1,\"leftOut\":0,\"keptFamily\":0}" "$(ks_json 'a.sh deadbeef')"
eq "left out and kept as a family ride beside the rest" "{\"head\":\"$ks_head\",\"version\":\"9.9.9\",\"older\":2,\"edited\":1,\"missing\":1,\"leftOut\":2,\"keptFamily\":3}" "$(ks_json 'a.sh deadbeef' "$(printf 'x.yml\ty\ty\ny.yml\ty\ty\n')" 'q.sh r.sh s.sh')"
mkdir -p "$ks_d/scripts/ci"; printf '# comment\na.sh | kept different on purpose, the plugin has no copy for this project | none\nb.sh |  | none\n' > "$ks_d/scripts/ci/template-exceptions.txt"
eq "a file kept different on purpose with a written reason is counted apart, never as older or edited (#3623)" "{\"head\":\"$ks_head\",\"version\":\"9.9.9\",\"older\":1,\"edited\":1,\"missing\":1,\"leftOut\":0,\"keptFamily\":0,\"keptOnPurpose\":1}" "$(ks_json 'a.sh deadbeef')"
rm -rf "$ks_d/scripts"
eq "no known list on this machine: beyond the list, not a guessed count" "{\"head\":\"$ks_head\",\"version\":\"9.9.9\",\"older\":0,\"edited\":0,\"beyondList\":true}" "$(ks_json '')"
rm -rf "$ks_d"


# The release a sync left (#6716): a tracked line the project's queue can read to see that a newer one is out.
# A stand-in plugin of one owned script, so each sync here takes seconds.
rr_q=$(mktemp -d)
cp -R "$root/scripts" "$root/.claude-plugin" "$rr_q/"
mkdir -p "$rr_q/templates/scripts"
cp "$root/templates/.gitattributes" "$root/templates/.gitignore" "$rr_q/templates/"
cp "$root/templates/scripts/board-lib.sh" "$rr_q/templates/scripts/"
printf 'feature board\nscripts/board-lib.sh\n' > "$rr_q/templates/OWNED.txt"
rr_v=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$root/.claude-plugin/plugin.json" | head -n 1)
rr_sync() { (cd "$ss_d" && sh "$rr_q/scripts/sync/sync-templates.sh" "$@" 2>&1); }
ss_d=$(ss_new)
printf '.claude/\n' > "$ss_d/.gitignore"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_dry=$(rr_sync)
eq "the dry run says the release would be recorded, and records nothing" "1 no" "$(printf '%s\n' "$ss_dry" | grep -c "release:  .*$rr_v") $([ -f "$ss_d/.claude/sipnship-release.txt" ] && echo yes || echo no)"
rr_sync --apply --only board >/dev/null
eq "a sync of some features only leaves the recorded release alone" "no" "$([ -f "$ss_d/.claude/sipnship-release.txt" ] && echo yes || echo no)"
rr_sync --apply >/dev/null
eq "--apply commits the release it left, where the project ignores that folder too" "$rr_v" "$(git -C "$ss_d" show HEAD:.claude/sipnship-release.txt 2>/dev/null)"
ss_out=$(rr_sync --apply)
eq "once current and recorded there is nothing to write" "0 1" "$(printf '%s\n' "$ss_out" | grep -c 'release:') $(printf '%s\n' "$ss_out" | grep -c 'Everything the plugin owns is current')"
printf '0.0.1\r\n' > "$ss_d/.claude/sipnship-release.txt"; git -C "$ss_d" commit -q -a -m older
ss_head=$(git -C "$ss_d" rev-parse HEAD)
rr_sync --apply >/dev/null
eq "a newer release that changes no file here still moves the record, and nothing else" "$rr_v .claude/sipnship-release.txt" "$(git -C "$ss_d" show HEAD:.claude/sipnship-release.txt 2>/dev/null) $(git -C "$ss_d" diff --name-only "$ss_head" HEAD | tr '\n' ' ' | sed 's/ $//')"
rm -rf "$ss_d" "$rr_q"

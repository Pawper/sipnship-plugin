section 'template refresh'
# Slow, and kept (#5632): every repository here is a throwaway, and no other job proves a sync keeps an edited file.
. "$root/scripts/sync/sync-lib.sh"
. "$root/scripts/sync/known-lib.sh"
. "$root/scripts/sync/sync-deps.sh"
# The block makes its own sandbox, alone or in a part (#6171): a project with none of the plugin's sources, and a guard
# that refuses to run the healing step (which pushes) anywhere outside the suite's own temporary folder.
gp=$(mktemp -d)
sandboxed() {
  sb_here=$(pwd -P); sb_tmp=$(cd "${SUITE_TMP_ROOT:-${TMPDIR:-/tmp}}" && pwd -P)
  case "$sb_here" in "$sb_tmp"/*) "$@" ;; *) echo "refused: not in the test sandbox ($sb_here)" >&2; return 97 ;; esac
}
owned='# comment
scripts/ci/merge-queue.sh
.github/workflows/audit.yml
default scripts/ci/task-files.txt'
eq "plugin-owned paths" "scripts/ci/merge-queue.sh
.github/workflows/audit.yml" "$(owned_paths "$owned")"
eq "config with defaults" "scripts/ci/task-files.txt" "$(default_paths "$owned")"
eq "secrets and variables a workflow reads" "secrets PROJECT_TOKEN, QUEUE_TOKEN; variables BOARD_NUMBER" "$(workflow_needs 'token: ${{ secrets.QUEUE_TOKEN }}
env: ${{ secrets.PROJECT_TOKEN }} ${{ vars.BOARD_NUMBER }} ${{ secrets.QUEUE_TOKEN }}')"
eq "a workflow that reads none says nothing" "" "$(workflow_needs 'run: echo hi')"
eq "runs-on from a project workflow" "[self-hosted, windows]" "$(ci_runs_on 'jobs:
  a:
    runs-on: [self-hosted, windows]
  b:
    runs-on: ubuntu-latest')"
eq "a RUNS_ON placeholder is not a value" "" "$(ci_runs_on '    runs-on: RUNS_ON')"
# A project's own workflows never keep a placeholder: a job left at
# runs-on: RUNS_ON is never picked up by any runner (main's gate sat
# queued all night once).
if [ -d "$root/../.github/workflows" ]; then
  eq "this repository's workflows carry no unfilled RUNS_ON or RUN_SHELL" "" "$(grep -nE '^[[:space:]]*(runs-on|shell): (RUNS_ON|RUN_SHELL)[[:space:]]*$' "$root"/../.github/workflows/*.yml 2>/dev/null)"
fi
eq "an expression is never copied as a runner" "[self-hosted, windows]" "$(ci_runs_on '    runs-on: ${{ fromJSON(needs.plan.outputs.runner) }}
    runs-on: [self-hosted, windows]')"
owned_txt='feature core
scripts/ci/lib.sh
feature board
scripts/state.sh
scripts/board.sh
feature deploy
scripts/deploy-setup.sh
default scripts/ci/classes.txt'
feats=$(owned_features "$owned_txt")
eq "owned paths skip feature lines" "scripts/ci/lib.sh
scripts/state.sh
scripts/board.sh
scripts/deploy-setup.sh" "$(owned_paths "$owned_txt")"
eq "a path's feature" "board" "$(feature_of "$feats" scripts/board.sh)"
eq "a feature is not used for one stray file, only its anchor" "core" "$(adopted_features "$feats" 'scripts/ci/lib.sh
scripts/board.sh')"
eq "features a project uses: their anchors are here" "core deploy" "$(adopted_features "$feats" 'scripts/ci/lib.sh
scripts/deploy-setup.sh')"
eq "a project with its own board tools has none of the plugin's: not used" "core" "$(adopted_features "$feats" 'scripts/ci/lib.sh
scripts/board-state.sh')"
eq "the shell from a project workflow, quotes kept" "'C:\\PROGRA~1\\Git\\bin\\bash.exe -eo pipefail {0}'" "$(ci_shell "defaults:
  run:
    shell: 'C:\\PROGRA~1\\Git\\bin\\bash.exe -eo pipefail {0}'")"
eq "a RUN_SHELL placeholder is not a value" "" "$(ci_shell '    shell: RUN_SHELL')"
eq "a Windows shell path is filled with its backslashes intact" "    shell: 'C:\\PROGRA~1\\Git\\bin\\bash.exe -eo pipefail {0}'" "$(fill_placeholder '    shell: RUN_SHELL' RUN_SHELL "'C:\\PROGRA~1\\Git\\bin\\bash.exe -eo pipefail {0}'")"
eq "a workflow is compared with the project's runner and shell filled" "    runs-on: [self-hosted, windows]
    shell: bash" "$(filled_text "$(printf '    runs-on: RUNS_ON\n    shell: RUN_SHELL')" '[self-hosted, windows]' bash)"
eq "an empty value leaves its placeholder" "    runs-on: RUNS_ON" "$(filled_text '    runs-on: RUNS_ON' '' '')"
for hk in state-label board-sync audit; do
  eq "$hk runs where the project's CI runs" "0" "$(grep -v '^#' "$root/templates/.github/workflows/$hk.yml" | grep -c 'ubuntu-latest')"
done
eq "Deploy's plan and Vercel deploy follow ci.yml's runner and shell" "0" "$(grep -c 'DEPLOY_JOBS_ON ||' "$root/templates/.github/workflows/deploy.yml")"
eq "no bare bash where Deploy follows ci.yml" "0" "$(awk '/^  deploy:$/{j=1} /^  build-on-runner:$/{j=0} /^  build-on-vercel:$/{j=1} j && /shell: bash$/{n++} END{print n+0}' "$root/templates/.github/workflows/deploy.yml")"
eq "a Windows QUEUE_RUNS_ON gets Git's bash" "1" "$(sed '/^  rehearse:/,$d' "$root/templates/.github/workflows/queue-drain.yml" | grep -c 'PROGRA~1\\Git\\bin\\bash.exe')"
eq "the bootstrap writes QUEUE_RUNS_ON as one plain label, never a list written as text (#2778)" "1 1" "$(grep -c 'one plain label of the project.s runners' "$root/skills/project-bootstrap/SKILL.md") $(grep -c 'never a list written as text' "$root/skills/project-bootstrap/SKILL.md")"
eq "both drain jobs share one list of steps" "1 1" "$(grep -c 'steps: &drain-steps' "$root/templates/.github/workflows/queue-drain.yml") $(grep -c 'steps: \*drain-steps' "$root/templates/.github/workflows/queue-drain.yml")"
eq "the placeholder check reads whole words" "0" "$(printf 'runs-on: ${{ vars.QUEUE_RUNS_ON }}\n' | grep -cw 'RUNS_ON\|RUN_SHELL')"
eq "only the guarded smoke check stays hosted" "smoke.yml" "$(cd "$root/templates/.github/workflows" && grep -l 'runs-on: ubuntu-latest' *.yml | paste -sd' ' -)"
eq "state-label runs once per issue per burst" "1" "$(grep -c 'group: state-label-\${{ github.event.issue.number }}' "$root/templates/.github/workflows/state-label.yml")"
# A landing starts a deploy: the queue's own start has a backstop, a run when a drain ends, and every step is named so the Queue never shows a script.
unnamed_steps() { awk '/^      - / { if (inst && !named) n++; inst = 1; named = 0 } /^      - name:/ { named = 1 } /^        name:/ { named = 1 } END { if (inst && !named) n++; print n + 0 }' "$1"; }
eq "the plugin's Deploy starts from the queue alone, with no second start when a drain ends, and its steps all have names" "0 0" "$(grep -c 'workflows: \["Queue drain"\]' "$root/templates/.github/workflows/deploy.yml") $(unnamed_steps "$root/templates/.github/workflows/deploy.yml")"
eq "a deploy started by a finished drain is not held back by interval 0" "1" "$(grep -c '"$interval" = 0 \] && \[ "$GITHUB_EVENT_NAME" = schedule' "$root/templates/.github/workflows/deploy.yml")"
dp_yml="$root/templates/.github/workflows/deploy.yml"
eq "a scheduled Deploy with no key ends quietly, and a run by hand or a landing's start still fails" "3 1" "$(grep -c '^ *lacking$' "$dp_yml") $(grep -c 'if \[ "$GITHUB_EVENT_NAME" = schedule \]; then echo "Deploys wait for their key' "$dp_yml")"
eq "the deploy's two jobs that follow ci.yml ask for any of the project's own machines (#6905)" "2" "$(grep -c "runs-on: .*'self-hosted') && fromJSON('\[\"self-hosted\"\]')" "$dp_yml")"
eq "each puts Git's bash on the path first, and neither takes a shell only one kind of machine has" "2 0" "$(grep -c "name: Put Git's bash on the path" "$dp_yml") $(grep -c 'shell: RUN_SHELL' "$dp_yml")"
eq "a scheduled deploy with interval 0 does nothing" "1" "$(grep -c 'intervalMinutes is 0' "$root/templates/.github/workflows/deploy.yml")"
# --- The sync judges a file by its content against every released version.
eq "unfill puts a project's runner back to its placeholder" "    runs-on: RUNS_ON
    shell: RUN_SHELL" "$(unfill_text "$(printf '    runs-on: [self-hosted, windows]\n    shell: bash')" '[self-hosted, windows]' bash)"
eq "unfill leaves another runner alone" "    runs-on: ubuntu-latest" "$(unfill_text '    runs-on: ubuntu-latest' '[self-hosted, windows]' bash)"
eq "a workflow's scripts are found" "scripts/ci/lib.sh
scripts/board-sync.sh" "$(sourced_scripts "$(printf '        run: |\n          . scripts/ci/lib.sh\n          sh scripts/board-sync.sh 8 me\n')")"
eq "a script tested for first is optional" "" "$(sourced_scripts "$(printf '          if [ -f scripts/ci/batch-lib.sh ]; then\n            . scripts/ci/batch-lib.sh\n          fi\n')")"
km_known="$(printf 'a/x.yml %s\n' "$(norm_hash "$(printf '    runs-on: RUNS_ON')")")"
eq "a filled workflow matches its released version" "yes" "$(known_match "$km_known" a/x.yml '    runs-on: [self-hosted]' '[self-hosted]' '')"
eq "a project's own file matches none" "no" "$(known_match "$km_known" a/x.yml '    runs-on: [mine]' '[self-hosted]' '')"
km_missing=$(known_missing "$root/templates")
eq "every current template is in KNOWN.txt (run scripts/sync/known-hashes.sh before a release)" "" "$(known_missing_words "$km_missing")"
# A change does not commit KNOWN.txt (#3608): the local checks ask only that it would be made cleanly.
if [ -f "$root/../scripts/ci/known-hashes-check.sh" ]; then
  kc=$(mktemp -d)
  (
    cd "$kc" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p .github/workflows plugin/templates plugin/scripts/sync scripts/ci src
    printf 'on: pull_request\njobs:\n  checks:\n    runs-on: x\n    steps:\n      - name: Fail when the list of known template hashes could not be made for a template change\n        if: github.event_name == '"'"'pull_request'"'"'\n        run: sh scripts/ci/check-log.sh sh scripts/ci/known-hashes-check.sh "$BASE" "${{ github.sha }}"\n' > .github/workflows/ci.yml
    cp "$root/../scripts/ci/known-hashes-check.sh" "$root/../scripts/ci/check-log.sh" "$root"/../scripts/ci/checks-local*.sh "$root/../scripts/ci/classify.sh" "$root/../scripts/ci/lib.sh" "$root/../scripts/ci/classes.txt" scripts/ci/
    cp "$root/scripts/sync/sync-lib.sh" "$root/scripts/sync/known-lib.sh" "$root/scripts/sync/known-hashes.sh" plugin/scripts/sync/
    printf 'water.sh\n' > plugin/templates/OWNED.txt
    printf 'echo water the tomatoes at six\n' > plugin/templates/water.sh
    printf 'export const beds = 1\n' > src/beds.ts
    printf '.scratch/\n' > .gitignore
    sh plugin/scripts/sync/known-hashes.sh --all > plugin/templates/KNOWN.txt
    git add -A && git commit -q -m base
    git checkout -q -b stale && printf 'echo water the tomatoes at seven\n' > plugin/templates/water.sh && git commit -qam seven
    git checkout -q -b broken && printf 'echo no history here >&2; exit 1\n' > plugin/scripts/sync/known-hashes.sh && git commit -qam broken
    git checkout -q main && git checkout -q -b quiet && printf 'export const beds = 2\n' > src/beds.ts && git commit -qam beds
  ) >/dev/null 2>&1
  kc_run() { (cd "$kc" && git checkout -q "$1" && CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh main HEAD 2>&1; echo "rc=$?"); }
  eq "a template changed without its list passes: the queue makes the list when it lands" "rc=0" "$(kc_run stale | tail -n 1)"
  eq "a list that cannot be made fails, saying so" "1 rc=1" "$(kc_run broken | grep -c 'could not be made for this change: no history here') $(kc_run broken | tail -n 1)"
  eq "a change touching no template passes without a word" "Quick checks passed:" "$(kc_run quiet | head -n 1 | cut -c1-20)"
  rm -rf "$kc"
fi

# The queue derives the known-hashes list after a merge that changes a template
kr=$(mktemp -d)
git -C "$kr" init -q -b main
git -C "$kr" config user.email q@example.com; git -C "$kr" config user.name queue; git -C "$kr" config core.autocrlf false
mkdir -p "$kr/plugin/scripts/sync" "$kr/plugin/templates/a"
cp "$root/scripts/sync/known-hashes.sh" "$root/scripts/sync/sync-lib.sh" "$root/scripts/sync/known-lib.sh" "$kr/plugin/scripts/sync/"
printf 'a/x.sh\n' > "$kr/plugin/templates/OWNED.txt"
printf 'one\n' > "$kr/plugin/templates/a/x.sh"
(cd "$kr" && sh plugin/scripts/sync/known-hashes.sh --all) > "$kr/plugin/templates/KNOWN.txt"
printf 'notes\n' > "$kr/README.md"
git -C "$kr" add -A; git -C "$kr" commit -q -m start
git -C "$kr" checkout -q -b one; printf 'one\nfrom one\n' > "$kr/plugin/templates/a/x.sh"; git -C "$kr" commit -q -am one
git -C "$kr" checkout -q main; git -C "$kr" checkout -q -b two; printf 'from two\none\n' > "$kr/plugin/templates/a/x.sh"; git -C "$kr" commit -q -am two
git -C "$kr" checkout -q main; git -C "$kr" checkout -q -b other; printf 'more notes\n' > "$kr/README.md"; git -C "$kr" commit -q -am other
git -C "$kr" checkout -q -b batch main
kr_start=$(git -C "$kr" rev-parse HEAD)
git -C "$kr" merge -q --no-ff --no-edit one; known_refresh "$kr" "$kr_start" >/dev/null; kr_good=$(git -C "$kr" rev-parse HEAD)
git -C "$kr" merge -q --no-ff --no-edit two
kr_out=$(known_refresh "$kr" "$kr_good")
eq "a merge that joins template changes gets a refresh commit" "Refresh the known template hashes" "$(git -C "$kr" log -1 --format=%s)"
eq "the queue says it refreshed" "refreshed the known template hashes (1 template(s) changed in the merge)" "$kr_out"
eq "the refresh is byte-identical to the full rebuild" "same" "$( (cd "$kr" && sh plugin/scripts/sync/known-hashes.sh --all) | cmp -s - "$kr/plugin/templates/KNOWN.txt" && echo same)"
eq "the script without a range or --all refuses" "2" "$( (cd "$kr" && sh plugin/scripts/sync/known-hashes.sh >/dev/null 2>&1); echo $?)"
eq "the joined version is known" "1" "$(grep -c "^a/x.sh $(norm_hash "$(cat "$kr/plugin/templates/a/x.sh")")\$" "$kr/plugin/templates/KNOWN.txt")"
kr_before=$(git -C "$kr" rev-parse HEAD)
git -C "$kr" merge -q --no-ff --no-edit other
kr_merge=$(git -C "$kr" rev-parse HEAD)
eq "a merge that changes no template gets no commit" "$kr_merge " "$(git -C "$kr" rev-parse HEAD) $(known_refresh "$kr" "$kr_before")"
eq "a project without the plugin's sources is left alone" "" "$(known_refresh "$gp" HEAD 2>/dev/null)"
# Two template changes in one range (the rooftop-garden app's watering
# reminder edited twice on one branch, merged at once): both versions are
# known, and the list matches the full rebuild byte for byte.
git -C "$kr" checkout -q -b water batch
printf 'water the tomatoes at six\n' > "$kr/plugin/templates/a/x.sh"; git -C "$kr" commit -q -am "water at six"
printf 'water the tomatoes at seven\n' > "$kr/plugin/templates/a/x.sh"; git -C "$kr" commit -q -am "water at seven"
git -C "$kr" checkout -q batch; kr_before=$(git -C "$kr" rev-parse HEAD)
git -C "$kr" merge -q --no-ff --no-edit water
known_refresh "$kr" "$kr_before" >/dev/null
eq "both versions in the range are known" "2" "$(grep -c -e "^a/x.sh $(norm_hash 'water the tomatoes at six')\$" -e "^a/x.sh $(norm_hash 'water the tomatoes at seven')\$" "$kr/plugin/templates/KNOWN.txt")"
eq "two changes in the range match the full rebuild" "same" "$( (cd "$kr" && sh plugin/scripts/sync/known-hashes.sh --all) | cmp -s - "$kr/plugin/templates/KNOWN.txt" && echo same)"
# Before a change lands alone, the queue adds the version main would hold
# when the list lacks it: a branch and main each changed the watering
# script, and git joins them cleanly. Behind main, it pushes one merge
# commit; current with main, one plain commit; a whole list, nothing.
kh_o=$(mktemp -d); git init -q --bare "$kh_o"; git -C "$kr" remote add origin "$kh_o"
kh_kn() { (cd "$kr" && sh plugin/scripts/sync/known-hashes.sh "$1") > "$kr/.kn" && cp "$kr/.kn" "$kr/plugin/templates/KNOWN.txt" && rm -f "$kr/.kn"; }
kh_noon='water at six\nmulch the beds\ncheck the hoses at noon\n'
git -C "$kr" checkout -q -b kh-main batch; printf "$kh_noon" > "$kr/plugin/templates/a/x.sh"; kh_kn HEAD..HEAD; git -C "$kr" commit -q -am "noon listed"
printf 'water at six\nmulch the beds\ncheck the hoses\n' > "$kr/plugin/templates/a/x.sh"; kh_kn HEAD..HEAD; git -C "$kr" commit -q -am three
git -C "$kr" checkout -q -b kh-mine; sed -i 's/six/seven/' "$kr/plugin/templates/a/x.sh"; kh_kn kh-main..HEAD; git -C "$kr" commit -q -am seven
git -C "$kr" checkout -q kh-main; printf "$kh_noon" > "$kr/plugin/templates/a/x.sh"; git -C "$kr" commit -q -am noon
git -C "$kr" push -q origin kh-mine kh-main
kh_joined=$(norm_hash "$(printf 'water at seven\nmulch the beds\ncheck the hoses at noon')")
kh_out=$(cd "$kr" && sandboxed known_heal kh-mine kh-main kh-mine)
eq "behind main, the queue says it added the joined version" "1" "$(printf '%s\n' "$kh_out" | grep -c 'lacked the version main would hold of a/x.sh; the queue added it on the branch')"
eq "and pushed a merge with main whose list holds it" "2 1" "$(git -C "$kh_o" rev-list --parents -n 1 kh-mine | wc -w | awk '{ print $1 - 1 }') $(git -C "$kh_o" show kh-mine:plugin/templates/KNOWN.txt | grep -c "^a/x.sh $kh_joined\$")"
eq "with the merged file, never a hand-made one" "$kh_joined" "$(norm_hash "$(git -C "$kh_o" show kh-mine:plugin/templates/a/x.sh)")"
git -C "$kr" checkout -q -b kh-cur kh-mine; git -C "$kr" merge -q --no-edit kh-main; git -C "$kr" push -q origin kh-cur
kh_out=$(cd "$kr" && sandboxed known_heal kh-cur kh-main kh-cur)
eq "current with main, one plain commit on the branch" "1 1" "$(git -C "$kh_o" rev-list --parents -n 1 kh-cur | wc -w | awk '{ print $1 - 1 }') $(git -C "$kh_o" show kh-cur:plugin/templates/KNOWN.txt | grep -c "^a/x.sh $kh_joined\$")"
eq "a list that is whole is left alone, quietly" "" "$(cd "$kr" && git fetch -q origin kh-cur && sandboxed known_heal FETCH_HEAD kh-main kh-cur)"
eq "the healing step refuses to run in the real checkout, so no push can reach its remote" "97" "$( (cd "$root" && sandboxed known_heal HEAD HEAD x) >/dev/null 2>&1; echo $?)"
eq "the sandbox's only remote is its own bare repository" "$(cd "$kh_o" && pwd -P)" "$(cd "$(git -C "$kr" remote get-url origin)" && pwd -P)"
eq "a checkout with no list is left alone" "" "$(cd "$gp" 2>/dev/null && sandboxed known_heal HEAD HEAD x)"
# A change that still carries its own copy of the known list, which conflicts with main's, lands alone without a
# conflict: main's copy is taken in the merge the queue pushes (#3837). A conflict in any other file is left alone.
git -C "$kr" checkout -q -b kc-main kh-main; printf 'b/y.sh 1111\n' >> "$kr/plugin/templates/KNOWN.txt"; git -C "$kr" commit -q -am "main lists y"
git -C "$kr" checkout -q -b kc-mine kh-main; printf 'b/z.sh 2222\n' >> "$kr/plugin/templates/KNOWN.txt"; git -C "$kr" commit -q -am "mine lists z"
git -C "$kr" push -q origin kc-main kc-mine
kc_out=$(cd "$kr" && sandboxed known_heal kc-mine kc-main kc-mine)
eq "a conflict only in the list is said, and main's copy taken" "1" "$(printf '%s\n' "$kc_out" | grep -c "the generated list conflicted with main's, so the queue took main's copy on the branch, and CI runs again")"
eq "the pushed merge has two parents" "2" "$(git -C "$kh_o" rev-list --parents -n 1 kc-mine | wc -w | awk '{ print $1 - 1 }')"
eq "and holds main's list, not its own" "$(git -C "$kr" rev-parse kc-main:plugin/templates/KNOWN.txt)" "$(git -C "$kh_o" rev-parse kc-mine:plugin/templates/KNOWN.txt)"
git -C "$kr" checkout -q -b kc-own kh-main; printf 'mine\n' > "$kr/README.md"; printf 'b/w.sh 3333\n' >> "$kr/plugin/templates/KNOWN.txt"; git -C "$kr" commit -q -am "own file and list"
git -C "$kr" checkout -q -b kc-clash kc-main; printf 'theirs\n' > "$kr/README.md"; git -C "$kr" commit -q -am "clash"
git -C "$kr" push -q origin kc-own
eq "a conflict in another file is the change's own and left alone" "" "$(cd "$kr" && sandboxed known_heal kc-own kc-clash kc-own)"
. "$root/tests/generated-landing.sh"
. "$root/tests/serial-list-landing.sh"
. "$root/tests/manifest-first-landing.sh"
# The manifest is made from that list, so the list's tree gets it made again with it (#3608).
mt_r=$(mktemp -d); git init -q "$mt_r"; mkdir -p "$mt_r/plugin/templates" "$mt_r/scripts/ci" "$mt_r/packages/service/src"
printf 'a/x.sh abc\n' > "$mt_r/plugin/templates/KNOWN.txt"
cat > "$mt_r/scripts/ci/gen-shipped-manifest.mjs" <<'MJS'
import { readFileSync, writeFileSync } from "node:fs";
const n = readFileSync("plugin/templates/KNOWN.txt", "utf8").split("\n").filter(Boolean).length;
writeFileSync("plugin/shipped-manifest.json", `export const lines = ${n};\n`);
MJS
printf 'export const lines = 1;\n' > "$mt_r/plugin/shipped-manifest.json"
git -C "$mt_r" add -A; git -C "$mt_r" -c user.name=t -c user.email=t@t commit -q -m one
printf 'a/x.sh abc\na/x.sh def\n' > "$mt_r/plugin/templates/KNOWN.txt"; git -C "$mt_r" add -A
mt_tree=$(git -C "$mt_r" write-tree); mt_ix=$(mktemp -d)
mt_new=$(cd "$mt_r" && manifest_in_tree "$mt_tree" "$mt_ix")
eq "a list that grew gets the manifest made again in its tree" "export const lines = 2;" "$(git -C "$mt_r" show "$mt_new:plugin/shipped-manifest.json" | tr -d '\r')"
eq "and the list itself is the one it was made from" "2" "$(git -C "$mt_r" show "$mt_new:plugin/templates/KNOWN.txt" | grep -c .)"
eq "a tree whose manifest is right is returned as it was" "$(git -C "$mt_r" rev-parse HEAD^{tree})" "$(cd "$mt_r" && manifest_in_tree "$(git rev-parse HEAD^{tree})" "$mt_ix")"
git -C "$mt_r" rm -q --cached scripts/ci/gen-shipped-manifest.mjs; mt_bare=$(git -C "$mt_r" write-tree)
eq "a project with no generator is left alone" "$mt_bare" "$(cd "$mt_r" && manifest_in_tree "$mt_bare" "$mt_ix")"
mv "$mt_r" "$mt_r.done" 2>/dev/null || true

# The shipped manifest goes stale the same way the known-templates list
# does, in one block both sides of a merge rewrite (#3083), and the queue
# refreshes it the same way; only this repository, the plugin's home, has
# the generator (gen-shipped-manifest.mjs, outside plugin/, never shipped).
if [ -f "$root/../scripts/ci/gen-shipped-manifest.mjs" ] && command -v node >/dev/null 2>&1; then
  mr=$(mktemp -d)
  git -C "$mr" init -q -b main
  git -C "$mr" config user.email q@example.com; git -C "$mr" config user.name queue; git -C "$mr" config core.autocrlf false
  mkdir -p "$mr/plugin/templates/scripts/ci" "$mr/scripts/ci" "$mr/packages/service/src"
  cp "$root/../scripts/ci/gen-shipped-manifest.mjs" "$mr/scripts/ci/gen-shipped-manifest.mjs"
  printf 'scripts/ci/one.sh\n' > "$mr/plugin/templates/OWNED.txt"
  printf 'echo one\n' > "$mr/plugin/templates/scripts/ci/one.sh"
  : > "$mr/plugin/templates/KNOWN.txt"
  (cd "$mr" && node scripts/ci/gen-shipped-manifest.mjs) >/dev/null
  git -C "$mr" add -A; git -C "$mr" commit -q -m start
  mr_before=$(git -C "$mr" rev-parse HEAD)
  printf 'echo one\necho two\n' > "$mr/plugin/templates/scripts/ci/one.sh"
  git -C "$mr" commit -q -am "edit one.sh"
  mr_out=$(manifest_refresh "$mr" "$mr_before")
  eq "a change that touches a template gets a manifest refresh" "Refresh the shipped manifest" "$(git -C "$mr" log -1 --format=%s)"
  eq "the queue says it refreshed" "refreshed the shipped manifest (1 file(s) changed in the merge)" "$mr_out"
  eq "the refresh is byte-identical to the full rebuild" "rc=0" "$( (cd "$mr" && node scripts/ci/gen-shipped-manifest.mjs --check); echo "rc=$?")"
  mr_head=$(git -C "$mr" rev-parse HEAD)
  eq "a range that touches no template gets no manifest commit" "$mr_head " "$(git -C "$mr" rev-parse HEAD) $(manifest_refresh "$mr" "$mr_head")"
  # A manifest left stale by an earlier landing is caught up with no template change in the range.
  printf '{}\n' > "$mr/plugin/shipped-manifest.json"; git -C "$mr" commit -q -am "stale manifest on main"
  mr_head=$(git -C "$mr" rev-parse HEAD)
  mr_out=$(manifest_refresh "$mr" "$mr_head")
  eq "a manifest stale on main is caught up though no template changed" "refreshed the shipped manifest (it was stale on main)|rc=0" "$mr_out|$( (cd "$mr" && node scripts/ci/gen-shipped-manifest.mjs --check >/dev/null 2>&1); echo "rc=$?")"
  eq "a checkout without the generator is left alone" "" "$(manifest_refresh "$gp" HEAD 2>/dev/null)"
  rm -rf "$mr"

  # Two branches each change a different shipped script, each refreshing
  # KNOWN.txt the way known_refresh does; before #3083's fix (the manifest's
  # KNOWN_TXT as one escaped line, no union merge) landing one after the
  # other conflicted every time, on an unrelated file neither branch meant
  # to touch. With the fix, this repository's own .gitattributes merges
  # them cleanly.
  um=$(mktemp -d)
  git -C "$um" init -q -b main
  git -C "$um" config user.email q@example.com; git -C "$um" config user.name queue; git -C "$um" config core.autocrlf false
  mkdir -p "$um/plugin/scripts/sync" "$um/plugin/templates/scripts/ci" "$um/scripts/ci" "$um/packages/service/src"
  cp "$root/scripts/sync/known-hashes.sh" "$root/scripts/sync/sync-lib.sh" "$root/scripts/sync/known-lib.sh" "$um/plugin/scripts/sync/"
  cp "$root/../scripts/ci/gen-shipped-manifest.mjs" "$um/scripts/ci/gen-shipped-manifest.mjs"
  cp "$root/../.gitattributes" "$um/.gitattributes"
  printf 'scripts/ci/lib.sh\nscripts/ci/classify.sh\n' > "$um/plugin/templates/OWNED.txt"
  printf 'echo lib one\n' > "$um/plugin/templates/scripts/ci/lib.sh"
  printf 'echo classify one\n' > "$um/plugin/templates/scripts/ci/classify.sh"
  (cd "$um" && sh plugin/scripts/sync/known-hashes.sh --all) > "$um/plugin/templates/KNOWN.txt"
  (cd "$um" && node scripts/ci/gen-shipped-manifest.mjs) >/dev/null
  git -C "$um" add -A; git -C "$um" commit -q -m start
  um_base=$(git -C "$um" rev-parse HEAD)
  um_kn() { (cd "$um" && sh plugin/scripts/sync/known-hashes.sh "$1") > "$um/.kn" && cp "$um/.kn" "$um/plugin/templates/KNOWN.txt" && rm -f "$um/.kn"; }
  git -C "$um" checkout -q -b um-a
  printf 'echo lib one\necho lib two\n' > "$um/plugin/templates/scripts/ci/lib.sh"
  um_kn "$um_base..HEAD"; (cd "$um" && node scripts/ci/gen-shipped-manifest.mjs) >/dev/null; git -C "$um" commit -q -am "lib"
  git -C "$um" checkout -q main; git -C "$um" checkout -q -b um-b
  printf 'echo classify one\necho classify two\n' > "$um/plugin/templates/scripts/ci/classify.sh"
  um_kn "$um_base..HEAD"; (cd "$um" && node scripts/ci/gen-shipped-manifest.mjs) >/dev/null; git -C "$um" commit -q -am "classify"
  git -C "$um" checkout -q main; git -C "$um" merge -q --no-ff --no-edit um-a
  eq "landing the second branch no longer conflicts on the manifest or the known list" "rc=0" "$( (cd "$um" && git merge --no-ff --no-edit um-b) >/dev/null 2>&1; echo "rc=$?")"
  rm -rf "$um"
fi

# Release bump: one script sets the version everywhere
rb_pv=$(sed -n 's/^  "version": *"\([^"]*\)".*/\1/p' "$root/.claude-plugin/plugin.json")
rb_kv=$(sed -n 's/^  "version": *"\([^"]*\)".*/\1/p' "$root/package.json")
rb_bv=$(grep 'img.shields.io/badge/version-' "$root/README.md" | grep -o '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*' | sort -u)
eq "plugin.json, package.json and the README badge agree on the version" "$rb_pv" "$rb_kv"
eq "the README badge line carries only that version" "$rb_pv" "$rb_bv"
rb_d=$(mktemp -d)
mkdir -p "$rb_d/plugin/scripts/release" "$rb_d/plugin/.claude-plugin"
cp "$root/scripts/release/bump.sh" "$rb_d/plugin/scripts/release/"
cp "$root/.claude-plugin/plugin.json" "$rb_d/plugin/.claude-plugin/"
cp "$root/package.json" "$root/README.md" "$rb_d/plugin/"
rb_run() { (cd "$rb_d" && sh plugin/scripts/release/bump.sh "$@" --no-known >/dev/null 2>&1); }
rb_ver() { sed -n 's/^  "version": *"\([^"]*\)".*/\1/p' "$1"; }
rb_all() { cat "$rb_d/plugin/.claude-plugin/plugin.json" "$rb_d/plugin/package.json" "$rb_d/plugin/README.md" | cksum; }
rb_run 9.8.7
eq "bump sets plugin.json" "9.8.7" "$(rb_ver "$rb_d/plugin/.claude-plugin/plugin.json")"
eq "bump sets package.json" "9.8.7" "$(rb_ver "$rb_d/plugin/package.json")"
eq "bump sets both places on the badge line" "9.8.7" "$(grep 'img.shields.io/badge/version-' "$rb_d/plugin/README.md" | grep -o '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*' | sort -u)"
eq "bump leaves the other badges alone" "$(grep -c 'img.shields.io' "$root/README.md")" "$(grep -c 'img.shields.io' "$rb_d/plugin/README.md")"
rb_sum=$(rb_all)
rb_run 9.8.7
eq "bump twice with the same version changes nothing" "$rb_sum" "$(rb_all)"
eq "bump refuses a bad version" "2" "$(cd "$rb_d" && sh plugin/scripts/release/bump.sh 1.2 --no-known >/dev/null 2>&1; echo $?)"
eq "bump refuses a version with a suffix" "2" "$(cd "$rb_d" && sh plugin/scripts/release/bump.sh 1.2.3-beta --no-known >/dev/null 2>&1; echo $?)"

# The sync in a throwaway project: its own workflow is never replaced, and
# a workflow is refused rather than written broken.
ss_new() {
  ss_d=$(mktemp -d)
  git -C "$ss_d" init -q -b main
  git -C "$ss_d" config user.email t@example.com; git -C "$ss_d" config user.name t
  mkdir -p "$ss_d/scripts" "$ss_d/.github/workflows"
  cp "$root/templates/scripts/board-lib.sh" "$ss_d/scripts/board-lib.sh"
  echo "$ss_d"
}
ss_d=$(ss_new)
printf 'name: Our own audit\non: workflow_dispatch\njobs:\n  a:\n    runs-on: [self-hosted]\n    steps:\n      - run: echo ours\n' > "$ss_d/.github/workflows/audit.yml"
printf 'jobs:\n  checks:\n    runs-on: [self-hosted, windows]\n    defaults:\n      run:\n        shell: bash\n' > "$ss_d/.github/workflows/ci.yml"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_out=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --force --no-commit 2>&1)
eq "a project's own workflow is named as its own" "1" "$(printf '%s\n' "$ss_out" | grep -c 'own:      .github/workflows/audit.yml')"
eq "and never replaced, --force included" "name: Our own audit" "$(head -n 1 "$ss_d/.github/workflows/audit.yml")"
eq "a workflow's missing plugin script comes with it" "1 yes yes" "$(printf '%s\n' "$ss_out" | grep -c 'brings:   scripts/ci/lib.sh') $([ -f "$ss_d/scripts/ci/lib.sh" ] && echo yes || echo no) $([ -f "$ss_d/.github/workflows/state-label.yml" ] && echo yes || echo no)"

ss_d=$(ss_new)
mkdir -p "$ss_d/scripts/ci"; cp "$root/templates/scripts/ci/lib.sh" "$ss_d/scripts/ci/lib.sh"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_out=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1)
eq "with no runner to copy, a workflow is refused, not written with RUNS_ON" "1 no" "$(printf '%s\n' "$ss_out" | grep -c 'refused:  .github/workflows/state-label.yml needs to know') $([ -f "$ss_d/.github/workflows/state-label.yml" ] && echo yes || echo no)"
eq "a script name at the end of a sentence loses its period" "scripts/ci/runner-doctor.sh" "$(sourced_scripts 'Run sh scripts/ci/runner-doctor.sh.')"
eq "a script's loads are its dependencies, a command it only prints is not" "scripts/ci/lib.sh" "$(loaded_scripts "$(printf '. scripts/ci/lib.sh\necho "run sh scripts/worktrees.sh"\n')")"
eq "a script's own-folder dependencies are found" "scripts/ci/doctor-lib.sh" "$(here_scripts '. "$here/doctor-lib.sh"' scripts/ci)"
ss_d=$(ss_new)
printf 'jobs:\n  checks:\n    runs-on: [self-hosted, windows]\n    defaults:\n      run:\n        shell: bash\n' > "$ss_d/.github/workflows/ci.yml"
# The retired hosted Runner watch: a plugin copy goes with --apply, since
# in a private repository whose hosted minutes are used up it failed at
# every schedule.
cp "$root/tests/fixtures/sync/runner-watch-retired.yml" "$ss_d/.github/workflows/runner-watch.yml"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
ss_dry=$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" 2>&1)
eq "the retired runner watch is named to go" "1" "$(printf '%s\n' "$ss_dry" | grep -c 'watch:    .github/workflows/runner-watch.yml goes')"
eq "the dry run prints the same refusals as --apply" "$(printf '%s\n' "$ss_dry" | grep '^  refused:' | sort)" "$(cd "$ss_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1 | grep '^  refused:' | sort)"
eq "and --apply removes the retired runner watch, staged" "no D" "$([ -f "$ss_d/.github/workflows/runner-watch.yml" ] && echo yes || echo no) $(git -C "$ss_d" diff --cached --name-status -- .github/workflows/runner-watch.yml | cut -c1)"

# A template file OWNED.txt does not list is new, and arrives with --apply:
# a project synced to 0.24.0 never got the mock check's scripts.
fixtures_sync="$root/tests/fixtures/sync"
eq "a template script OWNED.txt does not list is new" "scripts/ci/mock-check.sh" "$(new_template_files "$(printf 'scripts/ci/lib.sh\nscripts/ci/mock-check.sh\nCLAUDE.md\n')" "scripts/ci/lib.sh")"
ss_d=$(ss_new)
while IFS= read -r nf_p; do mkdir -p "$ss_d/$(dirname "$nf_p")"; cp "$root/templates/$nf_p" "$ss_d/$nf_p"; done < "$fixtures_sync/new-files-project.txt"
git -C "$ss_d" add -A; git -C "$ss_d" commit -q -m start
# OWNED.txt lists these now, so a copy of the plugin without them stands in for an older version.
nf_q=$(mktemp -d); cp -R "$root/scripts" "$root/templates" "$root/.claude-plugin" "$nf_q/"
grep -vx "scripts/ci/mock-check.sh\|scripts/ci/mock-lib.sh\|default scripts/ci/mocks.txt" "$root/templates/OWNED.txt" > "$nf_q/templates/OWNED.txt"
ss_dry=$(cd "$ss_d" && sh "$nf_q/scripts/sync/sync-templates.sh" 2>&1)
eq "the dry run lists the new check scripts" "3" "$(printf '%s\n' "$ss_dry" | grep -c 'new:      scripts/ci/mock-check.sh\|new:      scripts/ci/mock-lib.sh\|new:      scripts/ci/mocks.txt')"
eq "a new file goes only where its folder is" "0" "$(printf '%s\n' "$ss_dry" | grep -c 'new:      scripts/design/')"
(cd "$ss_d" && sh "$nf_q/scripts/sync/sync-templates.sh" --apply --no-commit >/dev/null 2>&1)
eq "and --apply adds them" "yes yes" "$([ -f "$ss_d/scripts/ci/mock-check.sh" ] && echo yes || echo no) $(git -C "$ss_d" diff --cached --name-only | grep -qx scripts/ci/mock-lib.sh && echo yes || echo no)"


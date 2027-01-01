section 'the sync knows what applies, and keeps an edited file with its whole family'
. "$root/scripts/sync/sync-lib.sh"; . "$root/scripts/sync/sync-deps.sh"; . "$root/scripts/sync/known-lib.sh"; . "$root/scripts/sync/sync-applies.sh"; . "$root/scripts/sync/sync-family.sh"
fa_tpl="$root/templates"
fa_at=$(applies_table "$fa_tpl")
# Applies-when is the rules list's own rule, read here for shipped files
# too: a rule's check script applies exactly when its rule does.
aw_rules='id: design
words: The look has one source
applies-when: design/tokens.json
check: scripts/ci/design-check.sh

id: never-delete
words: Never delete
check: scripts/ci/delete-check.sh
'
eq "a rule with an applies-when file lends it to its check script" "scripts/ci/design-check.sh	design/tokens.json" "$(applies_rules "$aw_rules")"
eq "a rule without one lends nothing" "0" "$(applies_rules "$aw_rules" | grep -c delete-check)"
eq "the shipped rules list answers for the design and mock checks" "design/tokens.json scripts/ci/mocks.txt" "$(printf '%s %s' "$(applies_marker "$fa_at" scripts/ci/design-check.sh)" "$(applies_marker "$fa_at" scripts/ci/mock-check.sh)")"
eq "the Deploy workflow is declared to need a deploy" ".claude/deploy.json" "$(applies_marker "$fa_at" .github/workflows/deploy.yml)"
eq "the file that sets a deploy up is always offered, or none could be set up" "" "$(applies_marker "$fa_at" scripts/deploy-setup.sh)"
eq "a marker is named in the builder's words" "deploy" "$(applies_words "$(applies_needs)" .claude/deploy.json)"
eq "a marker with no words is named by its path" "scripts/ci/x.txt" "$(applies_words "$(applies_needs)" scripts/ci/x.txt)"
aw_d=$(mktemp -d); mkdir -p "$aw_d/design"; : > "$aw_d/design/tokens.json"
aw_lo=$(cd "$aw_d" && applies_left_out "$fa_at" "$(applies_needs)" ".github/workflows/deploy.yml scripts/ci/design-check.sh scripts/ci/lib.sh")
eq "only the file whose need is not here is left out" ".github/workflows/deploy.yml	.claude/deploy.json	deploy" "$aw_lo"
eq "and it is dropped from what would be added" "scripts/ci/design-check.sh scripts/ci/lib.sh" "$(applies_drop ".github/workflows/deploy.yml scripts/ci/design-check.sh scripts/ci/lib.sh" "$aw_lo")"
eq "the report says what it needs and when it is offered again" "1" "$(applies_said "$aw_lo" | grep -c 'left out: .github/workflows/deploy.yml is not added: this project has no deploy (.claude/deploy.json is not here).*offered again once .claude/deploy.json is here')"
eq "the counts are the five the setup item shows" "2 current, 1 older, 1 edited here, 1 missing, 1 left out, 2 kept as a family." "$(sync_counts 2 "a.sh b.sh" "b.sh" "c.sh" "$aw_lo" "q.sh r.sh")"
eq "and all of them are nought in a project with nothing to do" "7 current, 0 older, 0 edited here, 0 missing, 0 left out, 0 kept as a family." "$(sync_counts 7 "" "" "" "" "")"

# Shipped files come in families: the queue script only works with its own
# generation of helpers, so one of them changed keeps them all.
fa_ft=$(family_table)
eq "the queue script is in the queue family" "queue" "$(family_name "$fa_ft" scripts/ci/merge-queue.sh)"
eq "so is a file under the queue's own folder, listed or not" "queue" "$(family_name "$fa_ft" scripts/ci/queue/round.sh)"
eq "a script of no family is in none" "" "$(family_name "$fa_ft" scripts/ci/lib.sh)"
eq "the quick checks and their library are one family, so a project never keeps one without the other" "quickchecks quickchecks" "$(family_name "$fa_ft" scripts/ci/checks-local.sh) $(family_name "$fa_ft" scripts/ci/checks-local-lib.sh)"
eq "a family's files are the ones in play, in the order given" "scripts/ci/merge-queue.sh scripts/ci/queue/round.sh scripts/ci/batch-lib.sh" "$(family_members "$fa_ft" queue "scripts/ci/merge-queue.sh scripts/ci/lib.sh scripts/ci/queue/round.sh scripts/ci/batch-lib.sh")"
fa_kept=$(family_kept "$fa_ft" "scripts/ci/merge-queue.sh" "scripts/ci/merge-queue.sh scripts/ci/queue/round.sh scripts/ci/lib.sh")
eq "one file the builder changed keeps its whole family" "queue	scripts/ci/merge-queue.sh scripts/ci/queue/round.sh" "$fa_kept"
eq "nothing is kept when no family was touched" "" "$(family_kept "$fa_ft" "scripts/ci/lib.sh" "scripts/ci/lib.sh scripts/ci/merge-queue.sh")"
eq "and the rest of the sync still goes on" "scripts/ci/lib.sh" "$(family_drop "scripts/ci/merge-queue.sh scripts/ci/lib.sh scripts/ci/queue/round.sh" "$fa_kept")"
eq "what the builder's copy lacks is said in plain words" "1 line of it, among them the option --drain" "$(family_lacks "$(printf 'usage: q --batch\nq --drain\n')" "$(printf 'usage: q --batch\n')")"
eq "two copies that read the same lack nothing" "nothing: the two read the same" "$(family_lacks "a --x" "a --x")"
eq "the queue is proved by the read-only check it already has" "sh scripts/ci/merge-queue.sh --status" "$(family_smoke scripts/ci/merge-queue.sh)"
eq "a file with no check of its own is not made one up" "" "$(family_smoke scripts/ci/lib.sh)"

# A kept file is proved after the sync. The queue the trial found exited
# without a word, which is a failure, not a pass.
fp_d=$(mktemp -d); mkdir -p "$fp_d/scripts/ci"
printf '#!/bin/sh\necho "queue idle"\n' > "$fp_d/scripts/ci/merge-queue.sh"
fp_o=$(cd "$fp_d" && family_prove scripts/ci/merge-queue.sh 2>&1); fp_rc=$?
eq "a kept script that answers is proved, and the sync goes on" "1 0" "$(printf '%s\n' "$fp_o" | grep -c 'proved:   scripts/ci/merge-queue.sh was kept at your version and still works') $fp_rc"
printf '#!/bin/sh\nexit 0\n' > "$fp_d/scripts/ci/merge-queue.sh"
fp_o=$(cd "$fp_d" && family_prove scripts/ci/merge-queue.sh 2>&1); fp_rc=$?
eq "a kept script that exits without a word is broken, never passed" "1 1" "$(printf '%s\n' "$fp_o" | grep -c 'BROKEN:   scripts/ci/merge-queue.sh was kept at your version and says nothing when it runs') $fp_rc"
printf '#!/bin/sh\necho "cannot copy its helpers" >&2\nexit 1\n' > "$fp_d/scripts/ci/merge-queue.sh"
fp_o=$(cd "$fp_d" && family_prove scripts/ci/merge-queue.sh 2>&1); fp_rc=$?
eq "one that fails says what it said" "1 1" "$(printf '%s\n' "$fp_o" | grep -c 'BROKEN:.*no longer works.*cannot copy its helpers') $fp_rc"

# The sync on a throwaway project: a rooftop-garden app, set up a month ago.
fa_new() {
  fa_d=$(mktemp -d)
  git -C "$fa_d" init -q -b main
  git -C "$fa_d" config user.email t@example.com; git -C "$fa_d" config user.name t
  mkdir -p "$fa_d/scripts/ci" "$fa_d/.github/workflows"
  printf 'jobs:\n  checks:\n    runs-on: [self-hosted, windows]\n    defaults:\n      run:\n        shell: bash\n' > "$fa_d/.github/workflows/ci.yml"
  printf '%s\n' "$fa_d"
}
# It has the deploy scripts but no deploy of its own: the Deploy workflow
# would run hourly and fail for want of a hosting key, so it is not added.
fa_d=$(fa_new)
cp "$fa_tpl/scripts/ci/deploy-lib.sh" "$fa_d/scripts/ci/deploy-lib.sh"
git -C "$fa_d" add -A; git -C "$fa_d" commit -q -m "a rooftop-garden app"
fa_dry=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --only deploy 2>&1)
eq "the Deploy workflow is not added to a project with no deploy, and the report says why" "0 1" "$(printf '%s\n' "$fa_dry" | grep -c 'missing:  .github/workflows/deploy.yml') $(printf '%s\n' "$fa_dry" | grep -c 'left out: .github/workflows/deploy.yml is not added: this project has no deploy')"
(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit --only deploy >/dev/null 2>&1)
eq "--apply leaves it out and brings the rest of the feature" "no yes" "$([ -f "$fa_d/.github/workflows/deploy.yml" ] && echo yes || echo no) $([ -f "$fa_d/scripts/ci/deploy-health.sh" ] && echo yes || echo no)"
git -C "$fa_d" reset -q --hard; git -C "$fa_d" checkout -q main
mkdir -p "$fa_d/.claude"; printf '{ "path": "runner", "appRoot": "." }\n' > "$fa_d/.claude/deploy.json"
fa_dry=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --only deploy 2>&1)
eq "once the project has a deploy, the workflow is offered again" "1 0" "$(printf '%s\n' "$fa_dry" | grep -c 'missing:  .github/workflows/deploy.yml') $(printf '%s\n' "$fa_dry" | grep -c 'left out: .github/workflows/deploy.yml')"

# The builder has changed the merge queue. The plugin's queue loads its
# helpers from a folder of its own now, so the changed script kept beside
# newer helpers would be broken: the whole family stays at their
# generation, and everything else is still synced.
fa_d=$(fa_new)
mkdir -p "$fa_d/scripts/ci/queue"
cp "$fa_tpl/scripts/ci/merge-queue.sh" "$fa_d/scripts/ci/merge-queue.sh"
cp "$fa_tpl/scripts/ci/lib.sh" "$fa_d/scripts/ci/lib.sh"
git -C "$fa_d" add -A; git -C "$fa_d" commit -q -m "a rooftop-garden app"
printf '\n# our own step\n' >> "$fa_d/scripts/ci/merge-queue.sh"
git -C "$fa_d" commit -q -a -m "our own step in the queue"
fa_dry=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" 2>&1)
eq "the family is kept whole, said once, and its count is in the first line" "1 1" "$(printf '%s\n' "$fa_dry" | grep -c 'family:   the queue files only work together') $(printf '%s\n' "$fa_dry" | grep -c 'kept as a family\.')"
eq "no file of the family is offered on its own" "0" "$(printf '%s\n' "$fa_dry" | grep -c 'missing:  scripts/ci/queue/\|missing:  scripts/ci/batch-lib.sh\|differs:  scripts/ci/merge-queue.sh')"
eq "the report says which file is theirs, what it lacks and how to take the plugin's" "1" "$(printf '%s\n' "$fa_dry" | grep -c "yours:    scripts/ci/merge-queue.sh is the one you changed.*lacks.*--take-plugin-copy scripts/ci/merge-queue.sh")"
eq "and the rest of the project is still synced" "1" "$(printf '%s\n' "$fa_dry" | grep -c 'missing:  scripts/ci/classify.sh')"
fa_out=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1); fa_rc=$?
eq "--apply writes no file of the kept family, and the rest arrives" "1 no no yes" "$(grep -c 'our own step' "$fa_d/scripts/ci/merge-queue.sh") $([ -f "$fa_d/scripts/ci/batch-lib.sh" ] && echo yes || echo no) $([ -f "$fa_d/scripts/ci/queue/round.sh" ] && echo yes || echo no) $([ -f "$fa_d/scripts/ci/classify.sh" ] && echo yes || echo no)"
eq "a kept queue that cannot run is said plainly, and nothing is committed" "1 1 1" "$(printf '%s\n' "$fa_out" | grep -c 'BROKEN:   scripts/ci/merge-queue.sh was kept at your version') $(printf '%s\n' "$fa_out" | grep -c 'Nothing was committed') $fa_rc"
eq "the kept file is still theirs after the refusal" "1" "$(grep -c 'our own step' "$fa_d/scripts/ci/merge-queue.sh")"
# Taking the plugin's copy with their change carried over.
git -C "$fa_d" reset -q --hard; git -C "$fa_d" checkout -q main
fa_out=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --take-plugin-copy scripts/ci/merge-queue.sh 2>&1); fa_rc=$?
eq "the plugin's copy is taken with the builder's change carried over" "1 1 0" "$(printf '%s\n' "$fa_out" | grep -c "took:     scripts/ci/merge-queue.sh is the plugin's copy") $(grep -c 'our own step' "$fa_d/scripts/ci/merge-queue.sh") $fa_rc"
eq "and the merged file is whole, not a fragment" "1" "$(grep -c '^# The merge queue. Two modes:' "$fa_d/scripts/ci/merge-queue.sh")"

# A copy the sync cannot make stops it with a word, never half a set: the
# copy was unchecked, and a sync that could not write a helper went on to
# stage and commit the rest, leaving scripts that failed later with
# nothing to point at.
fa_q=$(mktemp -d); cp -R "$root/scripts" "$root/templates" "$root/.claude-plugin" "$fa_q/"
mv "$fa_q/templates/scripts/ci/classify.sh" "$fa_q/templates/scripts/ci/classify-moved-aside.sh"
fa_d=$(fa_new)
cp "$fa_tpl/scripts/ci/lib.sh" "$fa_d/scripts/ci/lib.sh"
git -C "$fa_d" add -A; git -C "$fa_d" commit -q -m "a rooftop-garden app"
fa_out=$(cd "$fa_d" && sh "$fa_q/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1); fa_rc=$?
eq "a copy that cannot be made stops the sync, says so, and commits nothing" "1 1 0" "$(printf '%s\n' "$fa_out" | grep -c 'The sync could not copy .*scripts/ci/classify.sh to scripts/ci/classify.sh') $fa_rc $(git -C "$fa_d" log --format=%s -1 | grep -c 'Sync the plugin')"


# What is written comes with what it loads and calls (#6027).
. "$root/scripts/sync/sync-calls.sh"
eq "a script's loads through any folder variable are read, an optional one and a comment are not" "scripts/ci/lib.sh scripts/ci/queue/budget.sh scripts/ci/gate.sh" "$(here_scripts "$(printf '# "$here/comment.sh"\n. "$(dirname "$0")/ci/lib.sh"\n. "$bl_dir/ci/queue/budget.sh"\n[ -f "$app_here/ci/service-auth.sh" ] && . "$app_here/ci/service-auth.sh"\nx=$(sh scripts/ci/gate.sh last)\necho "run sh scripts/worktrees.sh"\n')" scripts | tr '\n' ' ' | sed 's/ $//')"
cl_d=$(mktemp -d); printf 'sh scripts/ci/deploy-gate.sh\n# sh scripts/ci/test-parts.sh\n. "$here/gate-lib.sh"\n' > "$cl_d/a.sh"
eq "a script is called by its whole name, and a comment calls nothing" "scripts/ci/gate-lib.sh" "$(called_among "scripts/ci/gate.sh scripts/ci/test-parts.sh scripts/ci/gate-lib.sh" "$cl_d/a.sh")"
# A deploy by the host's build guard, with filing and budget helpers only.
fa_d=$(fa_new); mkdir -p "$fa_d/.claude"
printf '{ "path": "guard", "appRoot": "." }\n' > "$fa_d/.claude/deploy.json"
cp "$fa_tpl/scripts/ci/deploy-lib.sh" "$fa_tpl/scripts/ci/deploy-health.sh" "$fa_d/scripts/ci/"
cp "$fa_tpl/scripts/issue-open.sh" "$fa_tpl/scripts/gh-budget.sh" "$fa_d/scripts/"
git -C "$fa_d" add -A; git -C "$fa_d" commit -q -m "a rooftop-garden app"
fa_out=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1)
eq "filing gets its library, and deploy health its helper" "yes yes" "$([ -f "$fa_d/scripts/ci/lib.sh" ] && echo yes || echo no) $([ -f "$fa_d/scripts/ci/run-lib.sh" ] && echo yes || echo no)"
eq "the deploy from this machine is not added where nothing names Cloudflare" "no" "$([ -f "$fa_d/scripts/ci/deploy-here.sh" ] && echo yes || echo no)"
eq "deploy health reads the release list without the queue" "rel.yml" "$(. "$root/templates/scripts/ci/deploy-lib.sh"; release_workflows '{"releases": ["rel.yml"]}')"
fa_miss=$(cd "$fa_d" && for f in $(git diff --cached --name-only); do case "$f" in *.sh) for n in $( { loaded_scripts "$(cat "$f")"; here_scripts "$(cat "$f")" "$(dirname "$f")"; } ); do [ -e "$n" ] || { [ -e "$fa_tpl/$n" ] && printf '%s>%s ' "$f" "$n"; }; done ;; esac; done)
eq "every script written has what it loads" "" "$fa_miss"
eq "the low budget line names only the helpers that are here" "1 0" "$(cd "$fa_d" && mkdir -p .scratch && printf '%s\t1\t5000\t0\t4000\t5000\t0\n' "$(date +%s)" > .scratch/gh-budget.txt && o=$(sh scripts/gh-budget.sh) && echo "$(printf '%s' "$o" | grep -c 'scripts/issue-open.sh, gh api') $(printf '%s' "$o" | grep -c 'pr-open')")"
# No mocks here: the mock list that would switch the check on is not added.
fa_d=$(fa_new); mkdir -p "$fa_d/scripts/design" "$fa_d/design"; printf '{}\n' > "$fa_d/design/tokens.json"
cp "$fa_tpl/scripts/design/design-lib.sh" "$fa_d/scripts/design/"
git -C "$fa_d" add -A; git -C "$fa_d" commit -q -m "a rooftop-garden app"
fa_out=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1)
eq "a mock check left out is not switched on by the same run" "1 no no" "$(printf '%s\n' "$fa_out" | grep -c 'left out: scripts/ci/mock-check.sh') $([ -f "$fa_d/scripts/ci/mocks.txt" ] && echo yes || echo no) $([ -f "$fa_d/scripts/ci/mock-check.sh" ] && echo yes || echo no)"
eq "and the mock pictures workflow goes with its script, so the project's system-changes check has nothing new to refuse" "0 1" "$([ -f "$fa_d/.github/workflows/mock-pictures.yml" ] && echo 1 || echo 0) $(printf '%s\n' "$fa_out" | grep -c 'left out: .github/workflows/mock-pictures.yml')"

# Maya's rooftop-garden app keeps its audit on GitHub's machines: the shell is one that runs there, not the Git Bash path of its own runner.
fa_d=$(fa_new); mkdir -p "$fa_d/.claude"
printf 'jobs:\n  checks:\n    runs-on: [self-hosted, windows]\n    defaults:\n      run:\n        shell: '"'"'C:/Program Files/Git/bin/bash.exe'"'"' --noprofile --norc -eo pipefail {0}\n' > "$fa_d/.github/workflows/ci.yml"
printf 'runs-on audit.yml ubuntu-latest\n' > "$fa_d/.claude/declined-steps.txt"
git -C "$fa_d" add -A; git -C "$fa_d" commit -q -m "a rooftop-garden app"
fa_out=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit --only board 2>&1)
eq "a workflow kept on a hosted machine is filled with a shell that runs there" "3 0 ubuntu-latest" "$(grep -c '^ *shell: bash$' "$fa_d/.github/workflows/audit.yml") $(grep -c 'Program Files' "$fa_d/.github/workflows/audit.yml") $(ci_runs_on "$(cat "$fa_d/.github/workflows/audit.yml")")"

# A design file the sync adds makes the generated design files stale: they are built in the same run, or the command is named.
fa_d=$(fa_new); mkdir -p "$fa_d/scripts/design" "$fa_d/design"; printf '{}\n' > "$fa_d/design/tokens.json"
cp "$fa_tpl/scripts/design/design-lib.sh" "$fa_d/scripts/design/"
git -C "$fa_d" add -A; git -C "$fa_d" commit -q -m "a rooftop-garden app"
fa_out=$(cd "$fa_d" && sh "$root/scripts/sync/sync-templates.sh" --apply --no-commit 2>&1)
eq "a sync that adds the icon list builds the generated design files or names the command" "1" "$(printf '%s\n' "$fa_out" | grep -c '  generated: the design files were built again\|  generate: the sync changed a file the design files are built from')"
rm -rf "$cl_d"

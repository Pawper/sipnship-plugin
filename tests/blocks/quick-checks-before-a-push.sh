section 'quick checks before a push'
# A small repository of Maya's rooftop-garden app with the template CI, its
# check scripts, a size limit and one mocked screen. Each branch is pushed
# through the hook, which runs scripts/ci/checks-local.sh.
qc=$(mktemp -d)
(
  cd "$qc" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p .github/workflows scripts/ci src lib design/mocks .scratch
  cp "$root/templates/.github/workflows/ci.yml" .github/workflows/
  cp "$root"/templates/scripts/ci/*.sh "$root"/templates/scripts/ci/*.txt scripts/ci/
  printf '.scratch/\n' > .gitignore
  printf 'limit 40 *.ts\nwarn-at 80\n' > scripts/ci/hotspots.txt
  printf 'beds src/beds.ts design/mocks/beds.html\n' > scripts/ci/mocks.txt
  : > scripts/ci/setup-paths.txt
  seq 1 10 | sed 's/^/const water = /' > lib/watering.ts
  printf 'export const beds = 1\n' > src/beds.ts
  printf '<p>Garden beds</p>\n' > design/mocks/beds.html
  git add -A && git commit -q -m base
  git checkout -q -b size && seq 1 50 | sed 's/^/const water = /' > lib/watering.ts && git commit -qam grow
  git checkout -q main && git checkout -q -b mock && printf 'export const beds = 2\n' > src/beds.ts && git commit -qam beds
  git checkout -q main && git checkout -q -b fine && seq 1 12 | sed 's/^/const water = /' > lib/watering.ts && git commit -qam water
  printf 'Closes #12\n\nSpec: specs/001-garden-beds\n' > .scratch/body.md
) >/dev/null 2>&1
# qc_push BRANCH [COMMAND]: the hook's exit code and what it said.
qc_push() {
  (cd "$qc" && git checkout -q "$1") >/dev/null 2>&1
  qc_in=$(printf '{"command":"%s","cwd":"%s"}' "${2:-git push -u origin $1}" "$qc")
  qc_out=$(printf '%s' "$qc_in" | CHECKS_LOCAL_OFFLINE=1 HOOK_LOG=0 sh "$root/hooks/scripts/require-local-checks.sh" 2>&1)
  printf 'rc=%s\n%s\n' "$?" "$qc_out"
}
# qc_ci full|lean: which ci.yml the fixture repository holds. The full one is
# the template's own; the lean one keeps only its size and mock steps, so a run
# that asks about one of those starts a few hundred processes, not thousands.
# One full run (a clean push) and one with a body still read every step.
(cd "$qc" && cp .github/workflows/ci.yml .scratch/ci.full && awk '/^  [a-z-]+:/ { flush(); injob = ($0 ~ /^  checks:/) } injob && /^      - / { flush(); step = 1 } function flush() { if (!step || buf ~ /hotspots-check[.]sh|mock-check[.]sh|id: classes/) printf "%s", buf; buf = ""; step = 0 } { buf = buf $0 "\n" } END { flush() }' .scratch/ci.full > .scratch/ci.lean) >/dev/null 2>&1
qc_ci() { cp "$qc/.scratch/ci.$1" "$qc/.github/workflows/ci.yml"; }
qc_size=$(qc_push size)
eq "a file grown past its limit refuses the push" "rc=2" "$(printf '%s\n' "$qc_size" | head -n 1)"
eq "the refusal carries the size check's own words" "1" "$(printf '%s\n' "$qc_size" | grep -c 'lib/watering.ts has 50 lines, over the limit of 40')"
eq "and names the CI step that would fail" "1" "$(printf '%s\n' "$qc_size" | grep -c '^Failed: Fail when a change grows a source file past its size limit')"
qc_budget=$(cd "$qc" && git checkout -q size && CHECKS_LOCAL_SECONDS=0 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1)
eq "the size check runs first and never under the time budget: it still refuses at a budget of 0" "Failed: Fail when a change grows" "$(printf '%s\n' "$qc_budget" | head -n 1 | cut -c1-32)"
eq "and in its own words, with no timeout beside it" "1 0" "$(printf '%s\n' "$qc_budget" | grep -c 'lib/watering.ts has 50 lines, over the limit of 40') $(printf '%s\n' "$qc_budget" | grep -c 'still running after')"
qc_ci lean
qc_mock=$(qc_push mock)
qc_ci full
eq "a screen changed without its mock refuses the push" "rc=2" "$(printf '%s\n' "$qc_mock" | head -n 1)"
eq "the refusal carries the mock check's own words" "1" "$(printf '%s\n' "$qc_mock" | grep -c 'These screens changed but their mocks did not: beds')"
qc_fine=$(qc_push fine)
eq "a clean push passes quietly" "rc=0|" "$(printf '%s\n' "$qc_fine" | head -n 1)|$(printf '%s\n' "$qc_fine" | sed 1d)"
eq "a push from main is not checked" "rc=0" "$(qc_push main 'git push origin main' | head -n 1)"
eq "a push that deletes a branch is not checked" "rc=0" "$(qc_push size 'git push origin --delete size' | head -n 1)"
eq "a command that does not push is not checked" "rc=0" "$(qc_push size 'git status' | head -n 1)"
eq "git -C names the folder pushed from" "rc=2" "$(qc_push size "git -C $qc push" | head -n 1)"
# The body: a Mock: line in it lets the screen through, as CI would.
printf 'Closes #12\nSpec: specs/001-garden-beds\nMock: unchanged, the count is not drawn\n' > "$qc/.scratch/body.md"
eq "the body's Mock: line is read from .scratch/body.md" "rc=0" "$(qc_push mock | head -n 1)"
mv "$qc/.scratch/body.md" "$qc/.scratch/body.off"
qc_nobody=$(cd "$qc" && git checkout -q size && CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1)
eq "with no body the steps that do not read it still run" "1" "$(printf '%s\n' "$qc_nobody" | grep -c 'over the limit of 40')"
eq "and a failure no body line could allow does not mention the body" "0" "$(printf '%s\n' "$qc_nobody" | grep -c 'No pull request body was found')"
# A first push, before any body is written: a new screen file beside the
# mocked one, with no line mapping it, is refused in the mock check's words.
(cd "$qc" && git checkout -q main && git checkout -q -b paths && printf 'export const paths = 1\n' > src/paths.ts && git add -A && git commit -qm paths) >/dev/null 2>&1
qc_ci lean
qc_unmapped=$(qc_push paths)
eq "with no body, a new unmapped screen file refuses the push" "rc=2" "$(printf '%s\n' "$qc_unmapped" | head -n 1)"
eq "the refusal carries the mock check's own words" "1" "$(printf '%s\n' "$qc_unmapped" | grep -c 'no line in scripts/ci/mocks.txt names them: src/paths.ts')"
eq "and says a body line might allow a check that reads it" "1" "$(printf '%s\n' "$qc_unmapped" | grep -c 'No pull request body was found')"
# The steps come from ci.yml: a step taken out there is not run here.
(cd "$qc" && grep -v 'hotspots-check.sh' .scratch/ci.lean > .scratch/ci.yml && cp .scratch/ci.yml .github/workflows/ci.yml)
eq "a step taken out of ci.yml is not run" "0" "$(cd "$qc" && CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1 | grep -c 'over the limit')"
eq "the push check is registered through the Node program" "1 1" "$(grep -c 'hook-node.sh.* pre-bash' "$root/hooks/hooks.json") $(grep -c "'require-local-checks'" "$root/hooks/node/checks.js")"
# A check that runs out of time is not a failure: named apart, and the push goes on.
qc_slow=$(cd "$qc" && git checkout -q fine && CHECKS_LOCAL_SECONDS=0 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?")
eq "steps that ran out of time are named as not a failure, in their own lines" "yes" "$(printf '%s\n' "$qc_slow" | grep -q '^Did not finish in 0 s (not a failure): ' && echo yes)"
eq "and are never listed as failed, but say the change was not checked (exit 3)" "0 1" "$(printf '%s\n' "$qc_slow" | grep -c '^Failed: ') $(printf '%s\n' "$qc_slow" | grep -c '^Not checked: ')"
eq "the run exits 3 for a timeout" "3" "$(printf '%s\n' "$qc_slow" | sed -n 's/^rc=//p')"
qc_hold=$(CHECKS_LOCAL_SECONDS=0 qc_push fine)
eq "the hook refuses a push whose checks ran out of time, saying it was not checked" "rc=2 1" "$(printf '%s\n' "$qc_hold" | head -n 1) $(printf '%s\n' "$qc_hold" | grep -c 'so this change was not checked')"
eq "the old wording for a timeout is gone" "0" "$(printf '%s\n' "$qc_slow" | grep -c 'still running after')"


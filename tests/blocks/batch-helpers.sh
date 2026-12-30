section 'batch helpers'
. "$root/templates/scripts/ci/batch-lib.sh"
eq "order kept, repeats dropped, words ignored" "41
42
45" "$(batch_order 41 42 41 x 45 | tr '\n' ' ' | sed 's/ $//' | tr ' ' '\n')"
eq "test files from a diff" "tests/unit/a.test.ts
src/b.spec.tsx" "$(tests_for_diff 'src/a.ts
tests/unit/a.test.ts
src/b.spec.tsx
docs/x.md
e2e/login.spec.ts
tests/e2e/flow.test.ts')"
eq "no test files, nothing" "" "$(tests_for_diff 'src/a.ts
README.md')"
eq "branch name for the day" "batch-2026-10-03" "$(batch_branch_name 2026-10-03)"
eq "second batch of the day" "batch-2026-10-03-2" "$(batch_branch_name 2026-10-03 2)"
eq "batch PR body" "- #41 Add retries. Closes #41
- #45 Fix the parser. Closes #45" "$(batch_pr_body "$(printf '41\tAdd retries\n45\tFix the parser\n')" | tail -n 2)"
eq "one line per PR" "#13 dropped: conflicts with the batch so far" "$(batch_line 13 dropped 'conflicts with the batch so far')"
eq "one line without a reason" "#12 merged into the batch" "$(batch_line 12 'merged into the batch')"

# Batch first (#1273): a pull request's own run is the cheap gate; its tests
# run once, in the batch, current with main.
. "$root/templates/scripts/ci/gate-lib.sh"
eq "an ordinary pull request's own run is the cheap gate" "no" "$(full_run_decide pr-rooftop-watering 'state:ready,queue:hold' 'app core')"
eq "a ci:full label asks for its own full run" "yes" "$(full_run_decide pr-rooftop-watering 'state:ready,ci:full' 'app')"
eq "a label that only contains the words does not" "no" "$(full_run_decide pr-rooftop-watering 'ci:fuller,notci:full' 'app')"
eq "a change to CI itself gets its own full run before batching" "yes" "$(full_run_decide pr-rooftop-watering '' 'app ci')"
eq "the same with rules that do not say prove-once" "yes" "$(full_run_decide pr-rooftop-watering '' 'app ci' "$(printf '!rerun-free docs\n')")"
eq "under !prove-once a change to CI itself is proven in its batch, not on its own (#3863)" "no" "$(full_run_decide pr-rooftop-watering '' 'app ci' "$(printf '!rerun-free docs\n!prove-once\n')")"
eq "a line that only begins with the words does not turn it on" "yes" "$(full_run_decide pr-rooftop-watering '' 'app ci' "$(printf '!prove-once-later\n# !prove-once\n')")"
eq "under !prove-once the ci:full label still asks for its own full run" "yes" "$(full_run_decide pr-rooftop-watering 'ci:full' 'app ci' '!prove-once')"
eq "a class that only begins with ci does not" "no" "$(full_run_decide pr-rooftop-watering '' 'circuit docs')"
eq "a batch head runs the full run" "yes" "$(full_run_decide batch-2026-11-10 '' 'app')"
eq "a rush head runs the full run" "yes" "$(full_run_decide rush-beds-fix '' 'docs')"
eq "a change held for the builder runs only its rule checks, even a change to CI" "no" "$(full_run_decide pr-rooftop-watering 'state:ready,queue:hold' 'app ci')"
eq "a held change that is let land is full again when CI changed" "yes" "$(full_run_decide pr-rooftop-watering 'state:ready' 'app ci')"
# A change to the suite's own files runs its parts on its pull request (#2204).
. "$root/templates/scripts/ci/lib.sh"
od_rules=$(printf '!own-run plugin-code\n')
eq "a class on the own-run line runs its parts on the pull request" "yes" "$(own_run_decide 'docs plugin-code' "$od_rules")"
eq "a class off that line does not" "no" "$(own_run_decide 'docs plugin' "$od_rules")"
eq "a project with no own-run line asks for nothing" "no" "$(own_run_decide 'plugin-code' '')"
if [ -f "$root/../scripts/ci/classes.txt" ] && grep -q '^!own-run .*plugin-code' "$root/../scripts/ci/classes.txt"; then
  od_repo=$(cat "$root/../scripts/ci/classes.txt")
  od_m() { parts_matrix "$(class_parts "$(classify_paths "$1" "$od_repo")" "$od_repo")"; }
  for od_path in plugin/scripts/drive/comment-lib.sh plugin/tests/run.sh plugin/hooks/scripts/session-brief.sh plugin/console/cli.js; do
    eq "a change to $od_path is the plugin-code class and runs every plugin part on its pull request" "plugin-code yes" "$(classify_paths "$od_path" "$od_repo") $(own_run_decide "$(classify_paths "$od_path" "$od_repo")" "$od_repo")"
    eq "its parts for $od_path are the shell parts" '["shell-2","shell-3","shell-5","shell-6","queue-console","shell-1-4","shell-7"]' "$(od_m "$od_path")"
  done
  # A change to the service or core package runs its tests on its pull request (#2316).
  for od_path in packages/service/src/github-writes.ts packages/service/test/github-writes.test.ts packages/core/src/index.ts packages/core/test/index.test.ts pnpm-lock.yaml; do
    od_c=$(classify_paths "$od_path" "$od_repo")
    eq "a change to $od_path is an own run with the packages part" "yes [\"packages\"]" "$(own_run_decide "$od_c" "$od_repo") $(od_m "$od_path")"
  done
  eq "a pull request of source and tests in both packages selects the packages part" "core service yes" "$(classify_paths 'packages/core/src/a.ts
packages/service/src/b.ts
packages/service/test/b.test.ts' "$od_repo") $(own_run_decide 'service core' "$od_repo")"
  eq "a plugin skill or template is not an own run" "plugin no" "$(classify_paths plugin/skills/project-drive/SKILL.md "$od_repo") $(own_run_decide "$(classify_paths plugin/skills/project-drive/SKILL.md "$od_repo")" "$od_repo")"
fi
# The queue lands a change only when the test parts its files call for have
# run and passed on its head commit, and says which rule decided a part was
# not needed (#2318): "green" with a needed part skipped is not green.
. "$root/templates/scripts/ci/required-parts-lib.sh"
rp_rules=$(printf '!parts service,core packages=sh test.sh\n!parts app web=echo ok\n')
eq "a required part that has not run on this commit is named, with the rule that called for it" \
  "packages: its class (service, core) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests (packages)\" has not run on this commit" \
  "$(required_parts_say service "$rp_rules" '')"
eq "a required part whose check is red, not passed, is named too" \
  "packages: its class (service, core) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests (packages)\" is failure on this commit, not passed" \
  "$(required_parts_say service "$rp_rules" "$(printf 'tests (packages)\tfailure\n')")"
eq "a required part whose check passed says nothing: green is enough once it is true green" "" \
  "$(required_parts_say service "$rp_rules" "$(printf 'tests (packages)\tsuccess\n')")"
eq "a class with no required part says nothing" "" "$(required_parts_say docs "$rp_rules" '')"
# A later run for the same commit (after the pull request's title, body or
# labels changed) must not let a part skip silently: the check still must
# be named success, on this exact commit, for the parts the current files
# call for, not whatever an earlier or later run happened to report.
eq "a check for another part on the same commit does not stand in for the one named" \
  "packages: its class (service, core) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests (packages)\" has not run on this commit" \
  "$(required_parts_say service "$rp_rules" "$(printf 'tests (web)\tsuccess\n')")"
# The nightly audit lists any landing in the last day whose pull request
# skipped a part its files called for (#2318), end to end against a project
# of its own ("service" is an own-run class with one test part).
sp_dir=$(mktemp -d)
mkdir -p "$sp_dir/scripts/ci" "$sp_dir/bin"
cp "$root/templates/scripts/ci/lib.sh" "$root/templates/scripts/ci/gate-lib.sh" "$root/templates/scripts/ci/required-parts-lib.sh" "$root/templates/scripts/ci/skipped-parts-audit.sh" "$root/templates/scripts/ci/rules-edit-lib.sh" "$sp_dir/scripts/ci/"
printf '!own-run service\n!parts service packages=sh test.sh\nservice packages/service/*\n' > "$sp_dir/scripts/ci/classes.txt"
cat > "$sp_dir/bin/gh" <<'SPGH'
#!/bin/sh
case "$*" in
  *"pr list"*) printf '501\tabc123\tfix-thing\t\n' ;;
  *"pr diff 501"*) echo packages/service/src/x.ts ;;
  *"commits/abc123/check-runs"*)
    if [ -n "${SP_LINE:-}" ]; then printf 'classify\tskipped\nchecks\tskipped\nCI passed\tsuccess\n'
    elif [ -n "${SP_PASSED:-}" ]; then echo 'tests (packages)	success'; fi ;;
  *"commits/abc123/statuses"*)
    [ -z "${SP_WORDS_FAIL:-}" ] || exit 1
    case "$*" in *'"CI passed"'*) printf 'success\tEvery check that ran is green.\n' ;; *) [ -z "${SP_WORDS:-}" ] || printf '%s\n' "$SP_WORDS" ;; esac ;;
esac
exit 0
SPGH
chmod +x "$sp_dir/bin/gh"
sp_run() { PATH="$sp_dir/bin:$PATH" sh "$sp_dir/scripts/ci/skipped-parts-audit.sh" 2026-11-01; }
eq "a landing whose required part never ran is named" "#501: packages: its class (service) calls for this test part, on its \"!parts\" line of classes.txt, but \"tests (packages)\" has not run on this commit" "$(sp_run)"
eq "the same landing says nothing once its required part passed" "" "$(SP_PASSED=1 sp_run)"
# A landing the line decided has no "tests (NAME)" runs: its parts are the line's own "CI part: NAME" words on that head, so
# a part that passed there is never reported as skipped, and one with no word or a red one still is.
mkdir -p "$sp_dir/scripts/ci/queue"; cp "$root/templates/scripts/ci/queue/line-read.sh" "$root/templates/scripts/ci/queue/line-batch.sh" "$sp_dir/scripts/ci/queue/"
eq "a landing the line passed, with its part's word green, is not reported as skipping its tests" "" "$(SP_LINE=1 SP_WORDS="$(printf 'CI part: packages\tsuccess')" sp_run)"
eq "one whose part has no word on that head is named, as the page shows it" "#501: packages: its class (service) calls for this test part, on its \"!parts\" line of classes.txt, but \"CI part: packages\" has not run on this commit" "$(SP_LINE=1 SP_WORDS="$(printf 'CI part: web\tsuccess')" sp_run)"
eq "one whose part word is red is named too" "#501: packages: its class (service) calls for this test part, on its \"!parts\" line of classes.txt, but \"CI part: packages\" is failure on this commit, not passed" "$(SP_LINE=1 SP_WORDS="$(printf 'CI part: packages\tfailure')" sp_run)"
eq "words that cannot be read say nothing either way" "" "$(SP_LINE=1 SP_WORDS_FAIL=1 sp_run)"
eq "the audit workflow runs it and adds its lines, in the workflow and its template alike" "2 2" "$(grep -c 'skipped=\$(sh scripts/ci/skipped-parts-audit.sh' "$root/../scripts/ci/nightly-audit.sh" "$root/templates/scripts/ci/nightly-audit.sh" | awk -F: '{ s += ($2 > 0) } END { print s }') $(grep -c 'if \[ -n "\$skipped" \]' "$root/../scripts/ci/nightly-audit.sh" "$root/templates/scripts/ci/nightly-audit.sh" | awk -F: '{ s += ($2 > 0) } END { print s }')"
# The red-main report speaks only for a run on main (#2204).
rr_stub=$(mktemp -d); mkdir -p "$rr_stub/bin"
printf '#!/bin/sh\necho "gh called" >> "%s/calls"\n' "$rr_stub" > "$rr_stub/bin/gh"; chmod +x "$rr_stub/bin/gh"
rr_out=$(PATH="$rr_stub/bin:$PATH" GITHUB_REF=refs/heads/unit-beds-fix GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-red.sh" result failure skipped skipped 1 abc 2>&1)
eq "a hand-started run on another branch reports nothing for main" "no calls|Run on refs/heads/unit-beds-fix, not main: nothing reported for main." "$([ -f "$rr_stub/calls" ] && echo calls || echo 'no calls')|$rr_out"
rr_out=$(PATH="$rr_stub/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-red.sh" result success success success 1 abc 2>&1)
eq "a run on main is read as before" "Run 1 was not red." "$rr_out"
eq "the report jobs name main's ref" "2 2" "$(grep -c "github.ref == 'refs/heads/main'" "$root/templates/.github/workflows/ci.yml" | tr -d ' ') $(grep -c "github.ref == 'refs/heads/main'" "$root/../.github/workflows/ci.yml" | tr -d ' ')"
rm -rf "$rr_stub"
# #3117: two full checks of one commit, a minute apart, can finish in
# either order; when the twin that passed finishes first, a later red run
# for the same commit must not open or add to the red-main issue.
rr2_stub=$(mktemp -d); mkdir -p "$rr2_stub/bin"
cat > "$rr2_stub/bin/gh" <<'RR2GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/calls"
case "$*" in
  *"runs?head_sha=deadbeef"*) echo 77 ;;
  *"actions/runs/77/jobs"*) echo 3 ;;
  *) exit 0 ;;
esac
RR2GH
chmod +x "$rr2_stub/bin/gh"
: > "$rr2_stub/calls"
rr2_out=$(AP_DIR="$rr2_stub" PATH="$rr2_stub/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-red.sh" result success failure success 9 deadbeef 2>&1)
eq "a red run is not reported when the same commit already has a passing full check" "yes 0" "$(printf '%s' "$rr2_out" | grep -q 'already has a passing full check' && echo yes || echo no) $(grep -c 'issue create\|-f title=\|issues?labels=ci-red' "$rr2_stub/calls")"
rm -rf "$rr2_stub"
# #3121: end to end, a test job whose own jobs show its checkout step (and
# only its checkout step) failed is reported as a checkout problem, not read
# as "a test failed" when no test ever ran.
rr3_stub=$(mktemp -d); mkdir -p "$rr3_stub/bin"
cat > "$rr3_stub/bin/gh" <<'RR3GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/calls"
case "$*" in
  *"runs/11/jobs"*) printf 'tests (shell-2)\tfailure\tCheckout\n' ;;
  *"-f title="*) for rr3_a in "$@"; do case "$rr3_a" in body=@*) cat "${rr3_a#body=@}" >> "$AP_DIR/calls" ;; esac; done ;;
  *) exit 0 ;;
esac
RR3GH
chmod +x "$rr3_stub/bin/gh"
: > "$rr3_stub/calls"
AP_DIR="$rr3_stub" PATH="$rr3_stub/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-red.sh" result success skipped failure 11 cafefeed >/dev/null 2>&1
eq "the red-main issue is told the checkout step failed, not a test, when a test job's own jobs show nothing but its checkout failed" "yes" "$(grep -q 'the checkout step failed, not a test' "$rr3_stub/calls" && echo yes)"
rm -rf "$rr3_stub"

# #3589 named the classes again until a failed batch can drop its culprit (step d); this reads "yes yes"
# while that line is in force, and goes back to "no no" once the pull request that lands step d empties it.
eq "this project's own pull request proves its tests once, in its batch, so no class is on the own-run line (#3953)" "no no" "$(own_run_decide 'service plugin-code core' "$(cat "$root/../scripts/ci/classes.txt" 2>/dev/null)") $(own_run_decide 'deps mcp cli' "$(cat "$root/../scripts/ci/classes.txt" 2>/dev/null)")"
eq "the words a green pull request on its rule checks is told" "Ready for the next batch" "$(cheap_gate_say)"
eq "rule checks green, test jobs skipped: the cheap gate" "yes" "$(cheap_gate_held '  checks      success
  classify    success
  app         skipped
  tests       skipped
  CI passed   success')"
eq "a test job that ran is not the cheap gate" "no" "$(cheap_gate_held '  checks      success
  tests       success
  CI passed   success')"
eq "rule checks not green is not the cheap gate" "no" "$(cheap_gate_held '  checks      failure
  app         skipped')"
eq "the classify job reads the label, the branch and the class" "1 1 1" "$(grep -c 'LABELS: \${{ join(github.event.pull_request.labels.\*.name' "$root/templates/.github/workflows/ci.yml") $(grep -c 'full=$(full_run_decide "$HEAD_REF" "$LABELS" "$classes" "$(cat scripts/ci/classes.txt)" "${PR_TEXT:-}")' "$root/templates/.github/workflows/ci.yml") $(grep -c 'if \[ "$(parts_run_decide "\$full" "\$classes" ' "$root/templates/.github/workflows/ci.yml")"
eq "app and screens wait on the full run; tests get no parts without it" "2" "$(grep -c "needs.classify.outputs.full == 'yes'" "$root/templates/.github/workflows/ci.yml")"
# A red batch finds its member by halving.
. "$root/templates/scripts/ci/queue/rules-batch.sh"
eq "five members halve into three and two" "41 42 45
47 48" "$(batch_halves 41 42 45 47 48)"
eq "four members halve in two and two" "41 42
45 47" "$(batch_halves 41 42 45 47)"
eq "one member has no second half" "41" "$(batch_halves 41)"
eq "a red half with several members is halved again" "again 41 42" "$(halving_next red '41 42' '45 47')"
eq "a red half that is one pull request is the culprit" "culprit 41" "$(halving_next red '41' '42 45')"
eq "a green half sends the search to the other half" "other 45 47" "$(halving_next green '41 42' '45 47')"
eq "a green half beside a lone member names that member" "culprit 47" "$(halving_next green '41 42 45' '47')"
eq "a member dropped by halving is told which test" "#42 was dropped from the batch: the full run went red with it and green without it (the watering test). It lands in a later batch once a new push fixes it, or, if the clash was with another change, once that one has landed." "$(halving_say 42 'the watering test')"
# A batch whose checks were only stopped, nothing ever failing, is retried rather than halved (#2776): twice in
# forty minutes the drain closed a batch as "not green" when its checks job had cancelled its own run after a real
# check failed inside it; that already reads as a failure (job_outcome, rest_rollup_named), so batch_cancel_step
# never retries one. A pure stoppage (a rush or a hold freeing the machine) is retried up to the limit, then closed
# honestly, with no hunt for a culprit that was never there.
eq "a real failure is never retried" "done" "$(batch_cancel_step red 0 2)"
eq "a pure stoppage is retried while under the limit" "retry" "$(batch_cancel_step cancelled 0 2)"
eq "and again on its second try" "retry" "$(batch_cancel_step cancelled 1 2)"
eq "the limit reached with nothing ever failing is a stop, not a failure" "stopped" "$(batch_cancel_step cancelled 2 2)"
eq "the default limit is two" "stopped" "$(batch_cancel_step cancelled 2)"
# A batch keeps taking changes until its run really starts (spec 009, step c).
eq "no change still in its quick checks starts the run at once" "start" "$(gather_step 0 1000 1001)"
eq "a change still in its quick checks is waited for" "wait" "$(gather_step 1 1000 1100)"
eq "five minutes after the first member joined the run starts anyway" "start" "$(gather_step 2 1000 1300)"
eq "four minutes fifty-nine is still waiting" "wait" "$(gather_step 2 1000 1299)"
eq "a late change is the one not already in the batch" "44" "$(gather_late "41 42 44" "41 42 43")"
eq "nothing late when every ready change is in" "" "$(gather_late "41 42" "41 42")"
# The gathering batch waits only for changes that could join it (#4591): a paused or held change, green or not,
# is neither waited for nor offered. gh and the rollup are stubbed; the label and body rule is the round's own.
# Each case runs in a subshell of its own, so the stubs, the sourced scripts and every name they define go with it:
# blocks share one shell inside a part, and a stub `gh` left behind answered the session brief's later block.
# gl_case takes the rows on its input, one change a line: number, head, labels, body, tab-separated.
gl_case() (
  . "$root/templates/scripts/ci/queue/rules-serial.sh"
  . "$root/templates/scripts/ci/queue/gather.sh"
  base=main
  GL_ROWS=$(tr '\t' '\037' | while IFS="$(printf '\037')" read -r n s l b; do printf '%s:%s\037%s\037%s\n' "$n" "$s" "$l" "$b"; done)
  gh() { case "$*" in *workflows*) printf '%s\n' "$GL_ROWS" | sed 's/^[0-9]*://; s/\x1f.*//' ;; *) printf '%s\n' "$GL_ROWS" ;; esac; }
  pr_rollup() { case "$1" in g*) echo green ;; *) echo pending ;; esac; }
  gather_look
)
eq "a paused change still pending starts the batch at once" "pending	0" "$(printf '41\tpending41\tqueue:paused\tWaiting for the line\n' | gl_case)"
eq "a held change still pending is not waited for" "pending	0" "$(printf '42\tpending42\tqueue:hold,state:ready\tCloses #42\n' | gl_case)"
eq "a change held by its own line is not waited for" "pending	0" "$(printf '43\tpending43\t\tCloses #43 |  | Queue: hold\n' | gl_case)"
eq "an ordinary change still in its quick checks is waited for" "pending	1" "$(printf '44\tpending44\tstate:ready\tCloses #44\n' | gl_case)"
eq "one of each waits only for the ordinary one" "pending	1" "$(printf '41\tpending41\tqueue:paused\tx\n42\tpending42\tqueue:hold\tx\n44\tpending44\tstate:ready\tx\n' | gl_case)"
eq "a green paused or held change is not offered as ready" "pending	0
ready	47" "$(printf '45\tgreen45\tqueue:paused\tx\n46\tgreen46\tqueue:hold\tx\n47\tgreen47\tstate:ready\tx\n' | gl_case)"
unset -f gl_case
eq "the cases leave no stub behind for the blocks after this one" "|||" "$([ "$(command -v gh 2>/dev/null)" != gh ] || echo gh)|$(command -v pr_rollup 2>/dev/null)|$(command -v gather_look 2>/dev/null)|$(command -v gl_case 2>/dev/null)"
eq "the row says when the run started and how many are in it" "Full run started at 2:14 PM with 3 changes in it" "$(gather_row 3 '2:14 PM')"
eq "one change reads as one" "Full run started at 2:14 PM with 1 change in it" "$(gather_row 1 '2:14 PM')"
eq "green never asks this, and reads as done either way" "done" "$(batch_cancel_step green 0 2)"
eq "the batch only retries a pure stoppage, never a real failure" "1" "$(grep -c 'batch_cancel_step "$1" "\$batch_cancel_tries"' "$root/templates/scripts/ci/queue/gather.sh")"
eq "a stopped batch is not halved" "1" "$(grep -c 'not halved' "$mq_all")"
# The round is the batch: the drain batches exactly the running round's pull requests.
. "$root/templates/scripts/ci/queue/round.sh"
rd_fx="$root/tests/fixtures/round"
rd_tab=$(printf '\t')
rd_marker() { round_parse "$(round_marker "$(cat "$rd_fx/$1")")"; }
eq "a round whose units all have pull requests names them" "411 412${rd_tab}0" "$(rd_marker marker-two-built.txt)"
eq "a unit still without a pull request is counted, and held work is not" "411${rd_tab}1" "$(rd_marker marker-one-unbuilt.txt)"
eq "the newest started marker is the running round" "411 412${rd_tab}0" "$(rd_marker markers-two-rounds.txt)"
eq "no started marker is no round" "" "$(rd_marker marker-none.txt)"
rd_pool() { round_pool "$(cat "$rd_fx/$1")" "$2" | cut -f1 | tr '\n' ' '; }
eq "with the round running, its members and every green change are in the pool" "411 412 420 " "$(rd_pool open-members-green.tsv '411 412')"
eq "a member still running its checks never keeps a green change out" "411 412 420 " "$(rd_pool open-one-pending.tsv '411 412')"
# One afternoon a release green at 4:46 PM and a change green at 4:58 PM were
# still open at 5:02 PM though two drains had run: the second left both out for
# the round the drive named, whose two members were still in their checks, and
# its last line said "Nothing is green yet". The drain's rows, as it read them.
eq "a green change outside the running round is in the pool, not left for the round" "424 430 431 433 " "$(rd_pool open-green-outside-round.tsv '430 433')"
eq "so that drain lands both green changes at once" "424 431" "$(drain_candidates "$(round_pool "$(cat "$rd_fx/open-green-outside-round.tsv")" '430 433')" main | tr '\n' ' ' | sed 's/ $//')"
eq "members that are red or in conflict are set aside, so the rest flows" "411 412 420 " "$(rd_pool open-members-set-aside.tsv '411 412')"
eq "a round whose members have all landed narrows nothing" "420 421 " "$(rd_pool open-round-done.tsv '411 412')"
rd_out() { round_outstanding "$(round_pool "$(cat "$rd_fx/$1")" "$2")" "$2" "$3"; }
eq "and the round's members still running are still counted" "2" "$(rd_out open-green-outside-round.tsv '430 433' 0)"
eq "all members green and built: nothing is waited on" "0" "$(rd_out open-members-green.tsv '411 412' 0)"
eq "a member running its checks is waited on" "1" "$(rd_out open-one-pending.tsv '411 412' 0)"
eq "a unit not yet built is waited on beside it" "2" "$(rd_out open-one-pending.tsv '411 412' 1)"
eq "a unit not yet built holds a green member" "1" "$(rd_out open-members-green.tsv '411 412' 1)"
eq "nothing of the round left to land: nothing is waited on" "0" "$(rd_out open-round-done.tsv '411 412' 1)"
eq "one member that goes ahead says its round is still being built" "Landing alone: the rest of its round is still being built." "$(round_alone_line 411 1)"
eq "no line when nothing of the round is outstanding" "" "$(round_alone_line 411 0)"

. "$root/tests/batch-open.sh"

section 'a dispatched run carries every part its change s own run carries'
# Slow, and kept (#5632): jobs' steps are stubbed, and only this proves a sent run and a change's own run choose the same parts.
# For each class of change classify knows, an ordinary change, and a batch's
# full run, a full run asked for and a change held for a person for the
# classes whose answer those change: the parts scripts/ci/dispatched-run.sh
# runs when asked for "needed" are the parts the change's own run on a push
# carries. Two proofs: against the change's own run as the workflow decides
# it (its classify job's own lines run on the merge, then each job whose own
# "if" holds), and against a table written by hand from ci.yml's conditions,
# so a planner that misreads an "if" is not only checked against itself. The
# shipped workflow and this repository's own, each with its own rules. The
# jobs' steps are swapped for a line naming the job, so nothing heavy runs;
# their "if" lines, needs and classify are the workflow's own. One run per
# case, so the block stays short: the planner-against-itself sweep on the
# shipped workflow, the hand tables on both.
eq_root=$(mktemp -d "$root/../.scratch/eq.XXXXXX")
mkdir -p "$eq_root/bin"
cat > "$eq_root/bin/gh" <<'EQGHEOF'
#!/bin/sh
case "$*" in
  *pulls/*)
    n=$(printf '%s' "$*" | sed 's#.*pulls/\([0-9]*\).*#\1#')
    printf '%s\no/r\no/r\nmain\n%s\n%s\nRaised beds\nCloses #1%s\n' "$(cat "$EQ_DIR/heads/$n")" "$EQ_HEAD_REF" "${EQ_LABELS:-}" "$(case "$EQ_HEAD_REF" in batch-*|rush-*) printf '\n<!-- merge-queue:batch -->' ;; esac)"; exit 0 ;;
  *issues/*/labels*)
    printf '%s\n' "${EQ_LABELS:-}" | tr ',' '\n' | grep . ; exit 0 ;;
  *statuses/*)
    st=""; ds=""
    for a in "$@"; do case "$a" in state=*) st=${a#state=} ;; description=*) ds=${a#description=} ;; esac; done
    printf '%s\t%s\n' "$st" "$ds" >> "$EQ_DIR/log"; exit 0 ;;
esac
exit 0
EQGHEOF
chmod +x "$eq_root/bin/gh"
# eq_set WORDS...: the words sorted, one space after each.
eq_set() { printf '%s\n' "$@" | tr ' ' '\n' | grep . | sort | tr '\n' ' '; }

# eq_setup LABEL WORKFLOW SCRIPTS: a fixture origin whose base holds the
# workflow (steps swapped) and the scripts (the quick checks and a part's run
# stubbed to say they ran), one pull request per class.
eq_setup() {
  EQ_DIR="$eq_root/$1"; mkdir -p "$EQ_DIR/seed/.github/workflows" "$EQ_DIR/seed/scripts" "$EQ_DIR/heads"
  awk '
    /^jobs:/ { injobs = 1; print; next }
    injobs && /^  [A-Za-z0-9_-]+:/ { job = $1; sub(/:$/, "", job); skipping = 0; print; next }
    injobs && skipping { if (/^    [A-Za-z]/) skipping = 0; else next }
    injobs && /^    steps:/ && job != "classify" { print; print "      - run: echo \"job " job "\" >> \"$EQ_DIR/ran\""; skipping = 1; next }
    { print }' "$2" > "$EQ_DIR/seed/.github/workflows/ci.yml"
  cp -R "$3" "$EQ_DIR/seed/scripts/ci"
  mv "$EQ_DIR/seed/scripts/ci/test-parts.sh" "$EQ_DIR/seed/scripts/ci/test-parts-real.sh"
  printf '#!/bin/sh\nif [ "$1" = run ]; then echo "test $2" >> "$EQ_DIR/ran"; exit 0; fi\nexec sh "$(dirname "$0")/test-parts-real.sh" "$@"\n' > "$EQ_DIR/seed/scripts/ci/test-parts.sh"
  printf '#!/bin/sh\necho checks >> "$EQ_DIR/ran"\n' > "$EQ_DIR/seed/scripts/ci/checks-local.sh"
  [ ! -f "$EQ_DIR/seed/scripts/ci/gen-shipped-manifest.mjs" ] || mv "$EQ_DIR/seed/scripts/ci/gen-shipped-manifest.mjs" "$EQ_DIR/seed/scripts/ci/gen-shipped-manifest.mjs.off"
  cp "$root/templates/scripts/ci/dispatched-run.sh" "$root/templates/scripts/ci/job-run.mjs" "$root/templates/scripts/ci/job-run-read.mjs" "$EQ_DIR/seed/scripts/ci/"
  # One sample path per class, from its first pattern, and one no class has.
  awk '/^[ \t]*(#|!|$)/ { next } { p = $2; gsub(/\*/, "garden", p); print $1, p }' "$3/classes.txt" > "$EQ_DIR/classes"
  echo "other garden/beds.txt" >> "$EQ_DIR/classes"
  printf '* text=auto eol=lf\n' > "$EQ_DIR/seed/.gitattributes"
  # The dispatched job's copy of main's scripts, made once.
  mkdir -p "$EQ_DIR/line-ci/scripts" && cp -R "$EQ_DIR/seed/scripts/ci" "$EQ_DIR/line-ci/scripts/ci"
  (
    git init -q --bare "$EQ_DIR/origin.git"
    cd "$EQ_DIR/seed" && git init -q -b main . && git config user.email t@example.com && git config user.name t
    echo beds > plan.txt && git add -A && git commit -q -m base && git remote add origin "$EQ_DIR/origin.git" && git push -q origin main
    n=100
    while read -r cls path; do
      n=$((n + 1))
      git checkout -q -b "c$n" main && mkdir -p "$(dirname "$path")" && echo soil > "$path" && git add -A && git commit -q -m "$cls"
      git push -q origin "c$n:refs/pull/$n/head" && git rev-parse HEAD > "$EQ_DIR/heads/$n"
      printf '%s %s %s\n' "$n" "$cls" "$path" >> "$EQ_DIR/prs"
    done < "$EQ_DIR/classes"
    git checkout -q main
    git clone -q "$EQ_DIR/origin.git" "$EQ_DIR/repo"
  ) >/dev/null 2>&1
}
# eq_own PR: the parts the change's own run carries, sorted: its classify
# job's lines run on the merge as GitHub runs them (the merge the dispatched
# run just made, or made here when it made none), then each job whose "if"
# holds. Reads EQ_DIR, EQ_HEAD_REF and EQ_LABELS.
eq_own() {
  (
    cd "$EQ_DIR/repo" || exit 1
    if [ "$(git rev-parse -q --verify HEAD^2 2>/dev/null)" != "$(cat "$EQ_DIR/heads/$1")" ]; then
      git fetch -q origin "+refs/pull/$1/head:refs/own/$1" && git checkout -q --detach origin/main &&
        git -c user.name=t -c user.email=t@example.com merge -q --no-ff --no-edit "refs/own/$1" >/dev/null 2>&1 || exit 1
    fi
    export RUNNER_TEMP="$EQ_DIR" JOB_SHELL='sh -e {0}' JOB_SHA="$(git rev-parse HEAD)" JOB_HEAD_REF="$EQ_HEAD_REF" JOB_LABELS="${EQ_LABELS:-}" JOB_PR="$1" JOB_OUTPUTS="$EQ_DIR/own.out"
    case "$EQ_HEAD_REF" in batch-*|rush-*) export JOB_PR_BODY="<!-- merge-queue:batch -->" ;; *) unset JOB_PR_BODY ;; esac # a batch carries the queue mark in its text (#4327)
    node scripts/ci/job-run.mjs run .github/workflows/ci.yml classify >/dev/null 2>&1 || exit 1
    export JOB_CLASSES="$(sed -n 's/^classes=//p' "$EQ_DIR/own.out")" JOB_FULL="$(sed -n 's/^full=//p' "$EQ_DIR/own.out")" JOB_PARTS="$(sed -n 's/^parts=//p' "$EQ_DIR/own.out")"
    eq_set "$(node scripts/ci/job-run.mjs parts .github/workflows/ci.yml | tr -d '\r' | while read -r kind id; do
      [ "$kind" = needed ] || continue
      case "$id" in tests) printf '%s' "$JOB_PARTS" | tr -d '[]"' | tr ',' ' '; echo ;; *) echo "$id" ;; esac
    done)"
  )
}
# eq_dispatched PR: "CODE|LAST STATE|WHAT ITS STATUS SAYS PASSED|WHAT RAN", the
# last two sorted, as ci.yml's dispatched job runs it from main. A case
# already run (the same change, head and labels) is answered from its first
# run, so the hand tables and the sweep share one run each.
eq_dispatched() {
  eq_key="$EQ_DIR/cache/$1-$EQ_HEAD_REF-$(printf '%s' "${EQ_LABELS:-none}" | tr ':,' '__')"
  if [ -f "$eq_key" ]; then cat "$eq_key"; return; fi
  mkdir -p "$EQ_DIR/cache"
  eq_dispatched_once "$1" > "$eq_key"
  cat "$eq_key"
}
eq_dispatched_once() {
  : > "$EQ_DIR/ran"; : > "$EQ_DIR/log"
  eq_code=0
  (
    set -e
    # A stand-in run is given only what its case names, never what the job running this test was handed: a pull
    # request's own checks job has a BASE of its own, and a sent run has all of these.
    unset BASE HEAD PR PARTS PART RUN_URL
    export PATH="$eq_root/bin:$PATH" RUNNER_TEMP="$EQ_DIR" JOB_SHELL='sh -e {0}' EQ_DIR EQ_HEAD_REF EQ_LABELS DISPATCHED_STATE="$EQ_DIR/state"
    cd "$EQ_DIR/repo" && git checkout -q --detach origin/main
    sh "$EQ_DIR/line-ci/scripts/ci/dispatched-run.sh" "$1" needed >/dev/null 2>&1
  ) || eq_code=$?
  eq_last=$(tail -n 1 "$EQ_DIR/log")
  printf '%s|%s|%s|%s' "$eq_code" "${eq_last%%	*}" "$(eq_set "$(printf '%s' "$eq_last" | sed -n 's/.*Passed: //p')")" "$(eq_set "$(sed 's/^job //; s/^test //' "$EQ_DIR/ran")")"
}
# eq_compare HEAD_REF [CLASS ...]: one line per class (every class when none
# is named) whose dispatched run differs from its own run; nothing when all agree.
eq_compare() {
  EQ_HEAD_REF=$1; shift
  eq_only=" $* "
  while read -r n cls path; do
    [ "$eq_only" = "  " ] || case "$eq_only" in *" $cls "*) ;; *) continue ;; esac
    got=$(eq_dispatched "$n")
    own=$(eq_own "$n") || { echo "$cls ($path): its own run could not be read"; continue; }
    [ "$got" = "0|success|$own|$own" ] || echo "$cls ($path) on $EQ_HEAD_REF: its own run carries $own; the dispatched run: $got"
  done < "$EQ_DIR/prs"
}
# eq_table HEAD_REF TABLE: TABLE is one line per class, "CLASS PART...", the
# parts written by hand from ci.yml's own conditions and classes.txt, so a
# misreading of an "if" by the planner is not checked against itself. One
# line for each class whose dispatched run carries other parts; nothing when
# every line agrees.
eq_table() {
  EQ_HEAD_REF=$1
  printf '%s\n' "$2" | while read -r cls want; do
    [ -n "$cls" ] || continue
    n=$(awk -v c="$cls" '$2 == c { print $1; exit }' "$EQ_DIR/prs")
    [ -n "$n" ] || { echo "$cls: no change of this class"; continue; }
    exp=$(eq_set $want)
    got=$(eq_dispatched "$n" < /dev/null)
    [ "$got" = "0|success|$exp|$exp" ] || echo "$cls on $EQ_HEAD_REF: expected $exp; the dispatched run: $got"
  done
}
# The shipped workflow: every class, an ordinary change, against the change's
# own run as the workflow decides it; and a batch's full run for the classes
# whose full run differs (the app, a path no class has) and one that does not.
eq_setup shipped "$root/templates/.github/workflows/ci.yml" "$root/templates/scripts/ci"
EQ_LABELS=""
eq "the shipped workflow's classes each have a change" "yes" "$([ "$(wc -l < "$EQ_DIR/prs")" -ge 7 ] && echo yes)"
eq "every class, an ordinary change: the dispatched run carries what its own run carries (shipped)" "" "$(eq_compare change)"
eq "a batch's full run: the same (shipped)" "" "$(eq_compare batch-2026-12-10-150000 docs app other)"
# And by hand: the shipped rules name no test parts, so an ordinary change is
# its quick checks; a full run adds the app's build for the app, its tests or
# a path no class has, and the screens for the app or such a path.
eq "the shipped workflow, an ordinary change, by hand" "" "$(eq_table change "ci checks
status checks
specs checks
data checks
tests checks
app checks
docs checks
other checks")"
eq "the shipped workflow, a full run, by hand" "" "$(eq_table batch-2026-12-10-150000 "docs checks
tests checks app
app checks app screens
other checks app screens")"
# This repository's own rules, every class by hand. Its "!own-run" classes run
# their own test parts on an ordinary change; a change to CI itself is a full
# run with the plugin's parts; a path no class has runs every part.
if [ -f "$root/../.github/workflows/ci.yml" ] && [ -d "$root/../scripts/ci" ]; then
  eq_setup repository "$root/../.github/workflows/ci.yml" "$root/../scripts/ci"
  EQ_LABELS=""
  eq_shells="queue-console shell-2 shell-1-4 shell-3 shell-5 shell-6 shell-7"
  eq "this repository, every class, an ordinary change, by hand: its own run is the quick checks and the tests of what it touched (#4989)" "" "$(eq_table change "plugin-code checks $eq_shells
plugin checks $eq_shells
ci checks $eq_shells
scripts checks $eq_shells
design checks
reads checks
reads-plugin checks $eq_shells
status checks
specs checks
data checks
tests checks
service checks packages
core checks packages web
mcp checks packages
cli checks packages
deps checks packages
app checks
docs checks
other checks $eq_shells packages web")"
  eq "this repository, a full run, by hand" "" "$(eq_table batch-2026-12-10-150000 "docs checks
plugin checks $eq_shells
tests checks app
app checks app screens
other checks app screens $eq_shells packages web")"
  EQ_LABELS="ci:full"
  eq "this repository, a full run asked for, by hand" "" "$(eq_table change "app checks app screens")"
  EQ_LABELS="queue:hold"
  eq "this repository, a change held for a person, by hand" "" "$(eq_table change "ci checks $eq_shells
app checks")"
  EQ_LABELS=""
fi
# The answers themselves, by this repository's own rules (when it has them):
# a script alone runs its quick checks; a core change its own test part; the
# app's web package a full run of the app, its build and its screens, and
# held for a person, its quick checks and its web part (a hold stops the full run, never the parts of its own run).
if [ -d "$eq_root/repository/repo" ]; then
  EQ_DIR="$eq_root/repository"; EQ_HEAD_REF=change; EQ_LABELS=""
  eq_pr() { awk -v p="$1" '$3 == p { print $1 }' "$EQ_DIR/prs"; }
  ( cd "$EQ_DIR/seed" && git checkout -q -b web main && mkdir -p packages/web && echo soil > packages/web/garden.ts && git add -A && git commit -q -m web &&
    git push -q origin web:refs/pull/99/head && git rev-parse HEAD > "$EQ_DIR/heads/99" && git checkout -q main ) >/dev/null 2>&1
  eq "a script alone: the quick checks and the plugin tests of what it touched" "0|success|checks queue-console shell-1-4 shell-2 shell-3 shell-5 shell-6 shell-7 |checks queue-console shell-1-4 shell-2 shell-3 shell-5 shell-6 shell-7 " "$(eq_dispatched "$(eq_pr scripts/garden)")"
  eq "a core change: the quick checks, the package tests of what it touched and the web part (the web reads core), the rest run in its batch" "0|success|checks packages web |checks packages web " "$(eq_dispatched "$(eq_pr packages/core/garden)")"
  eq "the web package: the quick checks and its web part, its app and screens run in its batch" "0|success|checks web |checks web " "$(eq_dispatched 99)"
  eq "and the web package's own run carries the same" "checks web " "$(eq_own 99)"
  EQ_LABELS="queue:hold"
  eq "the web package held for a person: its quick checks and its web part, as its own run" "0|success|checks web |checks web |checks web " "$(eq_dispatched 99)|$(eq_own 99)"
fi
mv "$eq_root" "$eq_root.done"

section 'one drain can be tried on another machine before the setting changes'
# queue-drain.yml: a start by hand can name the machine for that one drain, the setting stays, and the batch's private
# package installs on a machine new to the queue (Maya's rooftop-garden app).
od_f=$root/templates/.github/workflows/queue-drain.yml
od_has() { sed '/^  rehearse:/,$d' "$od_f" | grep -cF -- "$1"; }
eq "a start by hand takes the machine's label" "1" "$(od_has '      runs_on:')"
eq "naming one runs that drain there and never the Windows job too" "1 1 1" \
  "$(od_has "(inputs.runs_on != '' || (vars.QUEUE_RUNS_ON != '' && !contains(vars.QUEUE_RUNS_ON, 'windows')))") $(od_has "runs-on: \${{ inputs.runs_on || startsWith(vars.QUEUE_RUNS_ON") $(od_has "if: \${{ !inputs.runs_on && (vars.QUEUE_RUNS_ON")"
eq "the packages token is given to the drain's own step, the check of the place and the rehearsal's, and no other place" "2 3" \
  "$(od_has 'QUEUE_PACKAGES_TOKEN: ${{ secrets.GH_PACKAGES_TOKEN }}') $(grep -cF 'secrets.GH_PACKAGES_TOKEN' "$od_f")"
od_run=$(grep -F 'export GH_PACKAGES_TOKEN="$QUEUE_PACKAGES_TOKEN"' "$od_f" | sed 's/^ *//')
eq "with no such secret the machine's own setting stays" "mine theirs" \
  "$( (GH_PACKAGES_TOKEN=mine QUEUE_PACKAGES_TOKEN=; eval "$od_run"; echo "$GH_PACKAGES_TOKEN") ) $( (GH_PACKAGES_TOKEN=mine QUEUE_PACKAGES_TOKEN=theirs; eval "$od_run"; echo "$GH_PACKAGES_TOKEN") )"
eq "the repository's workflow and the template are the same" "same" "$(cmp -s "$root/../.github/workflows/queue-drain.yml" "$od_f" && echo same)"

# A run a person starts waits in a line of its own, so the project's triggers never replace it.
od_ev() { node "$root/tests/runs-on-eval.js" "$od_f" "$@"; }
eq "the triggered drains share one line; a run for another machine and a rehearsal have their own" "queue-drain queue-drain queue-drain-by-hand queue-rehearsal-1 queue-rehearsal-1" \
  "$(od_ev concurrency group workflow_run) $(od_ev concurrency group workflow_dispatch) $(od_ev concurrency group workflow_dispatch inputs.runs_on=linux-build) $(od_ev concurrency group workflow_dispatch inputs.rehearse=main) $(od_ev concurrency group workflow_dispatch inputs.rehearse=main inputs.runs_on=linux-build)"
od_jobs=$(sed -n '/^  rehearse:/,$p' "$od_f")
eq "the rehearsal's jobs may only read: no write, no identity token" "4 0" "$(printf '%s\n' "$od_jobs" | grep -c ': read$') $(printf '%s\n' "$od_jobs" | grep -c ': write$')"
eq "a rehearsal is never a drain: both drain jobs stand aside for it" "2" "$(grep -c '^    if: .*&& !inputs.rehearse && ' "$od_f")"

# The rehearsal itself, on Maya's rooftop-garden app: main, and main with an open change, leaving GitHub's copy as it was.
od_dir=$(mktemp -d "$root/../.scratch/od.XXXXXX"); mkdir -p "$od_dir/bin"
od_g() { git -C "$od_dir/work" -c user.name=maya -c user.email=maya@example.invalid "$@" >/dev/null 2>&1; }
git init -q --bare "$od_dir/origin.git"; git clone -q "$od_dir/origin.git" "$od_dir/work" 2>/dev/null
printf '{"name":"rooftop-garden"}\n' > "$od_dir/work/package.json"; printf '{}\n' > "$od_dir/work/package-lock.json"; printf 'beds\n' > "$od_dir/work/beds.txt"
printf '@maya:registry=https://packages.example.invalid\n' > "$od_dir/work/.npmrc"
printf '{"node_modules/@maya/soil-sensor": {}}\n' > "$od_dir/work/package-lock.json"
od_g add -A; od_g commit -qm garden; od_g push -q origin HEAD:main
od_g checkout -qb change; printf 'herbs\n' > "$od_dir/work/herbs.txt"; od_g add -A; od_g commit -qm herbs; od_g push -q origin HEAD:refs/pull/7/head; od_g checkout -q main
cat > "$od_dir/bin/gh" <<'ODGH'
#!/bin/sh
case "$*" in
  *pulls/7*) echo "open maya/garden" ;;
  *pulls/8*) echo "open someone/else" ;;
  *) echo "closed maya/garden" ;;
esac
ODGH
cat > "$od_dir/install.sh" <<'ODIN'
mkdir -p node_modules/beds && : > node_modules/beds/package.json
[ -n "$OD_NO_PRIVATE" ] || { mkdir -p node_modules/@maya/soil-sensor && : > node_modules/@maya/soil-sensor/package.json; }
[ -n "$OD_NO_STORE" ] || { mkdir -p "$npm_config_cache" && : > "$npm_config_cache/beds.tgz"; }
[ -z "$OD_PROGRESS" ] || echo "Progress: resolved 2, $OD_PROGRESS, added 2, done"
echo "cache=${npm_config_cache##*/} token=${GH_TOKEN:-none} prompt=${COREPACK_ENABLE_DOWNLOAD_PROMPT:-unset}" >> "$OD_SEEN"
ODIN
cat > "$od_dir/check.sh" <<'ODTC'
if [ -f herbs.txt ]; then echo herbs >> "$OD_SEEN"; else echo no-herbs >> "$OD_SEEN"; fi
[ -z "$OD_RED" ]
ODTC
chmod +x "$od_dir/bin/gh"
od_re() { (cd "$od_dir/work" && PATH="$od_dir/bin:$PATH" GH_REPO=maya/garden GH_TOKEN=t RUNNER_TEMP="$od_dir" OD_SEEN="$od_dir/seen" \
  QUEUE_INSTALL_COMMAND="sh '$od_dir/install.sh'" QUEUE_TYPECHECK_COMMAND="sh '$od_dir/check.sh'" sh "$root/templates/scripts/ci/queue/rehearse.sh" "$1" 2>&1); }
od_refs=$(git -C "$od_dir/origin.git" for-each-ref)
: > "$od_dir/seen"; od_out=$(od_re main); od_rc=$?
eq "main alone: packages fetched into an empty cache with no GitHub sign-in, and the type-check run" "0 cache=npm token=none prompt=0;no-herbs; 1" "$od_rc $(tr '\n' ';' < "$od_dir/seen") $(printf '%s\n' "$od_out" | grep -c '^Rehearsal passed: .* main\.$')"
: > "$od_dir/seen"; od_out=$(od_re '#7'); od_rc=$?
eq "with an open change merged in, the type-check sees it" "0 cache=npm token=none prompt=0;herbs; 1" "$od_rc $(tr '\n' ';' < "$od_dir/seen") $(printf '%s\n' "$od_out" | grep -c 'main with #7 merged in')"
od_out=$(od_re main)
eq "it says the packages came through the empty store, names the private one, and prints no stray error" "1 1 0" \
  "$(printf '%s\n' "$od_out" | grep -c '^Installed 2 package(s) through an empty store') $(printf '%s\n' "$od_out" | grep -c 'private package @maya/soil-sensor was among them') $(printf '%s\n' "$od_out" | grep -ci 'cannot open\|no such file')"
od_out=$(OD_PROGRESS='reused 0, downloaded 2'; export OD_PROGRESS; od_re main); od_rc=$?
eq "where the package manager counts its fetch, the line says that number" "0 1" "$od_rc $(printf '%s\n' "$od_out" | grep -c '^Fetched 2 package(s) into an empty store')"
od_out=$(OD_PROGRESS='reused 2, downloaded 0'; export OD_PROGRESS; od_re main); od_rc=$?
eq "a package reused from a store fails the rehearsal" "1 1" "$od_rc $(printf '%s\n' "$od_out" | grep -c 'were reused from a store')"
od_out=$(OD_NO_STORE=1; export OD_NO_STORE; od_re main); od_rc=$?
eq "an install that leaves the empty store untouched fails it" "1 1" "$od_rc $(printf '%s\n' "$od_out" | grep -c 'nothing was written to the rehearsal')"
od_out=$(OD_NO_PRIVATE=1; export OD_NO_PRIVATE; od_re main); od_rc=$?
eq "a private package the lockfile names and the install left out fails it" "1 1" "$od_rc $(printf '%s\n' "$od_out" | grep -c '@maya/soil-sensor is named by the lockfile and was not installed')"
od_out=$(OD_RED=1; export OD_RED; od_re main); od_rc=$?
eq "a red type-check fails the rehearsal and says so" "1 1" "$od_rc $(printf '%s\n' "$od_out" | grep -c 'the type-check went red')"
eq "a change from another repository, a closed one and a made-up word are refused" "1 1 1" \
  "$(od_re 8 | grep -c 'from another repository') $(od_re 9 | grep -c 'not an open change') $(od_re 'main; ls' | grep -c 'say "main"')"
eq "nothing is pushed, no ref is left in the checkout, and its temporary folder is gone" "same 0 0" \
  "$([ "$(git -C "$od_dir/origin.git" for-each-ref)" = "$od_refs" ] && echo same) $(git -C "$od_dir/work" for-each-ref refs/rehearsal | grep -c .) $(ls -d "$od_dir"/rehearsal.* 2>/dev/null | grep -c .)"
# The place alone, after a landing step failed there: GitHub's main whatever the checkout is on, and no type-check.
od_g checkout -q change; : > "$od_dir/seen"; od_out=$(OD_RED=1; export OD_RED; od_re place); od_rc=$?; od_g checkout -q main
eq "the place check installs main's packages, leaves a branch and the type-check out, and passes" "0 cache=npm token=none prompt=0; 1" \
  "$od_rc $(tr '\n' ';' < "$od_dir/seen") $(printf '%s\n' "$od_out" | grep -c '^The place can fetch the code and install the packages')"
od_out=$(OD_NO_PRIVATE=1; export OD_NO_PRIVATE; od_re place); od_rc=$?
eq "a place that cannot install fails it" "1 1" "$od_rc $(printf '%s\n' "$od_out" | grep -c '^Rehearsal failed')"
od_out=$(REHEARSE_BRANCH=gone; export REHEARSE_BRANCH; od_re place); od_rc=$?
eq "a place that cannot fetch the code fails it" "1 1" "$od_rc $(printf '%s\n' "$od_out" | grep -c 'the code could not be fetched')"
od_step=$(grep -A 2 -F 'name: Check the faster place after the landing step failed' "$od_f")
eq "the drain asks the place only after its own landing step failed, on the Linux place it was moved to" "1 1" \
  "$(printf '%s\n' "$od_step" | grep -cF "failure() && steps.drain.outcome == 'failure' && runner.os == 'Linux' && vars.QUEUE_RUNS_ON == 'linux-landing'") $(grep -cF 'rehearse.sh place' "$od_f")"
eq "SipNShip reads that step by the name the workflow gives it" "1" "$(grep -cF 'PLACE_CHECK_STEP = "Check the faster place after the landing step failed"' "$root/../packages/core/src/queue-place.ts")"
eq "the script and its copy here are the same" "same" "$(cmp -s "$root/templates/scripts/ci/queue/rehearse.sh" "$root/../scripts/ci/queue/rehearse.sh" && echo same)"
rm -rf "$od_dir"
unset od_dir od_jobs od_refs od_out od_rc od_step
unset -f od_ev od_g od_re

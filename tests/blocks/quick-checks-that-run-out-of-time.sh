section 'quick checks that run out of time'
# The half of the quick checks that is about the allowance: a step that runs out of time, where the allowance comes from,
# and what a second try keeps. Its own block, so each stays near a minute; it has the same small repository of Maya's
# rooftop-garden app as "quick checks before a push".
# The caller's own settings (a plugin root, an allowance) are none of this block's business: it sets what it reads.
qc_env_root=${CLAUDE_PLUGIN_ROOT-__unset}; qc_env_secs=${CHECKS_LOCAL_SECONDS-__unset}; unset CLAUDE_PLUGIN_ROOT CHECKS_LOCAL_SECONDS CHECKS_LOCAL_NOCACHE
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
# A check that runs out of time is not a failure: named apart, and the push goes on. Two stand-in steps, a quick one
# and a slow one that finishes only when the test creates .scratch/go (it gives up after ten minutes, so it never lingers
# if a test forgets). No check here races the clock: a step that must run out of time never finishes by itself, however
# slow the machine, and one that must finish does so the moment the file exists.
mkdir -p "$qc/.scratch"
qc_slow_step() {
  printf '#!/bin/sh\nd=$(dirname "$0")/../../.scratch\ni=0\nwhile [ ! -f "$d/go" ] && [ "$i" -lt 600 ]; do sleep 1; i=$((i + 1)); done\necho watered >> "$d/slow-runs"\n' > "$qc/scripts/ci/slow.sh"
}
printf '#!/bin/sh\nsleep "${QC_LATE:-0}"\necho watered >> "$(dirname "$0")/../../.scratch/quick-runs"\n' > "$qc/scripts/ci/quick.sh"
qc_slow_step
printf 'name: CI\njobs:\n  checks:\n    runs-on: x\n    steps:\n      - name: Quick step\n        run: sh scripts/ci/quick.sh\n      - name: Slow step\n        run: sh scripts/ci/slow.sh\n' > "$qc/.github/workflows/ci.yml"
# The allowance is over the quick step too, so two real seconds would run out before it on a busy machine (#5622). Where a check reads which
# step ran out, the clock is a stand-in: "date +%s" stands still until a step has its result, so the quick step is never raced, and from then
# on each reading is 100 s later, so the allowance is spent for the step still running. QC_LATE makes the quick step late.
qc_clock=$(mktemp -d); mkdir -p "$qc_clock/bin" "$qc_clock/tmp"
qc_date=$(command -v date)
cat > "$qc_clock/bin/date" <<'QCEOF'
#!/bin/sh
[ "$*" = +%s ] || exec "$QC_DATE" "$@"
[ -s "$QC_CLOCK/start" ] || "$QC_DATE" +%s > "$QC_CLOCK/start"
read -r t < "$QC_CLOCK/start"
for f in "$QC_CLOCK"/tmp/checks-local.*/*.rc; do
  [ -f "$f" ] || continue
  echo tick >> "$QC_CLOCK/ticks"; t=$((t + 100 * $(wc -l < "$QC_CLOCK/ticks"))); break
done
echo "$t"
QCEOF
chmod +x "$qc_clock/bin/date"
# qc_held COMMAND...: the command under that clock, its steps' folder where the clock looks.
qc_held() { rm -f "$qc_clock/start" "$qc_clock/ticks"; (QC_CLOCK=$qc_clock QC_DATE=$qc_date TMPDIR=$qc_clock/tmp PATH=$qc_clock/bin:$PATH; export QC_CLOCK QC_DATE TMPDIR PATH; "$@"); }
rm -f "$qc/.scratch/checks-local-passed.txt" "$qc/.scratch/quick-runs" "$qc/.scratch/slow-runs" "$qc/.scratch/go"
qc_slow=$(cd "$qc" && git checkout -q fine && qc_held env QC_LATE=3 CHECKS_LOCAL_SECONDS=2 CHECKS_LOCAL_NOCACHE=1 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?")
eq "steps that ran out of time are named as not a failure, in their own lines" "yes" "$(printf '%s\n' "$qc_slow" | grep -q '^Did not finish in 2 s (not a failure): Slow step' && echo yes)"
eq "and are never listed as failed, but say the change was not checked (exit 3)" "0 1" "$(printf '%s\n' "$qc_slow" | grep -c '^Failed: ') $(printf '%s\n' "$qc_slow" | grep -c '^Not checked: ')"
eq "the run exits 3 for a timeout" "3" "$(printf '%s\n' "$qc_slow" | sed -n 's/^rc=//p')"
qc_hold=$(CHECKS_LOCAL_SECONDS=2 CHECKS_LOCAL_NOCACHE=1 qc_push fine)
eq "the hook refuses a push whose checks ran out of time, saying it was not checked" "rc=2 1" "$(printf '%s\n' "$qc_hold" | head -n 1) $(printf '%s\n' "$qc_hold" | grep -c 'so this change was not checked')"
eq "the old wording for a timeout is gone" "0" "$(printf '%s\n' "$qc_slow" | grep -c 'still running after')"
# A slow machine never blocks a push (#3905): the allowance is read from the project's settings file, every
# step that passed is kept for a second try, and the refusal names the place to set it.
mkdir -p "$qc/.claude"
printf '{\n  "env": {\n    "CHECKS_LOCAL_SECONDS": "2"\n  }\n}\n' > "$qc/.claude/settings.local.json"
qc_set=$(cd "$qc" && env -u CHECKS_LOCAL_SECONDS CHECKS_LOCAL_NOCACHE=1 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?")
eq "the allowance is read from the project's settings file when the environment has none" "yes 3" "$(printf '%s\n' "$qc_set" | grep -q '^Did not finish in 2 s' && echo yes) $(printf '%s\n' "$qc_set" | sed -n 's/^rc=//p')"
eq "and the run names the file to change, with no restart" "1" "$(printf '%s\n' "$qc_set" | grep -c 'under "env" in .claude/settings.local.json (read at the next push, no restart)')"
mv "$qc/.claude/settings.local.json" "$qc/.claude/settings.json"
qc_set=$(cd "$qc" && env -u CHECKS_LOCAL_SECONDS CHECKS_LOCAL_NOCACHE=1 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?")
eq "the shared settings file is read too, and the refusal says the allowance came from it" "3 1" "$(printf '%s\n' "$qc_set" | sed -n 's/^rc=//p') $(printf '%s
' "$qc_set" | grep -c "The allowance came from .claude/settings.json;")"
rm -f "$qc/.claude/settings.json"
eq "the hook's refusal for a timeout says the steps that passed are kept" "1" "$(printf '%s\n' "$qc_hold" | grep -c "Push again: the steps that passed are kept")"
eq "and the push guard is allowed long enough to wait for it" "yes" "$(awk '/pre-bash/ { f = 1 } f && /"timeout"/ { gsub(/[^0-9]/, "", $0); print ($0 + 0 >= 300) ? "yes" : "no"; exit }' "$root/hooks/hooks.json")"
eq "the limit the hook records, and its note, are the one hooks.json gives" "yes yes" "$(h=$(awk '/pre-bash/ { f = 1 } f && /"timeout"/ { gsub(/[^0-9]/, "", $0); print $0 + 0; exit }' "$root/hooks/hooks.json"); grep -q "\['require-local-checks', $h," "$root/hooks/node/checks.js" && echo yes) $(h=$(awk '/pre-bash/ { f = 1 } f && /"timeout"/ { gsub(/[^0-9]/, "", $0); print $0 + 0; exit }' "$root/hooks/hooks.json"); grep -q "^| require-local-checks | $h s" "$root/docs/hook-timeouts.md" && echo yes)"
# The allowance is a whole positive number; anything else is the default, and a huge one is cut to what fits.
qc_lib="$qc/scripts/ci/checks-local-lib.sh"
qc_b() { (. "$qc_lib"; CHECKS_LOCAL_SECONDS="$1" checks_budget "$qc"); }
eq "an allowance that is not a whole positive number is the default" "300 300 300 300 300" "$(qc_b 10m) $(qc_b 0) $(qc_b -5) $(qc_b 2.5) $(qc_b 00)"
eq "a whole number is itself, however it is written" "7 600" "$(qc_b 007) $(qc_b 600)"
eq "a huge one is read as a number, not as text" "999999999" "$(qc_b 99999999999999999999)"
printf '{"env": {"CHECKS_LOCAL_SECONDS": "10m"}}\n' > "$qc/.claude/settings.json"
eq "a settings file's '10m' is the default too" "300" "$(env -u CHECKS_LOCAL_SECONDS sh -c '. "$1"; checks_budget "$2"' x "$qc_lib" "$qc")"
rm -f "$qc/.claude/settings.json"
qc_fake=$(mktemp -d); mkdir -p "$qc_fake/hooks" "$qc_fake/old"
printf '{"hooks": {"PreToolUse": [{"hooks": [{"command": "sh hook-node.sh pre-bash", "timeout": 65}]}]}}\n' > "$qc_fake/hooks/hooks.json"
eq "the run keeps a minute inside the limit hooks.json gives, a hook's own 90 s when it cannot be read, and no limit by hand" "5 30 3600" "$(CLAUDE_PLUGIN_ROOT=$qc_fake sh -c '. "$1"; checks_limit' x "$qc_lib") $(CLAUDE_PLUGIN_ROOT=$qc_fake/old sh -c '. "$1"; checks_limit' x "$qc_lib") $(env -u CLAUDE_PLUGIN_ROOT sh -c '. "$1"; checks_limit' x "$qc_lib")"
eq "the helpers end cleanly under set -e" "0" "$(sh -e -c '. "$1"; checks_kill 99999999; checks_budget "$2" >/dev/null; checks_limit >/dev/null' x "$qc_lib" "$qc" >/dev/null 2>&1; echo $?)"
# A step that never finishes: whatever the allowance, the run ends by itself with a refusal inside the limit,
# on the clock, and the step's own children are ended with it.
printf '#!/bin/sh\nsleep 600 &\necho $! > "$(dirname "$0")/../../.scratch/kid-pid"\nwait\n' > "$qc/scripts/ci/kids.sh"
printf 'name: CI\njobs:\n  checks:\n    runs-on: x\n    steps:\n      - name: Never finishes\n        run: sh scripts/ci/kids.sh\n' > "$qc/.github/workflows/ci.yml"
for qc_v in 99999999999999 10m 0 -5; do
  rm -f "$qc/.scratch/checks-local-passed.txt" "$qc/.scratch/kid-pid"
  qc_end=$(cd "$qc" && CLAUDE_PLUGIN_ROOT=$qc_fake CHECKS_LOCAL_SECONDS=$qc_v CHECKS_LOCAL_NOCACHE=1 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?")
  qc_kid=$(cat "$qc/.scratch/kid-pid" 2>/dev/null)
  # The end of a child is waited for, not read at once: the run's own return and the child's last moment are two events, and on a busy
  # machine the second comes after the first (#5618). It stops waiting when the child is gone (no count of seconds is asserted).
  qc_n=0; while [ -n "$qc_kid" ] && kill -0 "$qc_kid" 2>/dev/null && [ "$qc_n" -lt 150 ]; do sleep 0.2; qc_n=$((qc_n + 1)); done
  qc_alive=no; [ -z "$qc_kid" ] || ! kill -0 "$qc_kid" 2>/dev/null || qc_alive=yes
  eq "an allowance of '$qc_v' ends in a refusal, never a pass, once the limit the hook gives (5 s here) is spent" "3 0" "$(printf '%s\n' "$qc_end" | sed -n 's/^rc=//p') $(printf '%s\n' "$qc_end" | grep -c '^Quick checks passed')"
  eq "and the step's own child is ended with it ('$qc_v')" "no" "$qc_alive"
done
eq "a cut allowance says it is cut, and names the longest a push can wait" "1" "$(printf '%s\n' "$qc_end" | grep -c 'This is the longest a push can wait here: 5 s')"
qc_huge=$(CLAUDE_PLUGIN_ROOT=$qc_fake CHECKS_LOCAL_SECONDS=99999999999999 CHECKS_LOCAL_NOCACHE=1 qc_push fine)
eq "through the hook a huge allowance still refuses the push, saying it was not checked" "rc=2 1" "$(printf '%s\n' "$qc_huge" | head -n 1) $(printf '%s\n' "$qc_huge" | grep -c 'so this change was not checked')"
kill "$(cat "$qc/.scratch/kid-pid" 2>/dev/null)" 2>/dev/null
# Two steps, one quick and one slow: the first try gives up on the slow one, the second runs only that one.
printf '#!/bin/sh\nsleep "${QC_LATE:-0}"\necho watered >> "$(dirname "$0")/../../.scratch/quick-runs"\n' > "$qc/scripts/ci/quick.sh"
qc_slow_step
printf 'name: CI\njobs:\n  checks:\n    runs-on: x\n    steps:\n      - name: Quick step\n        run: sh scripts/ci/quick.sh\n      - name: Slow step\n        run: sh scripts/ci/slow.sh\n' > "$qc/.github/workflows/ci.yml"
rm -f "$qc/.scratch/checks-local-passed.txt" "$qc/.scratch/quick-runs" "$qc/.scratch/slow-runs" "$qc/.scratch/go"
qc_one=$(cd "$qc" && qc_held env QC_LATE=3 CHECKS_LOCAL_SECONDS=2 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?")
eq "a step that outlasts the allowance is named, and the quick one passed" "yes 3" "$(printf '%s\n' "$qc_one" | grep -q '^Did not finish in 2 s (not a failure): Slow step' && echo yes) $(printf '%s\n' "$qc_one" | sed -n 's/^rc=//p')"
touch "$qc/.scratch/go"
qc_two=$(cd "$qc" && CHECKS_LOCAL_SECONDS=30 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?")
eq "a second try runs only the step that did not finish, and passes" "0 1 1" "$(printf '%s\n' "$qc_two" | sed -n 's/^rc=//p') $(wc -l < "$qc/.scratch/quick-runs" | tr -d ' ') $(printf '%s\n' "$qc_two" | grep -c '1 steps passed on the earlier try')"
eq "and counts both steps as passed" "1" "$(printf '%s\n' "$qc_two" | grep -c 'Quick checks passed: 2 steps')"
# A pass is kept for a few minutes, and only while main stands.
qc_age() { awk -F'\t' -v OFS='\t' 'NF == 2 { $1 = $1 - 3600 } { print }' "$qc/.scratch/checks-local-passed.txt" > "$qc/.scratch/aged" && mv "$qc/.scratch/aged" "$qc/.scratch/checks-local-passed.txt"; }
qc_again() { (cd "$qc" && CHECKS_LOCAL_SECONDS=30 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1); }
qc_again >/dev/null; rm -f "$qc/.scratch/quick-runs"; qc_again >/dev/null
eq "a pass of a few moments ago is kept" "no" "$([ -f "$qc/.scratch/quick-runs" ] && echo yes || echo no)"
qc_age; qc_again >/dev/null
eq "a pass from an hour ago is run again" "1" "$(wc -l < "$qc/.scratch/quick-runs" | tr -d ' ')"
rm -f "$qc/.scratch/quick-runs"
(cd "$qc" && git update-ref refs/remotes/origin/main "$(git commit-tree 'main^{tree}' -p main -m 'main moved')") >/dev/null 2>&1
qc_again >/dev/null
eq "and once main has moved it is run again" "1" "$(wc -l < "$qc/.scratch/quick-runs" | tr -d ' ')"
(cd "$qc" && git update-ref -d refs/remotes/origin/main) >/dev/null 2>&1
# Ending a run that ran out of time: one call ends all the steps still running together, and no finished one.
qc_end_dir=$(mktemp -d); for qc_i in 1 2 3; do echo "99999990$qc_i" > "$qc_end_dir/$qc_i.pid"; done; echo 0 > "$qc_end_dir/2.rc"
eq "the steps still running are ended in one go, and only those" "999999901 999999903" "$(sh -c '. "$1"; checks_kill() { echo "$*"; }; checks_end "$2" 1 3' x "$qc_lib" "$qc_end_dir")"
rm -rf "$qc_end_dir"
# Under an older push guard, the refusal says the way through.
eq "a guard that stops early says to run the checks by hand, then push" "1" "$(printf '%s\n' "$qc_end" | grep -c 'Run "CHECKS_LOCAL_SECONDS=3000 sh scripts/ci/checks-local.sh" yourself')"
# The guard's own bound: a script that never ends by itself is refused, never let through, by both hooks alike.
cp "$qc/scripts/ci/checks-local.sh" "$qc/.scratch/checks-local.keep"; printf '#!/bin/sh\nsleep 600\n' > "$qc/scripts/ci/checks-local.sh"
qc_bound=$(SIPNSHIP_PUSH_BOUND=3 qc_push fine)
eq "the hook ends a script that does not end, and refuses the push as not checked" "rc=2 1" "$(printf '%s\n' "$qc_bound" | head -n 1) $(printf '%s\n' "$qc_bound" | grep -c 'did not end by themselves inside the time the push guard has (3 s)')"
qc_node=$(printf '{"command":"git push origin fine","cwd":"%s"}' "$qc" | SIPNSHIP_PUSH_BOUND=3 HOOK_LOG=0 node "$root/hooks/node/run.js" pre-bash --only require-local-checks 2>&1; echo "rc=$?")
eq "and the Node program refuses it in the same words" "rc=2 $(printf '%s\n' "$qc_bound" | sed 1d)" "$(printf '%s\n' "$qc_node" | sed -n '$p') $(printf '%s\n' "$qc_node" | sed '$d')"
cp "$qc/.scratch/checks-local.keep" "$qc/scripts/ci/checks-local.sh"
# The thirty-second line for a long step, and a new commit starting afresh, are in the block "quick checks name a long step",
# which waits that long by the real clock and so has a part of its own.
[ "$qc_env_root" = __unset ] || export CLAUDE_PLUGIN_ROOT=$qc_env_root
[ "$qc_env_secs" = __unset ] || export CHECKS_LOCAL_SECONDS=$qc_env_secs

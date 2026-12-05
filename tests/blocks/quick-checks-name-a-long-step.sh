section 'quick checks name a long step'
# A step that is still running after thirty seconds is named, once, and a new commit is a new try. The first needs
# thirty real seconds, which is why it has a block of its own. It races nothing: the step finishes only when the test
# creates .scratch/go, and the test does that when the line has appeared (it gives up waiting after two minutes, and
# the step after ten, so nothing is left running). Nothing here reads the seconds the line gives beyond "thirty or more":
# a busy build machine takes a turn of the wait longer than a quiet one.
ql_env_root=${CLAUDE_PLUGIN_ROOT-__unset}; ql_env_secs=${CHECKS_LOCAL_SECONDS-__unset}; unset CLAUDE_PLUGIN_ROOT CHECKS_LOCAL_SECONDS CHECKS_LOCAL_NOCACHE
ql=$(mktemp -d)
(
  cd "$ql" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p .github/workflows scripts/ci .scratch
  cp "$root/templates/scripts/ci/checks-local.sh" "$root/templates/scripts/ci/checks-local-lib.sh" scripts/ci/
  printf '.scratch/\n' > .gitignore
  printf '#!/bin/sh\nd=$(dirname "$0")/../../.scratch\ni=0\nwhile [ ! -f "$d/go" ] && [ "$i" -lt 600 ]; do sleep 1; i=$((i + 1)); done\n' > scripts/ci/slow.sh
  printf 'name: CI\njobs:\n  checks:\n    runs-on: x\n    steps:\n      - name: Slow step\n        run: sh scripts/ci/slow.sh\n' > .github/workflows/ci.yml
  git add -A && git commit -q -m base
) >/dev/null 2>&1
(cd "$ql" && CHECKS_LOCAL_SECONDS=300 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh > .scratch/beat.out 2>&1 &)
ql_i=0
while [ "$ql_i" -lt 120 ] && ! grep -q '^Still running after' "$ql/.scratch/beat.out" 2>/dev/null; do sleep 1; ql_i=$((ql_i + 1)); done
ql_beat=$(cat "$ql/.scratch/beat.out" 2>/dev/null)
: > "$ql/.scratch/go"
ql_i=0
while [ "$ql_i" -lt 150 ] && ! grep -q '^Quick checks passed' "$ql/.scratch/beat.out" 2>/dev/null; do sleep 1; ql_i=$((ql_i + 1)); done
eq "a line says which step is still running, with the allowance" "1" "$(printf '%s\n' "$ql_beat" | grep -cE '^Still running after [3-9][0-9] s \(the allowance is 300 s\): Slow step')"
eq "and the step, let go by the test, passes" "1" "$(grep -c '^Quick checks passed: 1 steps' "$ql/.scratch/beat.out")"
# A new commit is a new try: nothing is kept from the old one.
(cd "$ql" && printf 'bed\n' > beds.txt && git add -A >/dev/null 2>&1; git commit -qm more >/dev/null 2>&1) || true
ql_new=$(cd "$ql" && CHECKS_LOCAL_SECONDS=300 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1)
eq "after a new commit every step runs again" "0" "$(printf '%s\n' "$ql_new" | grep -c 'passed on the earlier try')"
# The line names the allowance the steps were given, never the deadline less the wait's own start, which is a second short
# whenever the clock turns between the two readings (it did, on a busy build machine). A stand-in clock that moves 100 s a
# reading makes that happen every time: the steps were given 300 s, and the deadline is 290 s after the wait starts.
ql_clock=$(mktemp -d)
printf '#!/bin/sh\nn=$(cat "%s/now" 2>/dev/null || echo 900)\nn=$((n + 100))\necho "$n" > "%s/now"\necho "$n"\n' "$ql_clock" "$ql_clock" > "$ql_clock/date"
chmod +x "$ql_clock/date"; mkdir -p "$ql_clock/tmp"; printf 'Slow step\n' > "$ql_clock/tmp/1.name"
ql_said=$(PATH="$ql_clock:$PATH" sh -c '. "$1"; checks_wait "$2" 1 1 "" 1290 300' x "$root/templates/scripts/ci/checks-local-lib.sh" "$ql_clock/tmp" 2>&1)
eq "the line names the allowance given, however the clock turned before the wait began" "Still running after 100 s (the allowance is 300 s): Slow step" "$(printf '%s\n' "$ql_said" | sed -n 1p)"
[ "$ql_env_root" = __unset ] || export CLAUDE_PLUGIN_ROOT=$ql_env_root
[ "$ql_env_secs" = __unset ] || export CHECKS_LOCAL_SECONDS=$ql_env_secs

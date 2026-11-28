#!/bin/sh
# Builds a throwaway project for the queue's one-at-a-time landing, run the way a
# drain runs it: a bare origin, Maya's rooftop-garden app on main with the queue's
# scripts, one change on its own branch that main has moved past, and a stand-in
# for gh (gh) that answers as GitHub would for a change that is green.
#
# Usage: sh build.sh ROOT TEMPLATES FLAKY
#   ROOT       the folder to build in (made new)
#   TEMPLATES  the folder holding scripts/ci to copy as the project's own
#   FLAKY      a flaky-test record to leave in the project, or nothing
set -e
root=$1; tpl=$2; flaky=${3:-}
here=$(cd "$(dirname "$0")" && pwd)
rm -rf "$root"; mkdir -p "$root/bin"
git init -q --bare -b main "$root/origin.git"
git clone -q "$root/origin.git" "$root/r" 2>/dev/null
cd "$root/r"
git config user.email maya@example.com; git config user.name Maya; git config core.autocrlf false
mkdir -p scripts/ci .claude .scratch/queue
cp -r "$tpl/scripts/ci/." scripts/ci/
[ -z "$flaky" ] || cp "$flaky" .scratch/queue/flaky.tsv
printf '.scratch/\n' > .gitignore
echo "watering schedule" > garden.txt
git add -A; git commit -q -m "the rooftop garden"; git push -q origin HEAD:main
git checkout -q -b water-timer
echo "timer" > timer.txt; git add -A; git commit -q -m "add a watering timer"
git push -q origin water-timer
git push -q origin water-timer:refs/pull/7/head
git checkout -q main
echo "sunlight" > sun.txt; git add -A; git commit -q -m "add sunlight notes"; git push -q origin main
git rev-parse water-timer > "$root/headsha"
cp "$here/gh" "$root/bin/gh"; chmod +x "$root/bin/gh"

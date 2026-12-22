section 'quick checks keep a pass by its files'
# A step that names the files it reads (#3969) is kept after a new commit while those files are as they were, and each
# run writes one line a step (name, seconds, whether it passed or was kept) for Cost. Maya's rooftop-garden app: a source
# step that reads src and a notes step that reads specs.
qf_env_root=${CLAUDE_PLUGIN_ROOT-__unset}; qf_env_secs=${CHECKS_LOCAL_SECONDS-__unset}; unset CLAUDE_PLUGIN_ROOT CHECKS_LOCAL_SECONDS CHECKS_LOCAL_NOCACHE
qf=$(mktemp -d)
(
  cd "$qf" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p .github/workflows scripts/ci src specs/001-beds .scratch
  cp "$root/templates/scripts/ci/checks-local.sh" "$root/templates/scripts/ci/checks-local-lib.sh" "$root/templates/scripts/ci/classify.sh" scripts/ci/ 2>/dev/null
  printf '.scratch/\n' > .gitignore
  printf '#!/bin/sh\necho source >> "$(dirname "$0")/../../.scratch/runs"\n' > scripts/ci/source.sh
  printf '#!/bin/sh\necho notes >> "$(dirname "$0")/../../.scratch/runs"\n' > scripts/ci/notes.sh
  printf '#!/bin/sh\necho always >> "$(dirname "$0")/../../.scratch/runs"\n' > scripts/ci/always.sh
  printf 'name: CI\njobs:\n  checks:\n    runs-on: x\n    steps:\n      - name: Source step\n        # Reads: src\n        run: sh scripts/ci/source.sh\n      - name: Notes step\n        # Reads: specs\n        run: sh scripts/ci/notes.sh\n      - name: Whole step\n        run: sh scripts/ci/always.sh\n' > .github/workflows/ci.yml
  printf 'export const beds = 1\n' > src/beds.ts
  printf 'Garden beds\n' > specs/001-beds/spec.md
  printf 'Closes #12\n\nSpec: specs/001-beds\n' > .scratch/body.md
  git add -A && git commit -q -m base
) >/dev/null 2>&1
qf_run() { (cd "$qf" && CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 2>&1; echo "rc=$?"); }
qf_count() { grep -c "^$1$" "$qf/.scratch/runs" 2>/dev/null || :; }
qf_first=$(qf_run)
eq "a first try runs every step" "1 1 1" "$(qf_count source) $(qf_count notes) $(qf_count always)"
eq "and writes one line a step with its seconds and that it passed" "3 3" "$(grep -c "	passed$" "$qf/.scratch/checks-local-times.txt") $(awk -F'\t' 'NF == 3 && $2 ~ /^[0-9]+$/' "$qf/.scratch/checks-local-times.txt" | wc -l | tr -d ' ')"
# A new commit that touches only a spec: the steps that read only source are kept. The commits go on a branch, as before a push; main stays.
(cd "$qf" && git checkout -q -b herbs) >/dev/null 2>&1
(cd "$qf" && printf 'Garden beds, and the herb box\n' > specs/001-beds/spec.md && git commit -qam 'spec only') >/dev/null 2>&1
rm -f "$qf/.scratch/runs"
qf_second=$(qf_run)
eq "a new commit that touches only a spec runs none of the steps that read only source" "0" "$(qf_count source)"
eq "and runs the step that reads specs, and the step that names no files" "1 1" "$(qf_count notes) $(qf_count always)"
eq "the kept step is said to be kept, with no time" "1" "$(grep -c '^Source step	0	kept$' "$qf/.scratch/checks-local-times.txt")"
eq "and the run says how many were not run again" "1" "$(printf '%s\n' "$qf_second" | grep -c '^1 steps passed on the earlier try of this same change and were not run again')"
# A change to the source runs the source step again.
(cd "$qf" && printf 'export const beds = 2\n' > src/beds.ts && git commit -qam 'beds') >/dev/null 2>&1
rm -f "$qf/.scratch/runs"
qf_run >/dev/null
eq "a new commit that touches source runs the source step, and keeps the notes step" "1 0" "$(qf_count source) $(qf_count notes)"
# A working-tree change to the files it reads counts too, and CHECKS_LOCAL_NOCACHE runs everything.
(cd "$qf" && printf 'export const beds = 3\n' > src/beds.ts) >/dev/null 2>&1
rm -f "$qf/.scratch/runs"
qf_run >/dev/null
eq "an uncommitted change to the files a step reads runs it again" "1" "$(qf_count source)"
rm -f "$qf/.scratch/runs"
(cd "$qf" && CHECKS_LOCAL_NOCACHE=1 CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh >/dev/null 2>&1)
eq "CHECKS_LOCAL_NOCACHE runs every step whatever was kept" "1 1 1" "$(qf_count source) $(qf_count notes) $(qf_count always)"
rm -rf "$qf"
[ "$qf_env_root" = __unset ] || export CLAUDE_PLUGIN_ROOT=$qf_env_root
[ "$qf_env_secs" = __unset ] || export CHECKS_LOCAL_SECONDS=$qf_env_secs

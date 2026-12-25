#!/bin/sh
# Run the tests that read a changed file as data (scripts/ci/cross-cutting.txt)
# on the change itself. A change's own run leaves its tests to the batch, so a
# test that reads another file (a workflow, a list of tools, every screen) is
# otherwise first run there, and its failure costs the whole batch (#6100).
#
# Usage: sh scripts/ci/cross-cutting.sh [BASE [HEAD]]
# BASE defaults to HEAD's parent. Exit 0 when every test that ran passed or
# nothing matched; 1 when one failed, naming it.
#
# How a listed file is run:
#   *.sh                     sh, from the repository's top
#   one that uses node:test  node --test, from the top; nothing to install
#   anything else            vitest, in the nearest package above it
# For vitest the packages are installed first in CI (scripts/ci/
# install-packages.sh where the project has one, else by its lockfile); on a
# machine where they are not installed the tests are named as not run, since a
# missing install is not a broken change (CI runs them).
top=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "cross-cutting: not inside a git repository." >&2; exit 1; }
cd "$top" || exit 1
set -f  # the list's patterns are matched against changed paths, never against the folder
list=scripts/ci/cross-cutting.txt
head=${2:-HEAD}
base=${1:-$head~1}
changed=$(git diff --name-only "$base" "$head" 2>/dev/null | tr -d '\r')
[ -n "$changed" ] || { echo "cross-cutting: no changed files; nothing to run."; exit 0; }
tab=$(printf '\t')
fail=0

# Which test files the changed paths call for.
wanted=""
if [ -f "$list" ]; then
  while IFS="$tab" read -r globs file; do
    file=$(printf '%s' "$file" | tr -d '\r')
    case "$globs" in ''|'#'*) continue ;; esac
    [ -f "$file" ] || continue
    hit=no
    old=$IFS; IFS='|'
    for g in $globs; do
      IFS=$old
      for p in $changed; do case "$p" in $g) hit=yes ;; esac; done
      IFS='|'
    done
    IFS=$old
    if [ "$hit" = yes ]; then case " $wanted " in *" $file "*) ;; *) wanted="$wanted $file" ;; esac; fi
  done < "$list"
fi
if [ -z "$wanted" ]; then
  echo "cross-cutting: no changed file has a test listed for it; nothing to run."
  exit 0
fi

failed() {
  echo "Failed: a test that reads a file this change touched fails on the change itself: $1. The lines above say what it found."
  fail=1
}

# package_of FILE: the nearest folder above it with a package.json or a node_modules, else the top.
package_of() {
  po=$(dirname "$1")
  while [ "$po" != . ] && [ ! -f "$po/package.json" ] && [ ! -d "$po/node_modules" ]; do po=$(dirname "$po"); done
  printf '%s\n' "$po"
}

install_packages() {
  if [ -f scripts/ci/install-packages.sh ]; then sh scripts/ci/install-packages.sh
  elif [ -f pnpm-lock.yaml ]; then corepack pnpm install --frozen-lockfile
  elif [ -f package-lock.json ]; then npm ci
  elif [ -f yarn.lock ]; then corepack yarn install --frozen-lockfile
  fi >/dev/null 2>&1 || true
}

# installed PKG: its own node_modules, or the runner at the top (a workspace whose package needs nothing of its own).
installed() { [ -d "$1/node_modules" ] || [ -e node_modules/.bin/vitest ]; }

vitest_files=""
for f in $wanted; do
  case "$f" in
    *.sh) echo "cross-cutting: sh $f"; sh "$f" || failed "$f" ;;
    *) if grep -q "node:test" "$f"; then echo "cross-cutting: node --test $f"; node --test "$f" || failed "$f"
       else vitest_files="$vitest_files $f"; fi ;;
  esac
done

for pkg in $(for f in $vitest_files; do package_of "$f"; done | sort -u); do
  files=""
  for f in $vitest_files; do
    [ "$(package_of "$f")" != "$pkg" ] || files="$files ${f#"$pkg"/}"
  done
  if ! installed "$pkg" && [ -n "${GITHUB_ACTIONS:-}" ]; then install_packages; fi
  if ! installed "$pkg"; then
    echo "cross-cutting: $pkg is not installed here, so its tests did not run (not a failure; CI runs them):$files"
    continue
  fi
  echo "cross-cutting: $pkg$files"
  if [ -f scripts/ci/test-crash-retry.sh ]; then
    # A run that lost its Windows batch file is run again, and never worded as the change's (exit 75, #5589).
    ( cd "$pkg" && sh "$top/scripts/ci/test-crash-retry.sh" "cross-cutting $pkg" npx vitest run $files ); rc=$?
  else
    ( cd "$pkg" && npx vitest run $files ); rc=$?
  fi
  if [ "$rc" -eq 75 ]; then fail=1
  elif [ "$rc" -ne 0 ]; then failed "$pkg:$files"
  fi
done
exit "$fail"

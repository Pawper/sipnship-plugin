#!/bin/sh
# The mock check: a pull request that changes a UI file mapped in
# scripts/ci/mocks.txt changes its mock too (either file of a light and
# dark pair, or its generator), or says why not in its body, written
# exactly so: "Mock: unchanged, <reason>" (read from SPEC_TEXT or PR_TEXT).
# A new UI file in a mapped folder that no line names fails until a line
# maps it or an "unmocked PATH" line declares it.
# The shell this check began as, kept beside the Node program that replaced it
# (mock-check.mjs); mock-check.sh falls back to it when node is not on the machine.
# Usage: SPEC_TEXT="..." sh scripts/ci/mock-check.sh BASE HEAD
#    or: sh scripts/ci/mock-check.sh --stale   (screens whose mock is older
#        than their UI by more than stale-after commits; the brief reads it)
rules_lib="$(dirname "$0")/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if [ "${1:-}" != --stale ] && rule_skip screen-mock; then exit 0; fi; fi
here=$(dirname "$0")
. "$here/mock-lib.sh"
cfg=scripts/ci/mocks.txt
[ -f "$cfg" ] || { echo "No scripts/ci/mocks.txt; nothing to check."; exit 0; }
text=$(cat "$cfg")

if [ "${1:-}" = "--stale" ]; then
  counts=$(mock_lines "$text" | while IFS='	' read -r n ui mocks; do
    set -f
    # shellcheck disable=SC2086
    last=$(git log -1 --format=%H -- $mocks 2>/dev/null)
    if [ -n "$last" ]; then
      # shellcheck disable=SC2086
      c=$(git rev-list --count "$last..HEAD" -- $ui 2>/dev/null)
    else
      # shellcheck disable=SC2086
      c=$(git rev-list --count HEAD -- $ui 2>/dev/null)
    fi
    set +f
    printf '%s\t%s\n' "$n" "${c:-0}"
  done)
  stale_mocks "$counts" "$(mock_stale_after "$text")"
  exit 0
fi

# on_main COMMIT: whether it is on main (or the branch CI names as the base); true where no such branch can be read.
on_main() {
  om_any=no
  for om_r in origin/HEAD origin/main origin/master main master ${GITHUB_BASE_REF:+"origin/$GITHUB_BASE_REF"}; do
    git rev-parse -q --verify "$om_r^{commit}" >/dev/null 2>&1 || continue
    om_any=yes
    ! git merge-base --is-ancestor "$1" "$om_r" 2>/dev/null || return 0
  done
  [ "$om_any" = no ]
}

base=${1:?usage: mock-check.sh BASE HEAD}; head=${2:?usage: mock-check.sh BASE HEAD}
# Judged on the pull request's own lines, as the design check is: from
# where HEAD left BASE. When HEAD is a merge and that point is one of its
# parents, it is the main the merge took in: CI's merge into main (BASE is
# its first parent) or, here, a branch that merged main in (BASE is where it
# left main, the second parent), so what main brought is never the branch's.
# A merge whose parents neither is that point, and whose first parent is on
# main, is CI's merge into main against an older recorded base, so its first
# parent, main as it is now. Any other such merge is a branch that merged in
# a commit that is not main itself (a change brought up ahead of another),
# judged from where it left main: its first parent is the branch, and judging
# from there would call everything the merge brought the branch's own.
mb=$(git merge-base "$base" "$head" 2>/dev/null) || mb=""
if git rev-parse -q --verify "$head^2" >/dev/null 2>&1; then
  if [ -n "$mb" ] && git rev-parse "$head^@" | grep -qxF "$mb"; then base=$mb
  else
    first=$(git rev-parse "$head^1")
    if [ -z "$mb" ] || on_main "$first"; then base=$first; else base=$mb; fi
  fi
elif [ -n "$mb" ]; then
  base=$mb
fi
changed=$(git diff --name-only "$base" "$head") || { echo "Could not read the diff between $base and $head; the checkout may be shallow (use fetch-depth: 0). This is not a stale mock." >&2; exit 1; }
added=$(git diff --name-only --diff-filter=AM "$base" "$head")

fail=0
missing=$(mock_missing "$changed" "$text")
if [ -n "$missing" ]; then
  why=$(mock_escape "${SPEC_TEXT:-${PR_TEXT:-}}")
  if [ -n "$why" ]; then
    echo "Screens changed without their mock, allowed by the pull request: Mock: unchanged, $why"
    printf '%s\n' "$missing" | sed 's/^/  /'
  else
    echo "These screens changed but their mocks did not: $(printf '%s' "$missing" | paste -sd' ' - | sed 's/ /, /g'). Change the mock, or regenerate it, in the same pull request; or, when the picture still holds, add a line to the body, written exactly so: Mock: unchanged, <reason>" >&2
    fail=1
  fi
fi
unmapped=$(mock_unmapped "$added" "$text")
if [ -n "$unmapped" ]; then
  echo "These UI files sit beside mocked screens, but no line in scripts/ci/mocks.txt names them: $(printf '%s' "$unmapped" | paste -sd' ' - | sed 's/ /, /g'). Map each to its mock (NAME UI_PATH MOCK_PATH), or declare it with a line: unmocked PATH" >&2
  fail=1
fi
# The browser's own tooltip, only where scripts/ci/mock-tooltip-allow.txt
# exists: a mock draws the app's styled tip, never a title attribute.
if [ -f scripts/ci/mock-tooltip-allow.txt ]; then
  mt_re=$(sed '/^[[:space:]]*#/d; /^[[:space:]]*$/d' scripts/ci/mock-tooltip-allow.txt | paste -sd'|' -)
  tips=$(mock_tooltips "$(git diff -U0 "$base" "$head" -- design/mocks 2>/dev/null)" "$mt_re")
  if [ -n "$tips" ]; then
    echo "A mock draws the app's styled tip where the app draws one, never the browser's own tooltip. These lines add one:" >&2
    printf '%s\n' "$tips" | sed 's/^/  /' >&2
    echo "Draw the tip as the neighbouring boards do (a tip wrap around the face, a tip card beside it), say it in the face's own words, or allow a line with a regex in scripts/ci/mock-tooltip-allow.txt." >&2
    fail=1
  fi
fi
[ "$fail" -ne 0 ] || echo "Mock check passed."
exit "$fail"

#!/bin/sh
# The batch checks main's type-check once per state of main. A batch that
# stops before it merges anything (a held request, an empty pairing) is run
# again on the same main, and the whole-base type-check took the same time
# to give the same answer. Sourced by scripts/ci/merge-queue.sh; functions
# only.
#
#   tc_base_ok WT PATHS   0 when main's tree in WT type-checks: at once when
#                         that exact tree already passed here and the installed
#                         packages are not stale, otherwise by typecheck_ok,
#                         remembering a pass in .scratch/queue/base-checked.
#                         A red base is never remembered, and nothing is
#                         skipped by time.
#   typecheck_ok PATHS [DIR]   the type-check, run once in each package the
#                         change touches (the nearest folder above each
#                         changed file with a tsconfig.json), or once from
#                         the root when QUEUE_TYPECHECK_COMMAND names the
#                         project's own command. DIR is the checkout to run
#                         in (default here). Returns non-zero on the first
#                         red package, with its output in
#                         .scratch/queue/typecheck.err so the caller can
#                         name the first error.

tc_base_ok() {
  tb_tree=$(git -C "$1" rev-parse 'HEAD^{tree}' 2>/dev/null || true)
  if [ -n "$tb_tree" ] && [ ! -s "$flaky_dir/modules.stale" ] && [ "$(cat "$flaky_dir/base-checked" 2>/dev/null)" = "$tb_tree" ]; then
    echo "  main is unchanged since its type-check last passed here; not checked again"
    : > "$flaky_dir/typecheck.err"
    return 0
  fi
  typecheck_ok "$2" "$1" || { rm -f "$flaky_dir/base-checked" 2>/dev/null || :; return 1; }
  [ -z "$tb_tree" ] || printf '%s\n' "$tb_tree" > "$flaky_dir/base-checked" 2>/dev/null || true
  return 0
}

typecheck_ok() {
  tc_root=${2:-.}
  : > "$flaky_dir/typecheck.err"
  if [ -n "$QUEUE_TYPECHECK_COMMAND" ] || [ -z "$ts_roots" ]; then (cd "$tc_root" && sh -c "$typecheck") >"$flaky_dir/typecheck.err" 2>&1; return $?; fi
  tc_dirs=$(nearest_roots "$1" "$ts_roots")
  for tc_d in $tc_dirs; do
    [ -f "$tc_root/$tc_d/tsconfig.json" ] || continue
    (cd "$tc_root/$tc_d" && sh -c "$typecheck") >"$flaky_dir/typecheck.err" 2>&1 || return 1
  done
  return 0
}

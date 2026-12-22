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
#                         A main commit whose own checks read green is a pass too (#4334), and so is a
#                         landed batch whose head passed with the very same tree (#5433).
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
  # A batch landed: main's head is its merge, whose own checks read skipped, and the batch's full run proved the same tree
  # on the batch's head (batch_proves, queue/old-batch.sh), so main is not type-checked again here (#5433).
  if [ -n "$tb_tree" ] && [ ! -s "$flaky_dir/modules.stale" ] && command -v batch_proves >/dev/null 2>&1; then
    tb_batch=$(gitb -C "$1" log -1 --format=%s HEAD 2>/dev/null | sed -n 's|^Merge pull request #\([0-9][0-9]*\) from [^ ]*/batch-[^ /]*$|\1|p')
    if [ -n "$tb_batch" ] && batch_proves "$(git -C "$1" rev-parse HEAD)"; then
      echo "  main's type-check skipped: proven by batch #$tb_batch"
      : > "$flaky_dir/typecheck.err"
      printf '%s\n' "$tb_tree" > "$flaky_dir/base-checked" 2>/dev/null || true
      return 0
    fi
  fi
  # Main's own checks passed on this very commit (a batch landed with its one run, or a serial landing's own run): that
  # run type-checked this tree, so it is not type-checked again here (#4334). Stale packages here are still checked.
  if [ -n "$tb_tree" ] && [ ! -s "$flaky_dir/modules.stale" ] && command -v pr_rollup >/dev/null 2>&1 && [ "$(pr_rollup "$(git -C "$1" rev-parse HEAD 2>/dev/null)")" = green ]; then
    echo "  main's own checks passed on this very commit; its type-check is not run again"
    : > "$flaky_dir/typecheck.err"
    printf '%s\n' "$tb_tree" > "$flaky_dir/base-checked" 2>/dev/null || true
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

# tc_base_fix_goes_on: 0 when a batch whose base type-check is red goes on anyway: under "!prove-once" (#3863), a
# batch taken alone (QUEUE_RUSH_ONLY) while a red-main issue is open is the fix for that main, and it has no other way
# to land. It says so, sets tc_redfix so its member's own type-check does not drop it for the base's fault, and its own
# full run is the proof. 1 otherwise, so the batch stops as before. Never fails.
tc_base_fix_goes_on() {
  [ "$(prove_once_on "${rules:-}")" = yes ] && [ "${QUEUE_RUSH_ONLY:-}" = yes ] || return 1
  [ -n "$(main_red_issue 2>/dev/null || true)" ] || return 1
  echo "Main's own type-check is red here before any merge ($(grep -v '^[[:space:]]*$' "$flaky_dir/typecheck.err" 2>/dev/null | head -n 1 | tr -d '\r')); this batch is the fix for the red main, taken alone, so it goes on and its own full run is the proof."
  tc_redfix=yes
  return 0
}

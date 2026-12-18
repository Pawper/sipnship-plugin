#!/bin/sh
# A plugin release that changes only the files a release writes lands on its quick checks, with no second full run of
# its own (#4805). Sourced by scripts/ci/merge-queue.sh beside queue/choose.sh; functions only.
#
# Under "!prove-once" a change lands only where its tests passed on exactly its head, so a release (whose own checks
# run none of them) went into a batch of its own: a full run of about eight minutes, with nothing else landing, to
# prove a version number. The tests cannot see a version bump, so the proof stands on main: the release's files are
# the ones plugin/scripts/release/bump.sh writes (release_quiet_paths, queue/choose.sh), and main, the commit it
# lands on, is proven by the newest run that ran its tests (gate.sh last) when that run's commit is main's head or
# differs from it only by those files. The decision is read from the diff and from main's own runs, never from a
# title, a label or an author. Anything else in the diff, or a main that moved past its proof, is a full run as before.

# release_files_only NAMES: "yes" when NAMES (changed paths, one a line) include the plugin's manifest, where a release
# sets its version, and every one is a file a release writes; "no" otherwise. Pure.
release_files_only() {
  rfo_n=$(printf '%s\n' "$1" | tr -d '\r' | sed '/^[[:space:]]*$/d')
  printf '%s\n' "$rfo_n" | grep -qxF 'plugin/.claude-plugin/plugin.json' || { echo no; return 0; }
  [ -z "$(diff_names_quiet_filter "$rfo_n")" ] && echo yes || echo no
}

# release_version_only BASE HEAD: "yes" when the plugin's manifest and package file differ between BASE and HEAD in their
# "version" value alone (each compared with that value blanked), "no" for any other change in either: a hook, a server, a
# script or a dependency is code the tests must see. A file missing on either side is a change. The README badge, the known
# hashes and the shipped manifest stay by name: they are made by the release script and the queue, and the quick checks
# read how they are made (known-hashes-check.sh, shipped-manifest-check.sh), not what they say. Pure.
release_version_only() {
  for rvo_f in plugin/.claude-plugin/plugin.json plugin/package.json; do
    rvo_a=$(gitb show "$1:$rvo_f" 2>/dev/null) || rvo_a=; rvo_b=$(gitb show "$2:$rvo_f" 2>/dev/null) || rvo_b=
    [ "$rvo_a" != "$rvo_b" ] || continue
    [ -n "$rvo_a" ] && [ -n "$rvo_b" ] || { echo no; return 0; }
    rvo_x='s/\("version"[[:space:]]*:[[:space:]]*\)"[^"]*"/\1"-"/'
    [ "$(printf '%s\n' "$rvo_a" | sed "$rvo_x")" = "$(printf '%s\n' "$rvo_b" | sed "$rvo_x")" ] || { echo no; return 0; }
  done
  echo yes
}

# release_gate_last: the newest run on main that ran its tests, "head-sha<TAB>conclusion<TAB>epoch", or nothing.
# Tests set it to a stand-in.
command -v release_gate_last >/dev/null 2>&1 || release_gate_last() { sh "${here:-scripts/ci}/gate.sh" last 2>/dev/null || true; }

# release_main_proof MAIN_HEAD: the commit whose full run proves MAIN_HEAD for a release, or nothing. That is the newest
# run that ran its tests, when it passed and its commit is MAIN_HEAD or an ancestor of it that differs from it only by
# the files a release writes. Never fails.
release_main_proof() {
  rmp_row=$(release_gate_last | head -n 1 | tr -d '\r')
  rmp_sha=$(printf '%s' "$rmp_row" | cut -f1); rmp_res=$(printf '%s' "$rmp_row" | cut -f2)
  if [ -n "$rmp_sha" ] && [ "$rmp_res" = success ]; then
    [ "$rmp_sha" = "$1" ] && { echo "$rmp_sha"; return 0; }
    if gitb merge-base --is-ancestor "$rmp_sha" "$1" 2>/dev/null; then
      rmp_d=$(gitb diff --name-only "$rmp_sha" "$1" 2>/dev/null) || rmp_d=x
      [ -z "$(diff_names_quiet_filter "$rmp_d")" ] && { echo "$rmp_sha"; return 0; }
    fi
  fi
  release_batch_proof "$1"
}

# release_batch_proof MAIN_HEAD: under prove-once main's own check is not run on a batch's landing (batch_proves,
# queue/old-batch.sh), so main's proof is the batch's full run on the batch's head: the second parent of a merge commit
# with the very same tree whose checks passed. Walks main's first-parent line back from MAIN_HEAD while only a release's
# files come after; names that batch head, or nothing. Never fails.
release_batch_proof() {
  command -v batch_proves >/dev/null 2>&1 || return 0
  for rbp_c in $(gitb rev-list --first-parent -n 20 "$1" 2>/dev/null); do
    rbp_d=$(gitb diff --name-only "$rbp_c" "$1" 2>/dev/null) || return 0
    [ -z "$(diff_names_quiet_filter "$rbp_d")" ] || return 0
    if batch_proves "$rbp_c"; then gitb rev-parse "$rbp_c^2"; return 0; fi
  done
  return 0
}

# release_proof_waive MERGE_BASE HEAD MAIN_HEAD MISSING: the proof still missing for a change that lands on its quick
# checks under "!prove-once": MISSING as it was, or nothing when the change's diff is only a release's files and main
# is proven (release_main_proof), said once in the log. Never fails.
release_proof_waive() {
  if [ "$(release_files_only "$(gitb diff --name-only "$1" "$2" 2>/dev/null)")" != yes ] || [ "$(release_version_only "$1" "$2")" != yes ]; then printf '%s\n' "$4"; return 0; fi
  rpw_proof=$(release_main_proof "$3")
  if [ -z "$rpw_proof" ]; then printf '%s\n' "$4"; return 0; fi
  say "A release that changes only its own version files: main's full run on $(printf '%s' "$rpw_proof" | cut -c1-9) stands as the proof, so it lands on its quick checks, with no second full run." >&2
  return 0
}

#!/bin/sh
# What a run that was cut off after it landed still owes, made up by the
# next queue run as it starts. Sourced by scripts/ci/merge-queue.sh;
# functions only. Every function ends 0, on a failed read or write too: the
# queue runs under set -e and calls them as steps.

# owed_at_start: once the lock is this run's own (a landing a drain started
# has none and does nothing): the release tag main is owed; then, in a
# drain, the ask of a queue turned away is answered by this run itself, and
# in any other mode the checks paused for a batch no longer open start again
# (a drain does that as it settles the open batches, queue/turn.sh).
owed_at_start() {
  [ "${have_lock:-no}" = yes ] || return 0
  tag_owed
  if [ "${mode:-}" = drain ]; then remote_lock_owed_taken; else turn_owed; fi
  return 0
}

# tag_owed: the version main holds now has no release tag (release_tag_owed):
# it is made on the commit that set that version. Only that one version is
# ever tagged, since a tag publishes by itself. Tags that cannot be read
# make none.
tag_owed() {
  to_file=${QUEUE_RELEASE_TAG_FILE:-plugin/package.json}; to_prefix=${QUEUE_RELEASE_TAG_PREFIX:-plugin-v}
  [ "$(release_tag_wanted "$(cat .github/workflows/*.yml 2>/dev/null)" "$to_prefix")" = yes ] || return 0
  gitb fetch -q origin "$base" 2>/dev/null || return 0
  to_v=$(package_version "$(gitb show "origin/$base:$to_file" 2>/dev/null)")
  [ -n "$to_v" ] || return 0
  to_tags=$(gitb ls-remote --tags origin "refs/tags/$to_prefix*" 2>/dev/null) || return 0
  to_tag=$(release_tag_owed "$to_v" "$(printf '%s\n' "$to_tags" | sed 's#.*refs/tags/##; s#\^{}##')" "$to_prefix")
  [ -n "$to_tag" ] || return 0
  # The newest commits on main that touched the file, back to the one that
  # moved it to this version; no other version is looked for.
  for to_c in $(gitb rev-list --first-parent -n 30 "origin/$base" -- "$to_file" 2>/dev/null); do
    [ "$(release_tag "$(gitb show "$to_c^1:$to_file" 2>/dev/null)" "$(gitb show "$to_c:$to_file" 2>/dev/null)" "$to_prefix")" = "$to_tag" ] || continue
    say "release: $base holds $to_v and it has no tag; an earlier run landed it and stopped before tagging it."
    tag_push "$to_tag" "$to_c"
    return 0
  done
  return 0
}

# turn_owed: read back the pauses kept on GitHub and start again those kept
# for a batch that is no longer open. Open batches that cannot be read start
# nothing.
turn_owed() {
  rm -f "$flaky_dir/rush.refs-read" 2>/dev/null || true # read afresh: without a drain's mark it would be read once ever
  rush_paused_load
  grep -q "$(printf '\tbatch$')" "$flaky_dir/rush.paused" 2>/dev/null || return 0
  in_run=""; turn_open_batches
  [ "$in_run" != unread ] || { say "the open batches could not be read; no paused check is started again at this run."; return 0; }
  turn_release "$(turn_release_rows "$(cat "$flaky_dir/rush.paused")" "$(printf '%s ' $turn_batches)" "" | tr '\n' ' ')"
  return 0
}

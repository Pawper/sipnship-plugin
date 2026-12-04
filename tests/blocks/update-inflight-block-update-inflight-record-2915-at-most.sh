section 'update_inflight_block/update_inflight_record (#2915: at most one update at a time)'
eq "another pull request's own update still in flight (its head has not moved yet) blocks this one" "yes" "$(
  uib_dir=$(mktemp -d)
  out=$(flaky_dir=$uib_dir; . "$root/templates/scripts/ci/queue/choose.sh"
    pr_field() { echo oldsha; }
    update_inflight_record 70 oldsha
    update_inflight_block 71)
  rm -rf "$uib_dir"
  [ -n "$out" ] && echo yes || echo no
)"
eq "its own record never blocks itself" "" "$(
  uib_dir=$(mktemp -d)
  out=$(flaky_dir=$uib_dir; . "$root/templates/scripts/ci/queue/choose.sh"
    pr_field() { echo oldsha; }
    update_inflight_record 70 oldsha
    update_inflight_block 70)
  rm -rf "$uib_dir"
  printf '%s' "$out"
)"
eq "once the head has moved and its run is no longer pending, nothing is blocked" "" "$(
  uib_dir=$(mktemp -d)
  out=$(flaky_dir=$uib_dir; . "$root/templates/scripts/ci/queue/choose.sh"
    pr_field() { echo newsha; }
    pr_rollup() { echo green; }
    update_inflight_record 70 oldsha
    update_inflight_block 71)
  rm -rf "$uib_dir"
  printf '%s' "$out"
)"
eq "the head moved and its fresh run is still pending: still blocked" "yes" "$(
  uib_dir=$(mktemp -d)
  out=$(flaky_dir=$uib_dir; . "$root/templates/scripts/ci/queue/choose.sh"
    pr_field() { echo newsha; }
    pr_rollup() { echo pending; }
    update_inflight_record 70 oldsha
    update_inflight_block 71)
  rm -rf "$uib_dir"
  [ -n "$out" ] && echo yes || echo no
)"
eq "nothing recorded blocks nothing" "" "$(
  uib_dir=$(mktemp -d)
  out=$(flaky_dir=$uib_dir; . "$root/templates/scripts/ci/queue/choose.sh"; update_inflight_block 71)
  rm -rf "$uib_dir"
  printf '%s' "$out"
)"
eq "a record past the timeout is given up on, even while it still looks pending" "" "$(
  uib_dir=$(mktemp -d)
  out=$(flaky_dir=$uib_dir; . "$root/templates/scripts/ci/queue/choose.sh"
    pr_field() { echo oldsha; }
    QUEUE_UPDATE_TIMEOUT_SECONDS=0
    update_inflight_record 70 oldsha
    sleep 1
    update_inflight_block 71)
  rm -rf "$uib_dir"
  printf '%s' "$out"
)"


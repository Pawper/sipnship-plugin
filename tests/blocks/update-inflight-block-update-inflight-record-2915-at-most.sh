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

# #4472: a drain's fresh checkout has no record yet, and the queue runs under set -e, where `sh` makes a command
# substitution inherit it: the missing record's `tail` ended a landing with exit status 1 and not one word. Run as the
# queue runs it, with gh faked (pr_field and pr_rollup stand for its reads) and no record kept.
uib_run() { UIB_LIB="$root/templates/scripts/ci/queue/choose.sh" UIB_DIR=$(mktemp -d) sh -c 'set -e; flaky_dir=$UIB_DIR; . "$UIB_LIB"; '"$1"'; rm -rf "$UIB_DIR"' 2>&1; echo "rc=$?"; }
eq "with no record kept, under set -e, nothing is blocked and the landing goes on" "going on
rc=0" "$(uib_run 'ib=$(update_inflight_block 71); echo "going on${ib}"')"
eq "a read of the other change that fails never ends the landing either" "going on
rc=0" "$(uib_run 'pr_field() { return 1; }; pr_rollup() { return 1; }; update_inflight_record 70 oldsha; ib=$(update_inflight_block 71); echo "going on"')"

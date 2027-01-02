# Sourced by the two "template refresh, ..." blocks that run the sync on a throwaway project.
. "$root/scripts/sync/sync-lib.sh"; . "$root/scripts/sync/sync-steps-lib.sh"; . "$root/scripts/sync/sync-runs-on.sh"
. "$root/scripts/sync/known-lib.sh"
fixtures_sync="$root/tests/fixtures/sync"
ss_new() {
  ss_d=$(mktemp -d)
  git -C "$ss_d" init -q -b main
  git -C "$ss_d" config user.email t@example.com; git -C "$ss_d" config user.name t
  mkdir -p "$ss_d/scripts" "$ss_d/.github/workflows"
  cp "$root/templates/scripts/board-lib.sh" "$ss_d/scripts/board-lib.sh"
  echo "$ss_d"
}

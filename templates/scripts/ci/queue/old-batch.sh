#!/bin/sh
# Settling an older open batch pull request, shared by the drain's own
# settling of a batch left open by an earlier run (merge-queue.sh) and by
# queue/batch.sh's closing of what would otherwise be "superseded" (#3576):
# one whose required check has already passed is landed, never closed, so
# a finished green run is never thrown away; a merge GitHub refuses says
# its own reason (left in $gh_err) rather than being swallowed as if the
# batch were still running. Sourced by merge-queue.sh; functions only.

# old_batch_members BP: the member pull requests an open batch pull
# request names, read from its own body (batch_members, rules-serial.sh).
old_batch_members() {
  batch_members "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.body // ""' 2>/dev/null)"
}

# old_batch_land BP BM: merge BP (its members BM, space separated) and
# start CI on $base; note and tidy each member's worktree. Prints the
# merge commit's sha and returns 0 on success; prints nothing and returns
# 1 on a refused merge, whose first line old_batch_refused then reads
# back from $gh_err.
old_batch_land() {
  ob_sha=$(gh_write api -X PUT "repos/{owner}/{repo}/pulls/$1/merge" -f merge_method=merge --jq .sha 2>"$gh_err") || return 1
  ci_dispatch "$base"
  for ob_m in $2; do
    queue_note_post "$ob_m" "Merged into $base in batch #$1 (commit $ob_sha), with its history kept. GitHub may show this pull request as closed rather than merged; its changes are on $base." >/dev/null 2>&1 || true
    tidy_worktree "$(gh api "repos/{owner}/{repo}/pulls/$ob_m" --jq .head.ref 2>/dev/null | tr -d '\r')"
  done
  printf '%s\n' "$ob_sha"
}

# old_batch_refused: GitHub's own reason for the last old_batch_land call
# that returned 1, trimmed to its first line (never swallowed, #3576).
old_batch_refused() {
  head -n 1 "$gh_err" 2>/dev/null | tr -d '\r'
}

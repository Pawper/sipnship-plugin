#!/bin/sh
# Settling an older open batch pull request, shared by the drain's own
# settling of a batch left open by an earlier run (merge-queue.sh) and by
# queue/batch.sh's closing of what would otherwise be "superseded" (#3576):
# one whose required check has already passed is landed, never closed, so
# a finished green run is never thrown away; a merge GitHub refuses says
# its own reason (left in $gh_err) rather than being swallowed as if the
# batch were still running. Sourced by merge-queue.sh; functions only.

# close_pr NUMBER REASON: an earlier batch pull request still open is superseded by this one; close it with a
# comment rather than leave it next to the new one. Its run goes with it, in the same step: a closed batch's run
# used to be left going, and two of three kept machines tested for a batch fourteen minutes after it was closed
# (#3659).
close_pr() {
  cp_ref=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.ref 2>/dev/null | tr -d '\r')
  queue_note_post "$1" "$2" >/dev/null 2>&1 || true
  if gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$1" -f state=closed >/dev/null 2>&1; then
    echo "closed batch PR #$1: $2"
    [ -z "$cp_ref" ] || cancel_branch_runs "$cp_ref" "its pull request #$1 was closed"
    ! command -v turn_closed >/dev/null 2>&1 || turn_closed "$1" "$2" # its waiting changes start again, or wait for the batch superseding it (queue/turn.sh)
  fi
}

# cancel_branch_runs BRANCH [WHY]: cancel every run of BRANCH that is not finished, queued or running; a run that
# ignores the cancel (jobs already picked up) is force-cancelled. Says so for each when WHY is given.
cancel_branch_runs() {
  gh run list --branch "$1" --json databaseId,status -q '.[] | select(.status != "completed") | .databaseId' 2>/dev/null \
    | while read -r id; do
      [ -n "$id" ] || continue
      gh_write run cancel "$id" >/dev/null 2>&1 || true
      sleep 5
      [ "$(gh api "repos/{owner}/{repo}/actions/runs/$id" --jq .status 2>/dev/null)" = completed ] || gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$id/force-cancel" >/dev/null 2>&1 || true
      [ -z "${2:-}" ] || echo "cancelled run $id on $1: $2"
    done
}

# old_batch_members BP: the member pull requests an open batch pull
# request names, read from its own body (batch_members, rules-serial.sh).
old_batch_members() {
  batch_members "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.body // ""' 2>/dev/null)"
}

# old_batch_land BP BM: merge BP (its members BM, space separated) and
# start CI on $base unless the merge left main exactly the code BP's own
# full run passed (batch_proves, as batch.sh's own landing; #3891); note and
# tidy each member's worktree. Prints only the merge commit's sha on
# standard output (its callers capture it; what it says goes to standard
# error) and returns 0 on success; prints nothing and returns 1 on a
# refused merge, whose first line old_batch_refused then reads back from
# $gh_err.
old_batch_land() {
  ob_sha=$(gh_write api -X PUT "repos/{owner}/{repo}/pulls/$1/merge" -f merge_method=merge --jq .sha 2>"$gh_err") || return 1
  { fetch_base >/dev/null 2>&1 || true; if batch_proves "$ob_sha"; then say "Main is now exactly the code this batch's full run passed; its check is not run a second time."; else ci_dispatch "$base"; fi; } >&2
  for ob_m in $2; do
    queue_note_post "$ob_m" "Merged into $base in batch #$1 (commit $ob_sha), with its history kept. GitHub may show this pull request as closed rather than merged; its changes are on $base." >/dev/null 2>&1 || true
    tidy_worktree "$(gh api "repos/{owner}/{repo}/pulls/$ob_m" --jq .head.ref 2>/dev/null | tr -d '\r')" >&2
  done
  ! command -v turn_release_for >/dev/null 2>&1 || turn_release_for "$1" >&2 # landed: the changes kept waiting for it start again (queue/turn.sh)
  printf '%s\n' "$ob_sha"
}

# old_batch_refused: GitHub's own reason for the last old_batch_land call
# that returned 1, trimmed to its first line (never swallowed, #3576).
old_batch_refused() {
  head -n 1 "$gh_err" 2>/dev/null | tr -d '\r'
}

# batch_proves SHA: true when SHA is a merge commit whose second parent (a batch's head) has the very same tree and
# passed its checks. The batch's one full run tested exactly this code, so main's own check is not run again on it:
# every landing used to be checked twice, about twenty minutes each, with nothing allowed to land during the second
# (#3695). Anything else (a serial landing, a merge onto a main that had moved) is not proven and is checked as before.
batch_proves() {
  bp_two=$(gitb rev-parse -q --verify "$1^2" 2>/dev/null) || return 1
  [ -n "$bp_two" ] || return 1
  bp_a=$(gitb rev-parse -q --verify "$1^{tree}" 2>/dev/null) || return 1
  [ -n "$bp_a" ] && [ "$bp_a" = "$(gitb rev-parse -q --verify "$bp_two^{tree}" 2>/dev/null)" ] || return 1
  [ "$(pr_rollup "$bp_two")" = green ]
}

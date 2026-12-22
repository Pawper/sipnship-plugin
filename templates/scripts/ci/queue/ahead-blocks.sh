#!/bin/sh
# A change brought up to date ahead of a landing (specs/009-queue-requests, "The line for runners", rule 7) carries
# that change's commits. If that change is then dropped, this one must not land its work: it lands once those commits
# are in main, or once they are out of its history (#5198). The drive's own note on the change says which commit it
# was brought up to. Sourced by queue/deploy.sh, beside the other reasons a change may not land; functions only.

# ahead_carried NOTES: "PR COMMIT" for each landing NOTES (the change's comments, first lines) say it was brought up
# to date with, once each. Pure.
ahead_carried() {
  printf '%s\n' "${1:-}" | tr -d '\r' | sed -n 's/^Fix agent asked: bringing this up to date ahead of #\([0-9][0-9]*\) (\([0-9a-f][0-9a-f]*\)).*/\1 \2/p' | sort -u
}

# ahead_landed PR: "yes" when the pull request is merged, whichever way it landed; one read, made only for a change that
# carries commits main does not hold. A read that fails is "no", as the commits then decide.
ahead_landed() {
  [ "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.merged' 2>/dev/null | tr -d '\r')" = true ] && echo yes || echo no
}

# ahead_held_say ROUND PICK: a green change the queue will not land for carried work is said in the round's "held, not merged"
# line with its reason, every round, not only in the batch step that refuses it (#5400). Silent for the rest.
ahead_held_say() {
  for ah_n in $2; do
    ah_why=$(ahead_blocks "$ah_n") || ah_why=""
    [ -z "$ah_why" ] || say "round $1: held, not merged: #$ah_n ($ah_why)"
  done
  return 0
}

# ahead_blocks PR [DIR]: why PR may not land, or nothing. DIR is the batch being built, whose own head counts as main:
# the change carried may be landing in this same batch. A change with no such note costs one read of its comments, and
# notes that cannot be read block nothing, as with release_blocks. Ends 0 either way.
ahead_blocks() {
  ab_dir=${2:-.}
  ab_notes=$(gh api --paginate "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | .body | split("\n")[0]' 2>/dev/null) || return 0
  ab_carried=$(ahead_carried "$ab_notes")
  [ -n "$ab_carried" ] || return 0
  ab_main=HEAD
  if [ -z "${2:-}" ]; then
    gitb fetch -q origin "$base" 2>/dev/null || true
    ab_main="origin/$base"
  fi
  ab_head=$(fetch_pr_head "$1" "$ab_dir") || { echo "it was brought up to date ahead of another change, and its commits cannot be read yet; the queue looks again"; return 0; }
  printf '%s\n' "$ab_carried" | while read -r ab_pr ab_sha; do
    # A commit this checkout does not have is in neither history: the change's head brought all of its own with it.
    gitb -C "$ab_dir" merge-base --is-ancestor "$ab_sha" "$ab_head" 2>/dev/null || continue
    ! gitb -C "$ab_dir" merge-base --is-ancestor "$ab_sha" "$ab_main" 2>/dev/null || continue
    # It landed another way (a squash or a rebase puts other commits in main, never this one): its pull request says merged (#5400).
    [ "$(ahead_landed "$ab_pr")" != yes ] || continue
    echo "it carries work from #$ab_pr that has not landed, so it is not landed yet; it lands once #$ab_pr does, or once that work is taken out of it"
    break
  done
  return 0
}

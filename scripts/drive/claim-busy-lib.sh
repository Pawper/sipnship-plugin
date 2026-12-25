#!/bin/sh
# Why an issue already has work: the reading claim.sh makes before it claims or checks. Sourced by claim.sh, whose
# $issue, $fixpr, $ttl and $here it reads.

# Why the issue already has work, or nothing.
claim_busy() {
  state=$(gh api "repos/{owner}/{repo}/issues/$issue" --jq .state 2>/dev/null) || { echo "the issue could not be read"; return 0; }
  [ "$state" = open ] || { echo "the issue is not open"; return 0; }
  why=$(paused_issue_why "$issue"); [ -z "$why" ] || { echo "$why"; return 0; }  # no starter takes a paused issue (#3663, #3794)
  pulls=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$CLAIM_CARRIES_JQ"'.[] | [.number, carries] | @tsv' 2>/dev/null)
  # A fix agent's own change (#3841): its pull request and its branch are what it was sent to fix, not other work.
  fix_head=
  if [ -n "$fixpr" ]; then
    pulls=$(printf '%s\n' "$pulls" | tr -d '\r' | awk -F'\t' -v f="$fixpr" '$1 != f')
    fix_head=$(gh api "repos/{owner}/{repo}/pulls/$fixpr" --jq .head.ref 2>/dev/null | tr -d '\r')
    # Another worktree of this checkout with the change's branch out and work not yet pushed, changed within the claim's
    # own time limit, is an agent still on it: a second one that reset the branch to the remote would drop that work, so it
    # stops here instead. An older one is a folder nobody uses: a note (on stderr) names it as one to leave alone, never
    # as holding work, and names the branch's own commits not yet pushed, which working from its newest commit keeps.
    cb_wts=$(claim_worktrees "$fix_head" "$(( ttl / 60 ))")
    printf '%s\n' "$cb_wts" | awk -F'\t' -v b="$fix_head" -v h="$(( ttl / 3600 ))" '$1 == "old" {
      printf "note: an old worktree (%s) has the branch %s out, %s; it is no agent. Leave it alone: never stage or commit anything in it, and work from the branch'"'"'s newest commit in a worktree of your own%s\n", $2, b, ($3 == "behind" ? "its checkout behind the branch'"'"'s newest commit (what it lists as changed is only that)" : ($3 == "left" ? "with uncommitted files nobody has changed for over " h " hours" : "with nothing of its own in it")), ($4 != "" ? ". The branch has commits not yet pushed: " $4 "; they are on the branch itself, so its newest commit keeps them" : "") }' >&2
    cb_wt=$(printf '%s\n' "$cb_wts" | awk -F'\t' '$1 == "live" { print $2; exit }')
    [ -z "$cb_wt" ] || { claim_turned_away >&2; echo "a worktree ($cb_wt) has its branch ($fix_head) out with work not yet pushed, changed in the last $(( ttl / 3600 )) hours"; return 0; }
  fi
  branches=$( { gitb ls-remote --heads origin "issue-$issue" "issue-$issue-*" "fix-$issue" 2>/dev/null | sed 's#.*refs/heads/##'; git branch --list "issue-$issue" "issue-$issue-*" "fix-$issue" 2>/dev/null | sed 's/^[*+ ]*//'; } )
  # Every pull request of this branch, any state (a squash merge leaves no commit of the branch's own that main lacks,
  # so a branch whose only pull requests ended is free of its claim, whatever it is named, #2259).
  # Asked per branch by name (head=OWNER:BRANCH), never by paging the newest pull requests, so a branch whose pull
  # request is older than any page still reads as ended (#3360).
  pr_branches=
  [ -z "$fix_head" ] || branches=$(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | awk -v h="$fix_head" '$0 != h')
  for cb_b in $(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | sort -u); do
    pr_branches="$pr_branches$(gh api "repos/{owner}/{repo}/pulls?head={owner}:$cb_b&state=all&per_page=100" --jq "$CLAIM_CARRIES_JQ"'.[] | [.head.ref, .state, carries] | @tsv' 2>/dev/null)
"
  done
  # A branch named for the issue whose every commit is already on main and that has no pull request, open or closed, is a
  # leftover nobody works on (#4817): it is no reason to refuse, in any form of the claim; a note names it instead. One with a
  # commit main lacks, or a pull request, still counts.
  for cb_b in $(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | sort -u); do
    printf '%s\n' "$pr_branches" | tr -d '\r' | awk -F'\t' -v b="$cb_b" '$1 == b { f = 1 } END { exit !f }' && continue
    cb_own=
    for cb_ref in "refs/heads/$cb_b" "refs/remotes/origin/$cb_b"; do
      gitb rev-parse -q --verify "$cb_ref" >/dev/null 2>&1 || continue
      cb_n=$(gitb rev-list --count "refs/remotes/origin/main..$cb_ref" 2>/dev/null | tr -d '\r')
      case "$cb_n" in ''|*[!0-9]*) cb_own=unknown ;; 0) ;; *) cb_own=yes ;; esac
    done
    [ -z "$cb_own" ] || continue
    gitb rev-parse -q --verify refs/heads/$cb_b >/dev/null 2>&1 || gitb rev-parse -q --verify "refs/remotes/origin/$cb_b" >/dev/null 2>&1 || continue
    echo "note: the branch $cb_b has no commit of its own and no pull request; it is a leftover, not work, so it does not stop this claim" >&2
    branches=$(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | awk -v h="$cb_b" '$0 != h')
  done
  claim_busy_reason "$issue" "$pulls" "$branches" "$pr_branches"
}

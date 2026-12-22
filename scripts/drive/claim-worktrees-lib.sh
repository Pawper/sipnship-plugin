#!/bin/sh
# The other worktrees of this checkout that hold a change's branch, for claim.sh's fix form (#3841). Runs git; uses the
# caller's gitb.

# claim_worktrees BRANCH MINUTES: each other worktree of this checkout with BRANCH out and work not pushed (files its
# status lists, or commits its remote-tracking branch lacks), one line each: "live<TAB>PATH" while its HEAD reflog or a file
# its status lists changed within MINUTES (an agent is at work there), else "old<TAB>PATH<TAB>KIND<TAB>SHORT HASHES": KIND
# "behind" when its index differs from the branch's commit (the branch moved on under it: what it lists is no one's work,
# only an old checkout), "left" when only uncommitted files nobody has touched lately remain, "clean" with none; HASHES the branch's own
# commits its remote lacks. A worktree whose git read fails, or whose top level is not itself (a folder that lost its .git
# link inside another checkout reads as that checkout), holds nothing. Status is read without optional locks.
claim_worktrees() {
  [ -n "$1" ] || return 0
  cw_here=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  gitb worktree list --porcelain 2>/dev/null | tr -d '\r' | awk -v b="refs/heads/$1" 'index($0, "worktree ") == 1 { p = substr($0, 10) } $0 == "branch " b { print p }' | while IFS= read -r cw_p; do
    [ -n "$cw_p" ] && [ -d "$cw_p" ] && [ "$cw_p" != "$cw_here" ] || continue
    [ "$(gitb -C "$cw_p" rev-parse --show-toplevel 2>/dev/null | tr -d '\r')" = "$cw_p" ] || continue
    cw_st=$(gitb --no-optional-locks -C "$cw_p" status --porcelain 2>/dev/null | tr -d '\r')
    cw_new=$(gitb -C "$cw_p" rev-list --abbrev-commit "refs/remotes/origin/$1..HEAD" 2>/dev/null | tr -d '\r' | tr '\n' ' ' | sed 's/ *$//')
    [ -n "$cw_st" ] || [ -n "$cw_new" ] || continue
    cw_gd=$(gitb -C "$cw_p" rev-parse --absolute-git-dir 2>/dev/null | tr -d '\r')
    cw_live=
    [ -z "$cw_gd" ] || cw_live=$( { printf '%s\n' "$cw_gd/logs/HEAD"; printf '%s\n' "$cw_st" | cut -c4- | sed 's/.* -> //; s/^"//; s/"$//' | head -n 200 | while IFS= read -r cw_f; do [ -z "$cw_f" ] || printf '%s/%s\n' "$cw_p" "$cw_f"; done; } | while IFS= read -r cw_f; do [ -e "$cw_f" ] && find "$cw_f" -prune -mmin "-$2" 2>/dev/null | head -n 1; done | head -n 1)
    cw_kind=clean; [ -z "$cw_st" ] || { cw_kind=left; gitb --no-optional-locks -C "$cw_p" diff --cached --quiet 2>/dev/null || cw_kind=behind; }
    if [ -n "$cw_live" ]; then printf 'live\t%s\n' "$cw_p"; else printf 'old\t%s\t%s\t%s\n' "$cw_p" "$cw_kind" "$cw_new"; fi
  done
}

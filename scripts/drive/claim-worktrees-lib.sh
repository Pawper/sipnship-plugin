#!/bin/sh
# The other worktrees of this checkout that hold a change's branch, for claim.sh's fix form (#3841). Runs git; uses the
# caller's gitb.
# Commits already on a side branch (fixside/, a refused push's own place) are sent, so they hold nothing (#5874).

# claim_mark KIND NUMBER: keeps the time KIND ("released" or "turned-away") last happened to an issue or change, in the
# checkout's own git folder, which every worktree of it shares. claim_mark_at prints it, or nothing.
claim_mark_dir() { cm_git=$(git rev-parse --git-common-dir 2>/dev/null | tr -d '\r'); [ -n "$cm_git" ] && printf '%s/sipnship-claims\n' "$cm_git"; }
claim_mark() { cm_dir=$(claim_mark_dir) || return 0; mkdir -p "$cm_dir" 2>/dev/null && date +%s > "$cm_dir/$1-$2"; return 0; }
claim_mark_at() { cm_dir=$(claim_mark_dir) || return 0; [ ! -f "$cm_dir/$1-$2" ] || tr -d '\r' < "$cm_dir/$1-$2" | grep -x '[0-9][0-9]*'; return 0; }

# claim_boot_at: the second the computer last started, or nothing when it cannot be read. CLAIM_BOOT_AT sets it (tests do).
# An agent at work cannot have started before it, so a folder untouched since then was left by one that no longer exists (#6241).
claim_boot_at() {
  [ -z "${CLAIM_BOOT_AT:-}" ] || { printf '%s\n' "$CLAIM_BOOT_AT"; return 0; }
  cb_up=$(cut -d' ' -f1 /proc/uptime 2>/dev/null | cut -d. -f1 | tr -d '\r')
  case "$cb_up" in ''|*[!0-9]*) return 0 ;; esac
  echo $(( $(date +%s) - cb_up ))
}

# claim_worktrees BRANCH MINUTES: each other worktree of this checkout with BRANCH out and work not pushed (files its
# status lists, or commits its remote-tracking branch lacks), one line each: "live<TAB>PATH" while its HEAD reflog or a file
# its status lists changed within MINUTES (an agent is at work there), else "old<TAB>PATH<TAB>KIND<TAB>SHORT HASHES": KIND
# "behind" when its index differs from the branch's commit (the branch moved on under it: what it lists is no one's work,
# only an old checkout), "left" when only uncommitted files nobody has touched lately remain, "clean" with none; HASHES the branch's own
# commits its remote lacks. A worktree whose git read fails, or whose top level is not itself (a folder that lost its .git
# link inside another checkout reads as that checkout), holds nothing. Status is read without optional locks.
claim_worktrees() {
  [ -n "$1" ] || return 0
  cw_min=$2; cw_boot=$(claim_boot_at)
  case "$cw_boot" in ''|*[!0-9]*) ;; *) cw_since=$(( ($(date +%s) - cw_boot + 59) / 60 )); [ "$cw_since" -ge 0 ] || cw_since=0; [ "$cw_since" -ge "$cw_min" ] || cw_min=$cw_since ;; esac
  cw_here=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  gitb worktree list --porcelain 2>/dev/null | tr -d '\r' | awk -v b="refs/heads/$1" 'index($0, "worktree ") == 1 { p = substr($0, 10) } $0 == "branch " b { print p }' | while IFS= read -r cw_p; do
    [ -n "$cw_p" ] && [ -d "$cw_p" ] && [ "$cw_p" != "$cw_here" ] || continue
    [ "$(gitb -C "$cw_p" rev-parse --show-toplevel 2>/dev/null | tr -d '\r')" = "$cw_p" ] || continue
    cw_st=$(gitb --no-optional-locks -C "$cw_p" status --porcelain 2>/dev/null | tr -d '\r')
    cw_new=$(gitb -C "$cw_p" rev-list --abbrev-commit HEAD --not "refs/remotes/origin/$1" --remotes=origin/fixside 2>/dev/null | tr -d '\r' | tr '\n' ' ' | sed 's/ *$//')
    [ -n "$cw_st" ] || [ -n "$cw_new" ] || continue
    cw_gd=$(gitb -C "$cw_p" rev-parse --absolute-git-dir 2>/dev/null | tr -d '\r')
    cw_live=
    [ -z "$cw_gd" ] || cw_live=$( { printf '%s\n' "$cw_gd/logs/HEAD"; printf '%s\n' "$cw_st" | cut -c4- | sed 's/.* -> //; s/^"//; s/"$//' | head -n 200 | while IFS= read -r cw_f; do [ -z "$cw_f" ] || printf '%s/%s\n' "$cw_p" "$cw_f"; done; } | while IFS= read -r cw_f; do [ -e "$cw_f" ] && find "$cw_f" -prune -mmin "-$cw_min" 2>/dev/null | head -n 1; done | head -n 1)
    cw_kind=clean; [ -z "$cw_st" ] || { cw_kind=left; gitb --no-optional-locks -C "$cw_p" diff --cached --quiet 2>/dev/null || cw_kind=behind; }
    if [ -n "$cw_live" ]; then printf 'live\t%s\n' "$cw_p"; else printf 'old\t%s\t%s\t%s\n' "$cw_p" "$cw_kind" "$cw_new"; fi
  done
}

# A fix agent turned away by another folder's unsent work was never on the change (#5874): the time is kept for the look, a
# "Fix agent asked" note just written for it is put right in place, and the change says what is in the way. Once in 15 minutes.
# Uses the caller's fixpr, ttl, comments_page and app post functions (claim.sh).
claim_turned_away() {
  cta_at=$(claim_mark_at turned-away "$fixpr")
  claim_mark turned-away "$fixpr"
  [ -z "$cta_at" ] || [ $(( $(date +%s) - cta_at )) -ge 900 ] || return 0
  cta_words="Nobody is fixing this yet: the agent sent to it was turned away, because another folder on your computer has work on this change that has not been sent. It is tried again once that work is sent, or has sat untouched for $(( ttl / 3600 )) hours."
  cta_id=$(gh api "repos/{owner}/{repo}/issues/$fixpr/comments?$(comments_page $fixpr)" --jq '.[] | select((.body | startswith("Fix agent asked")) and (now - (.created_at | fromdateiso8601) < 900)) | .id' 2>/dev/null | tr -d '\r' | tail -n 1)
  case "$cta_id" in ''|*[!0-9]*) ;; *) app_patch_claim_text "$cta_id" "Fix agent turned away: $cta_words" service >/dev/null 2>&1 || app_patch_claim_text "$cta_id" "Fix agent turned away: $cta_words" gh >/dev/null 2>&1 ;; esac
  app_post_note_text "$fixpr" "$cta_words" "the drive" >/dev/null 2>&1
}

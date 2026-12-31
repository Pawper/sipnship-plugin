#!/bin/sh
# Helpers for the drive's check that it can make a worktree before it starts
# an agent (specs/023-drive-on-work). A drive tick woken on a self-hosted
# runner runs as the runner's service account, which may not reach the folder
# the project keeps its worktrees in; every agent it started would fail at
# its first step. Everything here is pure except the two probes and
# the claim's check.

# worktrees_dir_from PORCELAIN
# PORCELAIN is `git worktree list --porcelain`. Print the folder that holds
# the project's linked worktrees: the parent they share. The first entry is
# the main checkout and Claude Code's own `.claude/worktrees` are left out.
# Nothing when no linked worktree exists or they do not share one parent.
worktrees_dir_from() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^worktree / { n++; if (n == 1) next; p = substr($0, 10); if (p ~ /\/\.claude\/worktrees\//) next
      sub(/\/[^\/]*$/, "", p); if (dir == "") dir = p; else if (dir != p) mixed = 1 }
    END { if (dir != "" && !mixed) print dir }'
}

# worktrees_dir_pick CONFIGURED PORCELAIN MAIN_ROOT
# The project's worktrees folder: the `worktreesDir` the project's drive
# config names, else the parent its existing worktrees share, else the
# folder named like the project in a `worktrees` folder beside the project's
# own (MAIN_ROOT/../worktrees/NAME).
worktrees_dir_pick() {
  if [ -n "$1" ]; then printf '%s\n' "$1"; return 0; fi
  _wd=$(worktrees_dir_from "$2")
  if [ -n "$_wd" ]; then printf '%s\n' "$_wd"; return 0; fi
  _wm=${3%/}
  printf '%s/worktrees/%s\n' "${_wm%/*}" "${_wm##*/}"
}

# worktree_probe DIR
# Print "ok" when a worktree could be made in DIR, else "denied", with what
# the failing command said on the error stream. It makes a
# NEW folder under DIR, named for this run (an old probe folder is never
# reused: it proves nothing about a folder that does not exist yet, which is
# what every worktree is), writes an empty file in it, then takes both away
# again, the probe's own and empty; if that fails the folder stays, small and
# plainly the probe's. A DIR that does not exist yet is made (git makes it
# too); when that fails it is denied.
worktree_probe() {
  wp_err=$(mkdir -p "$1" 2>&1) || { printf '%s\n' "$wp_err" >&2; echo denied; return 0; }
  wp_new="$1/.write-probe-$(date +%s)-$$"
  wp_err=$(mkdir "$wp_new" 2>&1) || { printf '%s\n' "$wp_err" >&2; echo denied; return 0; } # mkdir-ok: no other caller has this name
  wp_err=$( { : >> "$wp_new/probe"; } 2>&1 ) || { rmdir "$wp_new" 2>/dev/null; printf '%s\n' "$wp_err" >&2; echo denied; return 0; }
  rm -f "$wp_new/probe" 2>/dev/null; rmdir "$wp_new" 2>/dev/null
  echo ok
}

# worktree_git_probe ROOT DIR
# Print "ok" when git can make a worktree of ROOT's repository in DIR, else
# "denied-git" with git's own words on the error stream. Writing a file in DIR is not enough (#5680): git also writes
# in the repository's own git folder, and refuses a repository another
# account owns. It makes the worktree an agent's first step makes, detached
# and with no files checked out, then removes that one again. A ROOT with no
# repository or no commit yet has nothing to ask git about.
worktree_git_probe() {
  if ! wg_err=$(git -C "$1" rev-parse --git-dir 2>&1); then
    if [ -e "$1/.git" ]; then printf '%s\n' "$wg_err" >&2; echo denied-git; else echo ok; fi
    return 0
  fi
  git -C "$1" rev-parse -q --verify HEAD >/dev/null 2>&1 || { echo ok; return 0; }
  wg_new="$2/.write-probe-git-$(date +%s)-$$"
  case "$wg_new" in /*|?:*) ;; *) wg_new="$(cd "$1" && pwd)/$wg_new" ;; esac
  wg_err=$(git -C "$1" worktree add -q --no-checkout --detach "$wg_new" HEAD 2>&1) || { printf '%s\n' "$wg_err" >&2; echo denied-git; return 0; }
  git -C "$1" worktree remove --force "$wg_new" >/dev/null 2>&1
  echo ok
}

# worktree_try ROOT DIR
# One whole try: the folder, then git. The last line is the probe's word;
# anything before it is why it failed.
worktree_try() {
  wt_word=$(worktree_probe "$2")
  [ "$wt_word" != ok ] || wt_word=$(worktree_git_probe "$1" "$2")
  printf '%s\n' "$wt_word"
}

# worktree_check ROOT DIR ACCOUNT
# The whole check, as worktree_access_report prints it. A try that fails is
# made once more, after a short pause, before anything is held: a busy
# machine fails a try that works a moment later (#7079). The report carries
# what the second try said, or the first when the second said nothing.
# WORKTREE_ACCESS_PAUSE is the pause in seconds.
worktree_check() {
  wk_first=$(worktree_try "$1" "$2" 2>&1)
  case "$(printf '%s\n' "$wk_first" | tail -n 1)" in ok) echo ok; return 0 ;; esac
  sleep "${WORKTREE_ACCESS_PAUSE:-5}"
  wk_out=$(worktree_try "$1" "$2" 2>&1)
  wk_word=$(printf '%s\n' "$wk_out" | tail -n 1)
  [ "$wk_word" != ok ] || { echo ok; return 0; }
  wk_why=$(printf '%s\n' "$wk_out" | sed '$d')
  [ -n "$wk_why" ] || wk_why=$(printf '%s\n' "$wk_first" | sed '$d')
  worktree_access_report "$wk_word" "$2" "$3" "$wk_why"
}

# worktree_claim_hold HERE
# A claim's check (claim.sh): every starter claims before it starts an agent,
# whatever road it came by, so a run that cannot make a worktree claims
# nothing (#5680). Fails, saying nothing, when a worktree can be made; else
# prints why in plain words, with the detail line on the error stream.
worktree_claim_hold() {
  wh_out=$(sh "$1/worktree-access.sh")
  case "$wh_out" in held:*) ;; *) return 1 ;; esac
  printf '%s\n' "$wh_out" | sed -n 's/^detail: /note: /p' >&2
  printf '%s\n' "$wh_out" | sed -n 's/^held: //p'
}

# worktree_access_report PROBE DIR ACCOUNT [WHY]
# PROBE is worktree_probe's or worktree_git_probe's word; WHY is what the
# failing command said. Prints "ok" or, when denied, three lines the drive
# passes on: "held: ..." (the approval's line), "waits: ..." (the round's line
# on the dashboard, plain words, no account or path) and "detail: ..." (the
# secondary line, which may name the account and folder, and keeps WHY). Only
# a WHY that is a refusal, or no WHY at all, says the run is not allowed; any
# other says the try failed, and the next look tries again.
worktree_access_report() {
  if [ "$1" = ok ]; then echo ok; return 0; fi
  wr_why=$(printf '%s' "${4:-}" | tr '\r\n' '  ' | cut -c 1-300 | sed 's/ *$//')
  case "$(printf '%s' "$wr_why" | tr '[:upper:]' '[:lower:]')" in
    ''|*'permission denied'*|*'access is denied'*|*'not permitted'*|*'read-only file system'*|*'dubious ownership'*)
      echo "held: no agent can be started from here yet, because this machine's scheduled run is not allowed to make working folders"
      echo "waits: a session on your own machine to start the agents; proposing, landing and tidying go on meanwhile"
      wr_next="the fix is in SETUP.md" ;;
    *)
      echo "held: no agent can be started from here yet, because this machine could not make a working folder just now"
      echo "waits: the next look to try the working folder again; proposing, landing and tidying go on meanwhile"
      wr_next="the next look tries again" ;;
  esac
  wr_could="could not create files in"; [ "$1" != denied-git ] || wr_could="git could not make a worktree in"
  echo "detail: $wr_could ${2:-the worktrees folder} as ${3:-the account this run uses}${wr_why:+ (it said: $wr_why)}; $wr_next"
}

# hold_no_worktree GOALS ACCESS
# GOALS are approved goal lines; ACCESS is worktree_access_report's output.
# When access is fine the goals print unchanged. Otherwise every goal that
# needs a worktree (dispatch, merge-main, fix, start-next, start-now) is
# dropped and one "held:" line takes its place; goals that need none go
# ahead. The detail line is the drive's to post, never a goal: it goes to the
# error stream as a "note:", so a held result keeps why the try failed.
hold_no_worktree() {
  case "$2" in
    ok*|'') printf '%s\n' "$1"; return 0 ;;
  esac
  printf '%s\n' "$2" | sed -n 's/^detail: /note: /p' >&2
  _why=$(printf '%s\n' "$2" | sed -n 's/^held: //p' | head -n 1)
  printf '%s\n' "$1" | awk -v why="$_why" '
    /^(dispatch|merge-main|fix|start-next|start-now) / { held++; next }
    NF > 0 { print }
    END { if (held) print "held: " held " goal(s) not started, " why }'
}

#!/bin/sh
# The drive's own checkout kept level with main. Sourced by wake-check.sh and plan.sh.
# wake-check.sh runs this before drive-lib.sh is ever sourced (#3315), so this file binds its own git reads rather
# than counting on gitb (drive-lib.sh) already being defined.
type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-120}" git "$@"; else git "$@"; fi; }

# checkout_behind_main
# How many commits the current checkout's HEAD sits behind the remote's
# main, after a quiet, bounded fetch; empty when it cannot be read (no
# remote, no network) or when it is already level. Read-only.
checkout_behind_main() {
  git remote get-url origin >/dev/null 2>&1 || return 0
  if command -v timeout >/dev/null 2>&1; then GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never timeout -k 5 30 git fetch -q origin main >/dev/null 2>&1 || true
  else GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git fetch -q origin main >/dev/null 2>&1 || true
  fi
  git rev-parse --verify -q origin/main >/dev/null 2>&1 || return 0
  cb_n=$(gitb rev-list --count HEAD..origin/main 2>/dev/null)
  case "$cb_n" in ''|0|*[!0-9]*) return 0 ;; esac
  printf '%s\n' "$cb_n"
}

# checkout_level_with_main
# Brings the current checkout's HEAD level with the remote's main by a
# fast-forward only, when it is behind and the checkout is on main
# (specs/025-drive-wake, #3315): the drive's own checkout, left behind for
# hours with nothing saying so, reads every fact the tick gathers after it
# as stale as it was itself. Prints nothing while off main, already level,
# or once it has moved; one line, "checkout: N commit(s) behind main and
# could not be brought level with it", when a fast-forward is not possible
# (local changes, a diverged history, or no network), so the tick says
# plainly when what it reads may still be stale. Never stops the tick.
checkout_level_with_main() {
  [ "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" = main ] || return 0
  cl_behind=$(checkout_behind_main)
  [ -n "$cl_behind" ] || return 0
  if git merge --ff-only -q origin/main >/dev/null 2>&1; then return 0; fi
  # An untracked copy of a file main now brings, byte for byte the same, is moved aside and the move tried again (#5185).
  cl_aside=.scratch/drive/moved-aside/$(date +%Y%m%d-%H%M%S); cl_moved=$(checkout_move_twins "$cl_aside")
  if [ -n "$cl_moved" ]; then
    if git merge --ff-only -q origin/main >/dev/null 2>&1; then
      printf 'checkout: copies of files main now has were moved aside to %s\n' "$cl_aside" >&2
      checkout_restore_moved "$cl_moved"; return 0
    fi
    printf '%s\n' "$cl_moved" | while IFS= read -r cl_f; do mv "$cl_aside/$cl_f" "$cl_f"; done  # still blocked: put back as they were
  fi
  printf 'checkout: %s commit%s behind main and could not be brought level with it: %s\n' "$cl_behind" "$([ "$cl_behind" = 1 ] && echo '' || echo s)" "$(checkout_blocked_why)"
}

# checkout_restore_moved FILES: after the move level with main, each file that was moved aside is checked to be there
# with main's content (#6319). One that is missing or changed (another look moving and merging at the same moment can
# leave it so) is brought back from main; one that still cannot be is named on stderr, never left silent.
checkout_restore_moved() {
  printf '%s\n' "$1" | while IFS= read -r cr_f; do
    [ -n "$cr_f" ] || continue
    [ -f "$cr_f" ] && [ "$(git hash-object --path="$cr_f" "$cr_f" 2>/dev/null)" = "$(git rev-parse -q --verify "HEAD:$cr_f" 2>/dev/null)" ] && continue
    git checkout -q HEAD -- "$cr_f" >/dev/null 2>&1 || true
    [ -f "$cr_f" ] || printf 'checkout: %s was moved aside and could not be put back from main\n' "$cr_f" >&2
  done
}

# checkout_stall LINE: checkout_level_with_main's line as the round's "stall:" line, which the Work tab says.
checkout_stall() {
  [ -n "$1" ] || return 0
  printf "stall: your drive's copy of the project is %s\n" "${1#checkout: }"
}

# checkout_untracked_in_way: the files not tracked here that main now tracks, one a line.
checkout_untracked_in_way() {
  cu_new=$(git -c core.quotePath=false diff --name-only --no-renames --diff-filter=A HEAD origin/main 2>/dev/null)
  [ -n "$cu_new" ] || return 0
  git -c core.quotePath=false ls-files --others --exclude-standard 2>/dev/null | CU_NEW=$cu_new awk 'BEGIN { n = split(ENVIRON["CU_NEW"], a, "\n"); for (i = 1; i <= n; i++) new[a[i]] = 1 } $0 in new'
}

# checkout_move_twins DIR: each untracked file in the way whose content is exactly what main brings is moved under DIR
# (never deleted), its name printed.
checkout_move_twins() {
  checkout_untracked_in_way | while IFS= read -r ct_f; do
    [ -f "$ct_f" ] || continue
    ct_theirs=$(git rev-parse -q --verify "origin/main:$ct_f" 2>/dev/null) || continue
    [ "$(git hash-object --path="$ct_f" "$ct_f" 2>/dev/null)" = "$ct_theirs" ] || continue
    mkdir -p "$1/$(dirname "$ct_f")" 2>/dev/null && mv "$ct_f" "$1/$ct_f" && printf '%s\n' "$ct_f"
  done
}

# checkout_blocked_why: what stands in the way of the fast-forward, in plain words, with the one step that fixes it.
checkout_blocked_why() {
  cw_own=$(gitb rev-list --count origin/main..HEAD 2>/dev/null)
  case "$cw_own" in
    ''|0|*[!0-9]*) ;;
    *) printf 'it has %s commit(s) of its own that main does not; move them to a branch of their own and the next look catches up\n' "$cw_own"; return 0 ;;
  esac
  cw_main=$(git -c core.quotePath=false diff --name-only --no-renames HEAD origin/main 2>/dev/null)
  cw_files=$( { git -c core.quotePath=false diff --name-only --no-renames HEAD 2>/dev/null | CW_MAIN=$cw_main awk 'BEGIN { n = split(ENVIRON["CW_MAIN"], a, "\n"); for (i = 1; i <= n; i++) m[a[i]] = 1 } $0 in m'; checkout_untracked_in_way; } | sed '/^$/d' | sort -u)
  if [ -z "$cw_files" ]; then echo 'git would not move it forward; run git merge --ff-only origin/main there to see why'; return 0; fi
  printf '%s\n' "$cw_files" | awk '{ n++; if (n <= 2) s = s (n > 1 ? ", " : "") $0 } END { if (n > 2) s = s " and " (n - 2) " more"; printf "files here are in the way (%s); run git stash -u there to set them aside, and the next look catches up\n", s }'
}

#!/bin/sh
# A change that is behind main in files it touches (#3701). Its own checks ran
# on its branch as pushed; when main has since changed a file it also changes,
# that green says nothing about green on main, and joining a batch on it turned
# whole batches red. Such a change is brought up to date with main and checked
# again first, and joins a later batch when those checks pass.
# Sourced by scripts/ci/merge-queue.sh; functions only.

# behind_overlap PRFILES MAINFILES RULES FREE: the files in both lists (one path
# a line), leaving out those whose class is in FREE (the rerun-free ones, such
# as specs, which main changing never makes a green change stale). Pure.
behind_overlap() {
  bo_main=$(printf '%s\n' "$2" | tr -d '\r')
  printf '%s\n' "$1" | tr -d '\r' | while IFS= read -r bo_f; do
    [ -n "$bo_f" ] || continue
    printf '%s\n' "$bo_main" | grep -qxF -- "$bo_f" || continue
    bo_c=$(classify_paths "$bo_f" "$3")
    case " $4 " in *" $bo_c "*) continue ;; esac
    printf '%s\n' "$bo_f"
  done
}

# behind_main_blocks PR WT: why PR may not join this batch yet, or nothing. It
# reads only what the batch checkout already has (the PR's fetched head and
# origin/base); the one write is GitHub's update-branch, REST. Not asked of a
# halving's fixed halves, and at most one update runs at a time.
behind_main_blocks() {
  # Off unless a project turns it on (#3821): while most changes add to the same few shared files, every change is
  # behind main in one of them after every landing, and this rule lands them one at a time.
  [ "${QUEUE_BEHIND_CHECK:-off}" = on ] || return 0
  [ -z "${QUEUE_HALVING:-}" ] || return 0
  bm_ref="refs/queue/pr-$1"
  bm_mb=$(gitb -C "$2" merge-base "origin/$base" "$bm_ref" 2>/dev/null) || return 0
  [ -n "$bm_mb" ] && [ "$bm_mb" != "$(gitb -C "$2" rev-parse "origin/$base" 2>/dev/null)" ] || return 0
  bm_over=$(behind_overlap "$(gitb -C "$2" diff --name-only "$bm_mb" "$bm_ref" 2>/dev/null)" "$(diff_names_quiet_filter "$(gitb -C "$2" diff --name-only "$bm_mb" "origin/$base" 2>/dev/null)")" "$rules" "$(rerun_free_classes "$rules")")
  [ -n "$bm_over" ] || return 0
  bm_first=$(printf '%s\n' "$bm_over" | head -n 1)
  # The queue runs under set -e, and a read that finds nothing (no update recorded yet) must not end the batch.
  bm_ib=$(update_inflight_block "$1" || true)
  if [ -n "$bm_ib" ]; then printf 'main has changed %s, which this change also changes; %s\n' "$bm_first" "$bm_ib"; return 0; fi
  bm_head=$(pr_field "$1" 2 || true)
  if ! gh_write api -X PUT "repos/{owner}/{repo}/pulls/$1/update-branch" >/dev/null 2>"$gh_err"; then
    rate_stop
    printf 'main has changed %s, which this change also changes, and GitHub would not bring it up to date: %s\n' "$bm_first" "$(head -n 1 "$gh_err" 2>/dev/null)"
    return 0
  fi
  update_inflight_record "$1" "$bm_head"
  printf 'being checked against main: main has changed %s (%s file(s) in all) that this change also changes since its checks ran, so it is brought up to date and checked again, and joins a later batch when those pass\n' "$bm_first" "$(printf '%s\n' "$bm_over" | grep -c .)"
}

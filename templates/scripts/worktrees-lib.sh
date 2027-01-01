#!/bin/sh
# Pure helpers for the worktree script and the merge queue. No git, no gh;
# text in, text out.

# worktree_branches PORCELAIN
# PORCELAIN is the output of git worktree list --porcelain. Print one line
# per worktree after the first (the main checkout): "path<TAB>branch". A
# detached worktree has an empty branch.
worktree_branches() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^worktree / { if (n > 1) print path "\t" branch; n++; path = substr($0, 10); branch = "" }
    /^branch / { branch = substr($0, 8); sub(/^refs\/heads\//, "", branch) }
    END { if (n > 1) print path "\t" branch }'
}

# worktree_for_branch PATH_BRANCH BRANCH
# Print the path of the worktree that has BRANCH checked out, or nothing.
worktree_for_branch() {
  printf '%s\n' "$1" | awk -F'\t' -v b="$2" 'NF >= 2 && $2 == b { print $1; exit }'
}

# prunable_worktrees PATH_BRANCH ENDED [ONLY_BRANCH]
# PATH_BRANCH is the output of worktree_branches. ENDED is one branch name
# per line whose work has ended (merged, or closed with its ending). Print
# the paths of worktrees whose branch is in ENDED, one per line. With
# ONLY_BRANCH, consider that branch alone. A worktree with no branch is
# never prunable here; the audit names it.
prunable_worktrees() {
  printf '%s\n' "$1" | awk -F'\t' -v merged="$2" -v only="$3" '
    BEGIN { n = split(merged, m, "\n"); for (i = 1; i <= n; i++) { b = m[i]; gsub(/^[ \t*+]+|[ \t\r]+$/, "", b); if (b != "") ok[b] = 1 } }
    NF >= 2 && $2 != "" && ($2 in ok) && (only == "" || $2 == only) { print $1 }'
}

# detached_worktrees PATH_BRANCH
# Print the paths of worktrees with no branch.
detached_worktrees() {
  printf '%s\n' "$1" | awk -F'\t' 'NF >= 1 && $1 != "" && $2 == "" { print $1 }'
}

# worktree_places PATH_BRANCH
# Print each folder that holds worktrees with how many it holds, most
# first: "312<TAB>C:/Users/me/Documents/GitHub".
worktree_places() {
  printf '%s\n' "$1" | tr '\\' '/' | awk -F'\t' '
    NF >= 1 && $1 != "" { p = $1; sub(/\/[^\/]*$/, "", p); if (p ~ /\/\.claude\/worktrees$/) p = p " (Claude Code'"'"'s, for dispatched agents)"; c[p]++ }
    END { for (p in c) printf "%d\t%s\n", c[p], p }' | sort -rn
}

# is_worktrees_folder DIR [MAIN]
# True for a folder that is for worktrees: it, or the folder it is in, is
# named for worktrees, and the main checkout is not inside it. A batch folder
# or a hand-made worktree beside the main checkout registers the folder that
# holds every project, and nothing in that one is ever a leftover.
is_worktrees_folder() {
  case "${2:-}/" in "$1"/*) return 1 ;; esac
  wf_up=${1%/*}
  case "${1##*/}/${wf_up##*/}" in *[Ww]orktrees*) return 0 ;; esac
  return 1
}

# record_worktrees RECORD PATH_BRANCH
# RECORD is the file that remembers, one path per line, every folder this
# project has had as a worktree and that is still on disk. Add the ones in
# PATH_BRANCH and forget the ones that are gone.
record_worktrees() {
  [ -n "$1" ] || return 0
  rw_all=$({ cat "$1" 2>/dev/null || true; printf '%s\n' "$2" | awk -F'\t' '{ print $1 }'; } | tr -d '\r' | tr '\\' '/' | sort -u | while IFS= read -r rw_p; do
    [ -z "$rw_p" ] || [ ! -d "$rw_p" ] || printf '%s\n' "$rw_p"
  done)
  printf '%s\n' "$rw_all" 2>/dev/null > "$1.$$" && mv -f "$1.$$" "$1" 2>/dev/null || true
}

# leftover_folders RECORDED PATH_BRANCH [MAIN]
# What a removal that stopped on an installed node_modules leaves behind,
# which git no longer lists. Only a folder in RECORDED, one this project had
# as a worktree, can be one: any other folder, whoever made it, is left
# where it is. It also has to sit in a worktrees folder, have something in
# it, be no checkout and hold none, hold no registered worktree and not be
# where ended ones were moved aside.
leftover_folders() {
  lv_pairs=$(printf '%s\n' "$2" | tr '\\' '/')
  lv_main=$(printf '%s' "${3:-}" | tr '\\' '/')
  printf '%s\n' "$1" | tr -d '\r' | tr '\\' '/' | sort -u | while IFS= read -r f; do
    [ -n "$f" ] && [ -d "$f" ] && [ ! -e "$f/.git" ] || continue
    is_worktrees_folder "${f%/*}" "$lv_main" || continue
    case "$f" in *-ended) continue ;; esac
    case "$lv_main/" in "$f"/*) continue ;; esac
    [ -n "$(ls -A "$f" 2>/dev/null)" ] || continue
    for g in "$f"/*/.git "$f"/*/*/.git; do [ ! -e "$g" ] || continue 2; done
    printf '%s\n' "$lv_pairs" | awk -F'\t' -v f="$f/" 'index($1 "/", f) == 1 { found = 1 } END { exit !found }' || printf '%s\n' "$f"
  done
}

# aside_place PATH
# The one place a folder git no longer lists is moved to: a sibling of the
# worktrees folder named for it with "-ended" added, so no scan of the
# worktrees folder ever reads it as another leftover. Prints the new path,
# numbered when the name is taken. Nothing is deleted.
aside_place() {
  dir=$(dirname "$1"); base=$(basename "$1"); dest="$dir-ended/$base"; n=1
  while [ -e "$dest" ]; do n=$((n + 1)); dest="$dir-ended/$base-$n"; done
  printf '%s\n' "$dest"
}

# move_aside PATH
# Move a folder to its aside_place; prints where it went, returns non-zero
# when the move failed. A rename on one disk, so thousands of files cost nothing.
move_aside() {
  dest=$(aside_place "$1")
  mkdir -p "$(dirname "$dest")" 2>/dev/null && mv "$1" "$dest" 2>/dev/null || return 1
  printf '%s\n' "$dest"
}

# dirty_non_scratch PORCELAIN [SCRATCH]
# The same test the plugin'\''s stop hook uses: paths from git status
# --porcelain that are modified or untracked and not inside the scratch
# folder (default ".scratch"), one per line.
dirty_non_scratch() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v scratch="${2:-.scratch}" '
    length($0) > 3 {
      p = substr($0, 4)
      if (p ~ / -> /) sub(/^.* -> /, "", p)
      gsub(/^"|"$/, "", p)
      if (index(p, scratch "/") == 1 || p == scratch) next
      if (p ~ /(^|\/)[^\/]*\.stackdump$/) next
      print p
    }'
}

# pr_ends LINES KIND
# LINES is "merged<TAB>branch" or "closed<TAB>branch" per ended pull
# request. Print the branch names of KIND (merged or closed), one per line.
pr_ends() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v k="$2" '$1 == k && $2 != "" { print $2 }'
}

# without_names NAMES DROP
# NAMES (one branch per line) without the ones in DROP (one per line): a
# branch with an open pull request has not ended, whatever an older one did.
without_names() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v drop="$2" '
    BEGIN { n = split(drop, d, "\n"); for (i = 1; i <= n; i++) { b = d[i]; gsub(/\r/, "", b); if (b != "") out[b] = 1 } }
    $0 != "" && !($0 in out)'
}

# unmatched_branches PATH_BRANCH ENDS OPEN_HEADS DEFAULT
# The branches of worktrees that the newest ended pull requests (ENDS, as
# pr_ends reads them) and the open ones (OPEN_HEADS, one branch per line) do
# not account for, one per line, the default branch left out. Each is one
# lookup by its own name: a pull request older than the newest thousand is
# found that way, instead of its worktree staying in the folder for good.
unmatched_branches() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v ends="$2" -v open="$3" -v def="$4" '
    BEGIN {
      n = split(ends, e, "\n"); for (i = 1; i <= n; i++) { split(e[i], kv, "\t"); if (kv[2] != "") seen[kv[2]] = 1 }
      n = split(open, o, "\n"); for (i = 1; i <= n; i++) { b = o[i]; gsub(/\r/, "", b); if (b != "") seen[b] = 1 }
    }
    NF >= 2 && $2 != "" && $2 != def && !($2 in seen) && !($2 in done) { done[$2] = 1; print $2 }'
}

# mergeable_local_branches BRANCHES MERGED PATH_BRANCH DEFAULT
# BRANCHES is one local branch per line. MERGED is the merged branch names.
# Print the local branches that are merged, are not the default branch and
# have no worktree, one per line: the ones safe to remove.
mergeable_local_branches() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v merged="$2" -v pairs="$3" -v def="$4" '
    BEGIN {
      n = split(merged, m, "\n"); for (i = 1; i <= n; i++) { b = m[i]; gsub(/^[ \t*+]+|[ \t]+$/, "", b); if (b != "") ok[b] = 1 }
      n = split(pairs, p, "\n"); for (i = 1; i <= n; i++) { split(p[i], kv, "\t"); if (kv[2] != "") held[kv[2]] = 1 }
    }
    { b = $0; gsub(/^[ \t*+]+|[ \t]+$/, "", b) }
    b != "" && b != def && (b in ok) && !(b in held) { print b }'
}

# locked_worktrees PORCELAIN
# Print the paths of worktrees git shows as locked, one per line. A running
# agent's worktree is locked for as long as it works there, so it is never
# one to clear, whatever its branch looks like.
locked_worktrees() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^worktree / { path = substr($0, 10) }
    /^locked/ { if (path != "") print path }'
}

# without_paths PATH_BRANCH PATHS
# PATH_BRANCH as worktree_branches prints it, with the lines whose path is in
# PATHS (one per line) left out. Slashes are compared as forward slashes.
without_paths() {
  printf '%s\n' "$1" | awk -F'\t' -v skip="$(printf '%s\n' "$2" | tr '\\' '/')" '
    BEGIN { n = split(skip, s, "\n"); for (i = 1; i <= n; i++) { p = s[i]; gsub(/\r/, "", p); if (p != "") out[p] = 1 } }
    { p = $1; gsub(/\\/, "/", p); if (!(p in out)) print }' | sed '/^$/d'
}

# has_own_commit REFLOG_SUBJECTS
# REFLOG_SUBJECTS is a branch's reflog, one subject per line (git reflog show
# --format=%gs). True when the branch had a commit made on it. A branch only
# created, renamed or brought up to date has none, and git still calls it
# merged, so it must never count as finished work.
has_own_commit() {
  printf '%s\n' "$1" | tr -d '\r' | grep -q '^commit'
}

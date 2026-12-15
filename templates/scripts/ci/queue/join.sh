#!/bin/sh
# Lists that join line by line, tried by the queue itself. Sourced by queue/choose.sh; functions only.

# A change whose only clash with main is in a list that joins line by line (the lists carrying merge=union in
# .gitattributes: the test parts, the mocks) is no clash. GitHub ignores that rule: it calls the change dirty and
# refuses its own merge button for it. So the queue tries the join itself, with the project's own rules, and takes
# GitHub's word only where its own join fails too.

# joined_by_rules HEAD: print the tree of main joined with HEAD under the project's own merge rules, when GitHub's
# plain join of the two clashes, the clash is in files other than the generated lists (which have their own road,
# known_heal) and the rules join them cleanly. Prints nothing and returns 1 otherwise: a change that merges
# plainly, a real clash, a git too old to try. git merge-tree merges in memory, so no checkout is touched and
# nothing is left behind, whatever the answer. The rules are main's (git 2.40 and later; an older git reads the
# queue checkout's, which is main's too).
joined_by_rules() {
  if merge_tree_plain --write-tree "origin/$base" "$1" >/dev/null 2>&1; then return 1; fi
  jr_files=$(merge_tree_plain --write-tree --name-only "origin/$base" "$1" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d' | tr -d '\r' | sed '/^$/d') || true
  [ -n "$jr_files" ] || return 1
  if command -v landing_generated_paths >/dev/null 2>&1 && printf '%s\n' "$jr_files" | grep -qxF "$(landing_generated_paths)"; then return 1; fi
  if jr_out=$( ( GIT_ATTR_SOURCE="origin/$base"; export GIT_ATTR_SOURCE; gitb merge-tree --write-tree "origin/$base" "$1" 2>/dev/null ) ); then
    printf '%s\n' "$jr_out" | head -n 1
    return 0
  fi
  return 1
}

# join_push HEAD BRANCH: put that join on the pull request's branch as a merge of main into it, pushed without force
# (a branch that moved meanwhile refuses it). This is how a change that clashes only in joined lists lands alone,
# since GitHub's own merge refuses it; in a batch the queue joins locally and none of this is needed. It costs one
# run of the change's checks on the new head, the same as a person's merge of main, and that run is what proves the
# joined lists (a block named twice still fails the suite). Prints one line and returns 0 when it pushed, 1 when not.
join_push() {
  jp_tree=$(joined_by_rules "$1") || return 1
  [ -n "$jp_tree" ] || return 1
  jp_c=$(git commit-tree "$jp_tree" -p "$1" -p "origin/$base" -m "Merge $base into the branch (lists joined line by line)" 2>/dev/null) || return 1
  gitb push -q origin "$jp_c:refs/heads/$2" >/dev/null 2>&1 || return 1
  echo "$base moved lines in a list that joins line by line; the queue joined $base into the branch, and CI runs again before it lands"
}

# join_land PR HEAD BRANCH: join_push for a change landing alone, said on its row. Returns 0.
join_land() {
  if jl_said=$(join_push "$2" "$3"); then
    batch_line "$1" "waiting" "$jl_said"
    sync_worktree "$3" 2>/dev/null || true
  else
    batch_line "$1" "not merged" "$base moved lines in a list that joins line by line, and the queue could not join them into the branch; it is tried again next round"
  fi
  return 0
}

# pr_field N COL: as state.sh's, except column 5. GitHub's dirty (a clash) reads as "behind" when the queue's own join
# of the change with main is clean (joined_by_rules), so the drain gathers the change, a batch joins it, and nothing is
# labelled blocked on GitHub's word alone. The verdict is kept for the head and the main it was tried on.
pr_field() {
  pf_v=$(pr_tsv "$1" | awk -F'\t' -v n="$2" '{ sub(/\r$/, ""); print $n }')
  if [ "$2" = 5 ] && [ "$pf_v" = dirty ] && [ -n "${flaky_dir:-}" ]; then
    pf_h=$(pr_tsv "$1" | awk -F'\t' '{ sub(/\r$/, ""); print $2 }')
    pf_m=$(gitb rev-parse -q --verify "origin/$base" 2>/dev/null) || pf_m=""
    if [ -n "$pf_h" ] && [ -n "$pf_m" ]; then
      pf_c="$flaky_dir/join-$1-$pf_h-$pf_m"
      if [ ! -f "$pf_c" ] && { gitb cat-file -e "$pf_h^{commit}" 2>/dev/null || fetch_pr_head $1 >/dev/null 2>&1; }; then
        if joined_by_rules "$pf_h" >/dev/null 2>&1; then echo yes > "$pf_c"; else echo no > "$pf_c"; fi
      fi
      if [ "$(cat "$pf_c" 2>/dev/null)" = yes ]; then pf_v=behind; fi
    fi
  fi
  printf '%s\n' "$pf_v"
}

# unstick_join PR HEAD: the unstick pass's update for a change whose clash is only in joined lists: GitHub's
# update-branch refuses it, so the join is pushed (join_push). Sets us_started when it pushed: that starts CI.
unstick_join() {
  if uj_said=$(join_push "$2" "$(pr_field "$1" 1)"); then
    say "Unsticking: #$1: $uj_said."
    sync_worktree "$(pr_field "$1" 1)"
    us_started=yes
  else
    say "Unsticking: #$1 clashes with $base only in lists that join line by line, and the queue could not push the join; tried again next drain."
    return 1
  fi
}

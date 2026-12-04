#!/bin/sh
# The lists made from the plugin's templates when a change lands, never in the change itself: the known template
# hashes (plugin/templates/KNOWN.txt) and the shipped manifest made from them
# (plugin/shipped-manifest.json). Every change that touched a template used to commit both
# again, so two green changes rewrote the same two files and conflicted, or went stale against each other, and
# batches were lost. Now a pull request only shows they would be made cleanly; the queue makes them once, for the
# tree that lands: at a batch's end (generated_refresh), on a branch the queue brings up to date
# (generated_refresh), and before a change lands alone (known_heal). A member's own copy gives way to main's in a
# batch (generated_keep), so it never conflicts the batch. Only the plugin's home has either list; everywhere else
# each function does nothing. Every function ends 0, so `x=$(f)` is safe under set -e. Loaded by batch-lib.sh.

# landing_generated_paths: the two lists, one path a line, and the manifest's old home, kept and never made: open
# changes still carry their own copy of it, which git joins line by line with main's (merge=union) into a key twice,
# so it gives way to the batch's like the lists. It goes from here with the file when the file is retired.
landing_generated_paths() { printf '%s\n' plugin/templates/KNOWN.txt plugin/shipped-manifest.json packages/service/src/shipped-manifest.generated.ts; }

# generated_since DIR REF: the newest landing on REF's first-parent line that wrote the known-hashes list; nothing
# when none. Everything that commit reaches is in the list as it stands, so a list made again over SINCE..HEAD is
# whole, even after a landing that did not make it.
generated_since() { gitb -C "$1" log -1 --first-parent --format=%H "$2" -- plugin/templates/KNOWN.txt 2>/dev/null || true; }

# generated_refresh DIR BASE: in the checkout at DIR, make both lists again for every template change since BASE
# last wrote them (known_refresh, then manifest_refresh, which reads the list it just made), each committed when it
# differs. Prints a line for each it committed; nothing when neither changed or the checkout has no list.
generated_refresh() {
  gr_from=$(generated_since "$1" "$2")
  [ -n "$gr_from" ] || return 0
  known_refresh "$1" "$gr_from" || true
  manifest_refresh "$1" "$gr_from" || true
  return 0
}

# generated_keep DIR GOOD: after a member merges into the batch at DIR, its own copy of either list gives way to
# GOOD's (the batch before it), in the same merge commit: two members' copies joined line by line can make a
# manifest that is not even whole JSON, and the batch makes both once at its end. A list the member removed stays
# removed: putting it back would undo a change that retires one. Prints one line when it put one back, nothing
# otherwise.
generated_keep() {
  gk_back=""
  for gk_p in $(landing_generated_paths); do
    gitb -C "$1" cat-file -e "$2:$gk_p" 2>/dev/null || continue
    gitb -C "$1" cat-file -e "HEAD:$gk_p" 2>/dev/null || continue
    if gitb -C "$1" diff --quiet "$2" HEAD -- "$gk_p" 2>/dev/null; then continue; fi
    if git -C "$1" checkout -q "$2" -- "$gk_p" 2>/dev/null; then gk_back="$gk_back $gk_p"; fi
  done
  [ -n "$gk_back" ] || return 0
  git -C "$1" commit -q --amend --no-edit >/dev/null 2>&1 || return 0
  echo "its own copy of$gk_back gave way to the batch's; the queue makes them once, at the batch's end"
}

# known_heal HEAD BASE BRANCH: before a change lands alone, both lists are made for the tree main will hold once
# HEAD merges (git's merge of the two, HEAD itself when it is current). Each owned template changed since BASE
# last wrote the list, whose version that tree's list lacks, is added (a change no longer commits it, and a clean
# merge of two changes to one template makes a version neither hashed), and the shipped manifest is made again
# from the result (manifest_in_tree), in one commit on BRANCH (a merge with BASE when HEAD is behind it), pushed
# without force; CI runs again before it lands, so main never holds a stale list. Prints one line when it pushed or
# could not, nothing when both are right or the checkout has no list. Run from the queue's checkout.
known_heal() {
  kh_tree=$(gitb merge-tree --write-tree "$2" "$1" 2>/dev/null) || return 0
  kh_tree=$(printf '%s\n' "$kh_tree" | head -n 1)
  gitb cat-file -e "$kh_tree:plugin/templates/KNOWN.txt" 2>/dev/null || return 0
  kh_from=$(generated_since . "$2"); [ -n "$kh_from" ] || kh_from=$2
  kh_changed=$(gitb diff --name-only "$kh_from" "$kh_tree" -- plugin/templates/ 2>/dev/null | grep -vx 'plugin/templates/KNOWN.txt') || true
  [ -n "$kh_changed" ] || return 0
  kh_list=$(gitb cat-file blob "$kh_tree:plugin/templates/KNOWN.txt" | tr -d '\r'); kh_add=""; kh_names=""
  kh_owned=$(gitb cat-file blob "$kh_tree:plugin/templates/OWNED.txt" 2>/dev/null | tr -d '\r' | awk 'NF && $1 !~ /^#/ && $1 != "default" && $1 != "feature" { print $1 }') || true
  for kh_f in $kh_changed; do
    kh_p=${kh_f#plugin/templates/}
    printf '%s\n' "$kh_owned" | grep -qxF "$kh_p" || printf '%s\n' "$kh_list" | awk -v p="$kh_p" '$1 == p { f = 1 } END { exit !f }' || continue
    gitb cat-file -e "$kh_tree:$kh_f" 2>/dev/null || continue
    kh_text=$(gitb cat-file blob "$kh_tree:$kh_f" | tr -d '\r')
    kh_line="$kh_p $(printf '%s\n' "$kh_text" | git hash-object --stdin)"
    printf '%s\n' "$kh_list" | grep -qxF "$kh_line" && continue
    kh_add=$(printf '%s\n%s' "$kh_add" "$kh_line"); kh_names="$kh_names $kh_p"
  done
  kh_idx=$(mktemp -d) || return 0
  kh_new=$kh_tree
  if [ -n "$kh_add" ]; then
    kh_new=""
    kh_blob=$(printf '%s\n%s\n' "$kh_list" "$kh_add" | sed '/^$/d' | sort -u | git hash-object -w --stdin) \
      && GIT_INDEX_FILE=$kh_idx/i git read-tree "$kh_tree" && GIT_INDEX_FILE=$kh_idx/i git update-index --cacheinfo "100644,$kh_blob,plugin/templates/KNOWN.txt" \
      && kh_new=$(GIT_INDEX_FILE=$kh_idx/i git write-tree)
  fi
  # The shipped manifest is made from that list and from the templates, so it is made again for the tree the list
  # now describes, in the same commit, in that order.
  [ -z "$kh_new" ] || kh_new=$(manifest_in_tree "$kh_new" "$kh_idx")
  rm -rf "$kh_idx"
  [ "$kh_new" != "$kh_tree" ] || return 0
  if [ -n "$kh_add" ]; then kh_why="the list of known template hashes lacked the version main would hold of$kh_names"
  else kh_why="the shipped manifest was not yet made for what main would hold"; fi
  kh_c=""; kh_msg="Make the generated template lists"
  if [ -n "$kh_new" ] && gitb merge-base --is-ancestor "$2" "$1"; then kh_c=$(git commit-tree "$kh_new" -p "$1" -m "$kh_msg" 2>/dev/null) || kh_c=""
  elif [ -n "$kh_new" ]; then kh_c=$(git commit-tree "$kh_new" -p "$1" -p "$2" -m "Merge $2 and make the generated template lists" 2>/dev/null) || kh_c=""; fi
  if [ -n "$kh_c" ] && gitb push -q origin "$kh_c:refs/heads/$3" >/dev/null 2>&1; then
    echo "$kh_why; the queue added it on the branch, and CI runs again before it lands"
  else
    echo "$kh_why, and the queue could not add it; not merged, so main stays whole"
  fi
  return 0
}

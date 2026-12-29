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

# generated_lists_only FILES: "yes" when FILES (conflicting paths, one a line) are all among the generated lists and there
# is at least one; "no" otherwise. Pure; ends 0.
generated_lists_only() {
  glo_all=$(printf '%s\n' "$1" | tr -d '\r' | sed '/^[[:space:]]*$/d')
  glo_other=$(printf '%s\n' "$glo_all" | grep -vxF "$(landing_generated_paths)") || true
  if [ -n "$glo_all" ] && [ -z "$glo_other" ]; then echo yes; else echo no; fi
}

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

# generated_take_removal DIR HEAD: a member merge stopped in DIR only over generated lists that HEAD removes (one
# retired while the batch so far had changed it) is finished by taking the removal, never by putting the file back.
# Ends 0 once committed; 1, the merge left as it stopped, when anything else conflicts.
generated_take_removal() {
  gt_un=$(gitb -C "$1" diff --name-only --diff-filter=U 2>/dev/null | tr -d '\r')
  [ -n "$gt_un" ] && [ "$(generated_lists_only "$gt_un")" = yes ] || return 1
  for gt_p in $gt_un; do
    ! gitb -C "$1" cat-file -e "$2:$gt_p" 2>/dev/null || return 1
  done
  for gt_p in $gt_un; do git -C "$1" rm -q -- "$gt_p" >/dev/null 2>&1 || return 1; done
  git -C "$1" commit -q --no-edit >/dev/null 2>&1
}

# merge_tree_plain ARGS...: git merge-tree as GitHub merges, with the repository's merge attributes ignored. The generated
# lists carry merge=union in .gitattributes, which makes git join two appended lines cleanly while GitHub reports the very
# same merge as a conflict; the queue must see what GitHub sees. Attributes are read from the empty tree instead (git
# 2.40 and later; an older git ignores the setting and merges as before, so nothing is healed there, nothing breaks).
# Prints and ends as git merge-tree does.
merge_tree_plain() ( GIT_ATTR_SOURCE=$(git hash-object -t tree /dev/null); export GIT_ATTR_SOURCE; gitb merge-tree "$@" )

# known_heal HEAD BASE BRANCH: before a change lands alone, both lists are made for the tree main will hold once
# HEAD merges (git's merge of the two, HEAD itself when it is current). Each owned template changed since BASE
# last wrote the list, whose version that tree's list lacks, is added (a change no longer commits it, and a clean
# merge of two changes to one template makes a version neither hashed), and the shipped manifest is made again
# from the result (manifest_in_tree), in one commit on BRANCH (a merge with BASE when HEAD is behind it), pushed
# without force; CI runs again before it lands, so main never holds a stale list. A change that conflicts with main
# only in the lists (as GitHub sees it, merge_tree_plain) takes main's copy of them first, never a list it removed
# itself, and the lists are made again from that; nothing is pushed when they cannot be. Prints one line when it
# pushed or could not, nothing when both are right, the checkout has no list or a file other than a list conflicts.
# Run from the queue's checkout.
known_heal() {
  kh_force=""; kh_what=list; kh_verb=conflicts
  kh_rc=0; kh_out=$(merge_tree_plain --write-tree --name-only "$2" "$1" 2>/dev/null) || kh_rc=$?
  kh_tree=$(printf '%s\n' "$kh_out" | head -n 1)
  if [ "$kh_rc" -ne 0 ]; then
    # A conflict only in the generated lists is no conflict for the change (#3837): a change that still carries its
    # own copy of them takes main's, and the lists are made again below. Any other conflict is the change's own.
    [ "$kh_rc" -eq 1 ] || return 0
    kh_conf=$(printf '%s\n' "$kh_out" | sed -n '2,$p' | sed '/^$/,$d' | tr -d '\r' | sed '/^$/d')
    [ -n "$kh_conf" ] || return 0
    kh_other=$(printf '%s\n' "$kh_conf" | grep -vxF "$(landing_generated_paths)") || true
    [ -z "$kh_other" ] || return 0
    if [ "$(printf '%s\n' "$kh_conf" | grep -c .)" -gt 1 ]; then kh_what=lists; kh_verb=conflict; fi
    kh_cant="the generated $kh_what $kh_verb with main's, and the queue could not make $( [ "$kh_what" = list ] && echo it || echo them ) again; not merged, so main stays whole"
    kh_ridx=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX") || return 0
    kh_bad=""
    GIT_INDEX_FILE=$kh_ridx/i git read-tree "$kh_tree" 2>/dev/null || kh_bad=yes
    for kh_cp in $kh_conf; do
      # A list the change itself removed stays removed (the retired manifest's old home): main's copy is put back only
      # where the change still has the file. Each update is guarded: a failed one is said, never read as "nothing to do".
      if gitb cat-file -e "$1:$kh_cp" 2>/dev/null && kh_cb=$(gitb rev-parse -q --verify "$2:$kh_cp" 2>/dev/null); then GIT_INDEX_FILE=$kh_ridx/i git update-index --add --cacheinfo "100644,$kh_cb,$kh_cp" 2>/dev/null || kh_bad=yes
      else GIT_INDEX_FILE=$kh_ridx/i git update-index --force-remove "$kh_cp" 2>/dev/null || kh_bad=yes; fi
    done
    kh_tree=""; [ -n "$kh_bad" ] || kh_tree=$(GIT_INDEX_FILE=$kh_ridx/i git write-tree 2>/dev/null) || kh_tree=""
    rm -rf "$kh_ridx"
    [ -n "$kh_tree" ] || { echo "$kh_cant"; return 0; }
    kh_force=$kh_conf
  fi
  gitb cat-file -e "$kh_tree:plugin/templates/KNOWN.txt" 2>/dev/null || return 0
  # The manifest's old home: a change landing alone carries its own copy, joined line by line with main's, which can hold
  # a key twice and fails the type-check; main's copy goes into the tree byte for byte (#3935). A change that removed
  # the file leaves it removed. Retired with the file.
  kh_oldp=packages/service/src/shipped-manifest.generated.ts; kh_oldfix=""
  if kh_ob=$(gitb rev-parse -q --verify "$2:$kh_oldp" 2>/dev/null) && kh_ot=$(gitb rev-parse -q --verify "$kh_tree:$kh_oldp" 2>/dev/null) && [ "$kh_ob" != "$kh_ot" ]; then
    kh_oidx=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX") || return 0
    kh_ot=$(GIT_INDEX_FILE=$kh_oidx/i git read-tree "$kh_tree" 2>/dev/null && GIT_INDEX_FILE=$kh_oidx/i git update-index --add --cacheinfo "100644,$kh_ob,$kh_oldp" 2>/dev/null && GIT_INDEX_FILE=$kh_oidx/i git write-tree 2>/dev/null) || kh_ot=""
    rm -rf "$kh_oidx"
    [ -z "$kh_ot" ] || { kh_tree=$kh_ot; kh_oldfix=yes; }
  fi
  kh_from=$(generated_since . "$2"); [ -n "$kh_from" ] || kh_from=$2
  kh_changed=$(gitb diff --name-only "$kh_from" "$kh_tree" -- plugin/templates/ 2>/dev/null | grep -vx 'plugin/templates/KNOWN.txt') || true
  # No template changed since the list was last made: the manifest may still be stale on main itself (a landing that
  # did not make it), so it is checked below and caught up here, not left for the next template change. A change that
  # needs nothing gets no commit: the tree is compared below.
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
  kh_idx=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX") || return 0
  kh_new=$kh_tree
  if [ -n "$kh_add" ]; then
    kh_new=""
    kh_blob=$(printf '%s\n%s\n' "$kh_list" "$kh_add" | sed '/^$/d' | sort -u | git hash-object -w --stdin) \
      && GIT_INDEX_FILE=$kh_idx/i git read-tree "$kh_tree" && GIT_INDEX_FILE=$kh_idx/i git update-index --cacheinfo "100644,$kh_blob,plugin/templates/KNOWN.txt" \
      && kh_new=$(GIT_INDEX_FILE=$kh_idx/i git write-tree)
  fi
  # The shipped manifest is made from that list and from the templates, so it is made again for the tree the list
  # now describes, in the same commit, in that order. When the generator was there and failed, main's copy of it may be
  # stale for what lands, so a list taken from main is not pushed on that.
  [ -z "$kh_new" ] || kh_new=$(manifest_in_tree "$kh_new" "$kh_idx")
  kh_mfail=""; [ ! -e "$kh_idx/failed" ] || kh_mfail=yes
  rm -rf "$kh_idx"
  if [ -n "$kh_force" ] && [ -n "$kh_mfail" ]; then echo "$kh_cant"; return 0; fi
  [ "$kh_new" != "$kh_tree" ] || [ -n "$kh_force" ] || [ -n "$kh_oldfix" ] || return 0
  if [ -n "$kh_force" ]; then kh_why="the generated $kh_what conflicted with main's, so the queue took main's copy"
  elif [ -n "$kh_add" ]; then kh_why="the list of known template hashes lacked the version main would hold of$kh_names"
  elif [ -z "$kh_oldfix" ] || [ "$kh_new" != "$kh_tree" ]; then kh_why="the shipped manifest was not yet made for what main would hold"; fi
  if [ -n "$kh_oldfix" ]; then
    if [ -n "$kh_force" ] || [ -n "$kh_add" ] || [ "$kh_new" != "$kh_tree" ]; then kh_why="$kh_why, and its copy of the old shipped list gave way to main's"
    else kh_why="its copy of the old shipped list was not main's, so it gave way to main's"; fi
  fi
  kh_c=""; kh_msg="Make the generated template lists"
  if [ -n "$kh_new" ] && gitb merge-base --is-ancestor "$2" "$1"; then kh_c=$(git commit-tree "$kh_new" -p "$1" -m "$kh_msg" 2>/dev/null) || kh_c=""
  elif [ -n "$kh_new" ]; then kh_c=$(git commit-tree "$kh_new" -p "$1" -p "$2" -m "Merge $2 and make the generated template lists" 2>/dev/null) || kh_c=""; fi
  if [ -n "$kh_c" ] && gitb push -q origin "$kh_c:refs/heads/$3" >/dev/null 2>&1; then
    if [ -n "$kh_force" ]; then echo "$kh_why on the branch, and CI runs again before it lands"
    else echo "$kh_why; the queue added it on the branch, and CI runs again before it lands"; fi
  elif [ -n "$kh_force" ]; then
    echo "the generated $kh_what $kh_verb with main's, and the queue could not add main's copy on the branch; not merged, so main stays whole"
  else
    echo "$kh_why, and the queue could not add it; not merged, so main stays whole"
  fi
  return 0
}

# serial_heal PR HEAD BRANCH [nowait]: known_heal for a change landing alone, said on its row. Returns 0 when it said or
# pushed something (the change does not land on this head), 1 when both lists were right and there is nothing to do.
# Run by hand, it waits once for the run the push starts and lands the NEW head, which serial_one reads again (the
# cache is cleared) and merges pinned to that head only when that head's checks are green; a drain, or "nowait", moves
# on and comes back next round. When the change conflicts only in the lists (lists_only=yes) and nothing was pushed, it
# is told once per head as a conflict, never landed. Ends 0 or 1 only, so a caller under set -e tests it in an if or
# writes `|| true`.
serial_heal() {
  sh_line=$(known_heal "$2" "origin/$base" "$3")
  case "$sh_line" in
    *"CI runs again"*)
      batch_line "$1" "waiting" "$sh_line"
      if [ -z "$QUEUE_IN_DRAIN" ] && [ "${4:-}" != nowait ] && [ -z "${serial_healed:-}" ]; then
        serial_healed=1; sleep 20; rm -f "$flaky_dir/pr-$1.tsv" 2>/dev/null
        if wait_for_run "$1" "$3"; then serial_one "$1"; fi
      fi
      return 0 ;;
  esac
  if [ "${lists_only:-}" != yes ]; then
    [ -n "$sh_line" ] || return 1
    batch_line "$1" "waiting" "$sh_line"; return 0
  fi
  sh_files=$(merge_tree_plain --write-tree --name-only origin/"$base" "$2" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d')
  if [ -n "$sh_line" ]; then batch_line "$1" "not merged" "$sh_line"; else batch_line "$1" "not merged" "$(conflict_line "$sh_files")"; fi
  notify_conflict "$1" "$sh_files" main
  return 0
}

# unstick_clash PR HEAD FILES BUSY STARTED: the drain's end for a change that conflicts with main. A conflict only in
# the generated lists is no clash for its agent: the queue takes main's copy of them on the branch (serial_heal), once,
# and the next round lands it on its new checks; that starts CI, so it waits while another run is going or one was
# started this pass (nothing is said to the agent, the next drain tries again). Any other conflict is asked about, as
# before. Returns 0 when it pushed or tried to, 1 otherwise.
unstick_clash() {
  if [ "$(generated_lists_only "$3")" != yes ]; then
    say "Unsticking: #$1 conflicts with $base for real; asking its agent to merge $base in."
    notify_conflict "$1" "$3" main; return 1
  fi
  if [ "$4" = yes ] || [ "$5" = yes ]; then say "Unsticking: #$1 conflicts with $base only in the generated lists; its turn is next drain, once the run that is going has finished."; return 1; fi
  say "Unsticking: #$1 conflicts with $base only in the generated lists; taking $base's copy of them on its branch."
  lists_only=yes; serial_heal "$1" "$2" "$(pr_field "$1" 1)" nowait || true; lists_only=""
  return 0
}

# Sourced by run.sh's "template refresh" block (#3837): serial_one and the drain's end (unstick_one) themselves, under
# set -e, on a small throwaway repository, with gh and the checks stood in. A change that conflicts with main only in
# the generated lists is not stopped as a conflict: the queue pushes one merge commit that takes main's copy of them,
# and the checks of that new head decide. The repository carries the real .gitattributes lines (the lists are merged
# as a union locally, while GitHub calls two appended lines a conflict), so the queue must see the conflict GitHub sees.
# The rooftop-garden app's watering reminder is the sample project.
sl_T=$root/templates/scripts/ci
sl_base=$(mktemp -d)

# sl_repo NAME MODE: a bare origin and a clone on main, in $sl_base/NAME. main lists the beds' scripts and has a shipped
# manifest and the manifest's old home. MODE "list": the branch "mine" and main each append a line to the known list;
# "lists2": and each appends to the shipped manifest too; "list-and-file": and each also edits the README; "deleted":
# mine removes the old manifest which main edited; "readme": mine edits the README, main is untouched; "template" and
# "template-badgen": mine also edits a template it owns, with a generator that makes the manifest (or one that fails).
sl_repo() {
  sl_o=$sl_base/$1.git; sl_w=$sl_base/$1; git init -q --bare "$sl_o"; git init -q "$sl_w"
  git -C "$sl_w" config user.name Maya; git -C "$sl_w" config user.email maya@example.com
  git -C "$sl_w" checkout -q -b main; mkdir -p "$sl_w/plugin/templates/a" "$sl_w/packages/service/src" "$sl_w/scripts/ci"
  printf '%s\n' 'plugin/templates/KNOWN.txt merge=union' 'plugin/shipped-manifest.json merge=union' 'packages/service/src/shipped-manifest.generated.ts merge=union' > "$sl_w/.gitattributes"
  printf 'a/x.sh 1111\n' > "$sl_w/plugin/templates/KNOWN.txt"; printf '{ "lines": 1 }\n' > "$sl_w/plugin/shipped-manifest.json"
  printf 'old manifest\n' > "$sl_w/packages/service/src/shipped-manifest.generated.ts"; printf 'water the beds\n' > "$sl_w/README.md"
  case $2 in
    template*)
      printf 'a/x.sh\n' > "$sl_w/plugin/templates/OWNED.txt"; printf 'water at six\n' > "$sl_w/plugin/templates/a/x.sh"
      printf 'a/x.sh %s\n' "$(printf 'water at six\n' | git hash-object --stdin)" > "$sl_w/plugin/templates/KNOWN.txt"
      if [ "$2" = template ]; then
        printf '%s\n' 'import { readFileSync, writeFileSync } from "node:fs";' 'const n = readFileSync("plugin/templates/KNOWN.txt", "utf8").split("\n").filter(Boolean).length;' 'writeFileSync("plugin/shipped-manifest.json", `{ "lines": ${n} }\n`);' > "$sl_w/scripts/ci/gen-shipped-manifest.mjs"
      else printf 'process.exit(1);\n' > "$sl_w/scripts/ci/gen-shipped-manifest.mjs"; fi ;;
  esac
  git -C "$sl_w" add -A; git -C "$sl_w" commit -q -m start; git -C "$sl_w" remote add origin "$sl_o"
  git -C "$sl_w" checkout -q -b mine
  case $2 in
    list|lists2|list-and-file|template*) printf 'b/mine.sh 2222\n' >> "$sl_w/plugin/templates/KNOWN.txt" ;;
  esac
  case $2 in
    lists2) printf '"mine": 1\n' >> "$sl_w/plugin/shipped-manifest.json" ;;
    list-and-file|readme) printf 'mine: water at six\n' > "$sl_w/README.md" ;;
    deleted) git -C "$sl_w" rm -q packages/service/src/shipped-manifest.generated.ts ;;
    template*) printf 'water at seven\n' > "$sl_w/plugin/templates/a/x.sh" ;;
  esac
  git -C "$sl_w" commit -q -am mine --allow-empty; git -C "$sl_w" checkout -q main
  case $2 in
    list|lists2|list-and-file|template*) printf 'b/main.sh 3333\n' >> "$sl_w/plugin/templates/KNOWN.txt" ;;
  esac
  case $2 in
    lists2) printf '"main": 1\n' >> "$sl_w/plugin/shipped-manifest.json" ;;
    list-and-file) printf 'main: water at seven\n' > "$sl_w/README.md" ;;
    deleted) printf 'main edited the old manifest\n' > "$sl_w/packages/service/src/shipped-manifest.generated.ts" ;;
  esac
  git -C "$sl_w" commit -q -am main --allow-empty; git -C "$sl_w" push -q origin main mine
  sl_log=$sl_w/.sl-log; : > "$sl_log"; sl_green=$sl_w/.sl-green; : > "$sl_green"; sl_dirty=""
}

# sl_stubs: what the queue reads from GitHub, stood in; the clone's own git is real. The checks are green only for the
# heads named in the file .sl-green; GitHub calls a change dirty when main is not in it (or always, with sl_dirty set).
sl_stubs() {
  export GIT_AUTHOR_NAME=Maya GIT_AUTHOR_EMAIL=maya@example.com GIT_COMMITTER_NAME=Maya GIT_COMMITTER_EMAIL=maya@example.com
  unset here; base=main; rules=''; tab=$(printf '\t')
  . "$sl_T/lib.sh"; . "$sl_T/gate-lib.sh"; . "$sl_T/required-parts-lib.sh"; . "$sl_T/rules-edit-lib.sh"; . "$sl_T/git-bounded-lib.sh"
  . "$sl_T/queue/rules-drain.sh"; . "$sl_T/queue/rules-batch.sh"; . "$sl_T/queue/rules-serial.sh"; . "$sl_T/queue/rules-said.sh"
  . "$sl_T/queue/rules-checkout.sh"; . "$sl_T/queue/rules-generated.sh"; . "$sl_T/queue/gather.sh"; . "$sl_T/queue/passed.sh"
  . "$sl_T/queue/state.sh"; . "$sl_T/queue/line-batch.sh"; . "$sl_T/queue/line-read.sh"; . "$sl_T/queue/choose.sh"; . "$sl_T/queue/serial.sh"
  flaky_dir=$sl_w/.sl-q; mkdir -p "$flaky_dir"; gh_err=$flaky_dir/gh.err; log_file=$flaky_dir/log
  diff_names_quiet_filter() { printf '%s\n' "$1"; }; gh_write() { printf 'gh_write %s\n' "$*" >> "$sl_log"; }
  gh() { case "$*" in *"pulls?state=open"*) printf '7\tfalse\t%s\tmain\n' "$(git -C "$sl_o" rev-parse mine)" ;; esac; return 0; }
  batch_line() { printf 'row %s|%s\n' "$2" "$3" >> "$sl_log"; }; notify_conflict() { printf 'notify %s\n' "$*" >> "$sl_log"; }
  pr_already_merged() { echo no; }; pr_held() { :; }; folder_blocks() { :; }; migration_blocks() { :; }; release_blocks() { :; }; ahead_blocks() { :; }
  fetch_base() { git fetch -q origin main; }
  pr_field() {
    case "$2" in
      1) echo mine ;; 2) git -C "$sl_o" rev-parse mine ;; 3) echo "Water the rooftop beds on a timer" ;; 8) : ;;
      5) if [ -z "${sl_dirty:-}" ] && git merge-base --is-ancestor origin/main "$(git -C "$sl_o" rev-parse mine)" 2>/dev/null; then echo clean; else echo dirty; fi ;;
    esac
  }
  pr_rollup() { if grep -qx "$1" "$sl_green"; then echo green; else echo waiting; fi; }
  wait_for_run() { [ ! -f "$sl_w/.sl-newgreen" ] || git -C "$sl_o" rev-parse mine >> "$sl_green"; return 0; }; sleep() { :; }; latest_run() { :; }; rate_stop() { :; }; required_on() { echo passed; }
  main_wait_state() { echo green; }; record_flaky() { :; }; wait_quiet_main() { :; }; ci_dispatch() { :; }
  serial_landed_note() { :; }; settle_merged() { :; }; tidy_worktree() { :; }; worktree_of() { :; }; update_inflight_record() { :; }
}

# sl_run NAME [BYHAND]: serial_one 7 in the clone, as a drain calls it (BYHAND set: as a by-hand --serial). Prints the
# rows and calls it made, then "rc N".
sl_run() {
  ( cd "$sl_w"; sl_stubs; QUEUE_IN_DRAIN=1; [ -z "${2:-}" ] || QUEUE_IN_DRAIN=""; because=drain
    set -e; serial_one 7; echo "rc $?" >> "$sl_log" ) > "$sl_base/$1.out" 2>&1
  cat "$sl_base/$1.out" "$sl_log" 2>/dev/null | grep -v "^warning: "
}
# sl_drain NAME: the drain as it meets change 7: the real drain_candidates (it is not a candidate, GitHub calls it
# dirty) and then the real unstick_one, at the drain's end. Prints the candidates, the rows and calls, then "rc N".
sl_drain() {
  ( cd "$sl_w"; sl_stubs; QUEUE_IN_DRAIN=1; because=drain; sl_row=$(printf '7\tfalse\t%s\tgreen\tmain' "$(mergeable_word "$(pr_field 7 5)")")
    echo "candidates:$(drain_candidates "$sl_row" main | tr '\n' ' ')"
    set -e; unstick_one; echo "rc $?" >> "$sl_log" ) > "$sl_base/$1.out" 2>&1
  cat "$sl_base/$1.out" "$sl_log" 2>/dev/null | grep -v "^warning: "
}
sl_parents() { git -C "$sl_o" rev-list --parents -n 1 mine | wc -w | awk '{ print $1 - 1 }'; }
sl_count() { printf '%s\n' "$sl_out" | grep -c "$1" || true; }
sl_took="the generated list conflicted with main's, so the queue took main's copy on the branch, and CI runs again before it lands"

# 0. The words the queue reads a conflict's files with.
eq "a list alone is only lists; a list beside another file, nothing, and an empty answer, a CRLF line and a path with a space" "yes no no yes no" \
  "$( . "$sl_T/queue/rules-generated.sh"; echo "$(generated_lists_only plugin/templates/KNOWN.txt) $(generated_lists_only "$(printf 'plugin/templates/KNOWN.txt\nREADME.md')") $(generated_lists_only '') $(generated_lists_only "$(printf 'plugin/shipped-manifest.json\r\n')") $(generated_lists_only "$(printf 'plugin/templates/KNOWN.txt\nmy notes.md')")" )"

# 1. A conflict only in the generated lists (as GitHub sees it: two appended lines, which the local union merge joins
# cleanly) is healed and pushed, never told as a conflict.
sl_repo list list; sl_before=$(git -C "$sl_o" rev-parse mine); sl_out=$(sl_run list)
eq "the union merge joins the lists cleanly here, so a plain look is what shows the conflict" "0 1" "$(git -C "$sl_w" merge-tree --write-tree main mine >/dev/null 2>&1; echo $?) $( . "$sl_T/git-bounded-lib.sh"; . "$sl_T/queue/rules-generated.sh"; cd "$sl_w"; merge_tree_plain --write-tree main mine >/dev/null 2>&1; echo $?)"
eq "a list-only conflict is not stopped or told as a conflict" "0 0" "$(sl_count 'conflicts with main') $(sl_count '^notify')"
eq "it is healed on the branch: one merge commit holding main's list, pushed without force" "2 $(git -C "$sl_w" rev-parse main:plugin/templates/KNOWN.txt)" "$(sl_parents) $(git -C "$sl_o" rev-parse mine:plugin/templates/KNOWN.txt)"
eq "the old head is the merge's first parent, so the push was a plain one" "$sl_before" "$(git -C "$sl_o" rev-parse mine^1)"
eq "the row is plain words, with no file path, and nothing is merged" "1 0 0" "$(sl_count "^row waiting|$sl_took\$") $(sl_count 'plugin/') $(sl_count 'pulls/7/merge')"
eq "the landing ends 0 under set -e" "1" "$(sl_count '^rc 0$')"
sl_repo lists2 lists2; sl_out=$(sl_run lists2)
eq "two lists in conflict are said in the plural, and both take main's copy" "1 1" "$(sl_count "^row waiting|the generated lists conflicted with main's, so the queue took main's copy") $([ "$(git -C "$sl_o" rev-parse mine:plugin/shipped-manifest.json)" = "$(git -C "$sl_w" rev-parse main:plugin/shipped-manifest.json)" ] && echo 1)"

# 2. A list plus another file is the change's own conflict: told, and nothing pushed.
sl_repo both list-and-file; sl_before=$(git -C "$sl_o" rev-parse mine); sl_out=$(sl_run both)
eq "a list plus another file stops, is told as a conflict and notifies" "1 1 0" "$(sl_count '^row not merged|conflicts with main in') $(sl_count '^notify 7') $(sl_count 'pulls/7/merge')"
eq "and nothing is pushed" "$sl_before" "$(git -C "$sl_o" rev-parse mine)"
# GitHub saying conflicting where the local merge names nothing, and no list is involved, still stops and notifies.
sl_repo dirty readme; sl_before=$(git -C "$sl_o" rev-parse mine); sl_dirty=1; sl_out=$(sl_run dirty); sl_dirty=""
eq "GitHub's conflict with no list in it, and none locally, stops and notifies as before, pushing nothing" "1 1 $sl_before" "$(sl_count '^row not merged|conflicts with main') $(sl_count '^notify 7') $(git -C "$sl_o" rev-parse mine)"

# 3. A refused push leaves nothing half done, does not claim main's copy was taken, and is told once as a conflict.
sl_repo refused list; sl_before=$(git -C "$sl_o" rev-parse mine)
mkdir -p "$sl_o/hooks"; printf '#!/bin/sh\nexit 1\n' > "$sl_o/hooks/pre-receive"; chmod +x "$sl_o/hooks/pre-receive"
sl_out=$(sl_run refused)
eq "a refused push says it could not add main's copy, and does not say it was taken" "1 0" "$(sl_count "^row not merged|the generated list conflicts with main's, and the queue could not add main's copy on the branch; not merged") $(sl_count 'queue took')"
eq "it is told once as a conflict, and the branch and the merge call are untouched, ending 0" "$sl_before 1 0 1" "$(git -C "$sl_o" rev-parse mine) $(sl_count '^notify 7') $(sl_count 'pulls/7/merge') $(sl_count '^rc 0$')"

# 4. A list the change removed stays removed.
sl_repo deleted deleted; sl_out=$(sl_run deleted)
eq "a list the change retired stays removed in the merge the queue pushes" "2 gone" "$(sl_parents) $(git -C "$sl_o" cat-file -e mine:packages/service/src/shipped-manifest.generated.ts 2>/dev/null && echo back || echo gone)"
eq "and it was not told as a conflict" "0" "$(sl_count 'conflicts with main')"

# 5. By hand, the landing waits for the new head and merges only a head whose checks passed, pinned to it.
sl_repo hand1 list; sl_out=$(sl_run hand1 yes)
eq "by hand, a new head whose checks have not passed is not merged" "2 0" "$(sl_parents) $(sl_count 'pulls/7/merge')"
sl_repo hand2 list; sl_old=$(git -C "$sl_o" rev-parse mine); printf '%s\n' "$sl_old" > "$sl_green"; sl_out=$(sl_run hand2 yes)
eq "and the old head, though its checks passed, is never the one merged" "0" "$(sl_count 'pulls/7/merge')"
sl_repo hand3 list; sl_old=$(git -C "$sl_o" rev-parse mine); : > "$sl_w/.sl-newgreen"; sl_out=$(sl_run hand3 yes); sl_new=$(git -C "$sl_o" rev-parse mine)
eq "a new head whose checks passed is merged, pinned to that head and not the old one" "1 0 yes" "$(sl_count "pulls/7/merge.* -f sha=$sl_new ") $(sl_count "sha=$sl_old") $([ "$sl_new" != "$sl_old" ] && echo yes)"

# 6. The change also changed a template it owns: the lists are made again on the conflict path, from main's copy.
if command -v node >/dev/null 2>&1; then
  sl_repo template template; sl_out=$(sl_run template); sl_h7=$(printf 'water at seven\n' | git hash-object --stdin)
  eq "the known list is main's, plus the new version of the template the change edited, and not the change's own line" "1 1 0" "$(git -C "$sl_o" show mine:plugin/templates/KNOWN.txt | grep -c "^a/x.sh $sl_h7\$") $(git -C "$sl_o" show mine:plugin/templates/KNOWN.txt | grep -c '^b/main.sh 3333$') $(git -C "$sl_o" show mine:plugin/templates/KNOWN.txt | grep -c '^b/mine.sh')"
  eq "and the shipped manifest is made again from it, in the same merge" "3 2" "$(git -C "$sl_o" show mine:plugin/shipped-manifest.json | sed -n 's/.*"lines": \([0-9]*\).*/\1/p') $(sl_parents)"
  # A generator that fails: main's possibly stale manifest is not pushed.
  sl_repo badgen template-badgen; sl_before=$(git -C "$sl_o" rev-parse mine); sl_out=$(sl_run badgen)
  eq "a manifest generator that fails pushes nothing, says it could not make the lists, and is told as a conflict" "$sl_before 1 1" "$(git -C "$sl_o" rev-parse mine) $(sl_count "^row not merged|the generated list conflicts with main's, and the queue could not make it again") $(sl_count '^notify 7')"
fi

# 7. The drain: GitHub calls the change dirty, so drain_candidates drops it, and the drain's end (unstick_one) heals it
# instead of telling its agent of a clash; the next round lands it on its new checks. Any other conflict is a clash.
sl_repo drain list; sl_before=$(git -C "$sl_o" rev-parse mine); sl_out=$(sl_drain drain)
eq "the drain does not pick a change GitHub calls dirty" "candidates:" "$(printf '%s\n' "$sl_out" | grep '^candidates:')"
eq "but its end takes main's copy of the lists on the branch: one pushed merge, the lists main's, no clash told" "2 $(git -C "$sl_w" rev-parse main:plugin/templates/KNOWN.txt) 0 1" "$(sl_parents) $(git -C "$sl_o" rev-parse mine:plugin/templates/KNOWN.txt) $(sl_count '^notify') $(sl_count "^row waiting|$sl_took\$")"
eq "and it is said in plain words that it conflicts only in the generated lists" "1" "$(sl_count 'only in the generated lists; taking main.s copy')"
sl_repo drainboth list-and-file; sl_before=$(git -C "$sl_o" rev-parse mine); sl_out=$(sl_drain drainboth)
eq "in the drain too, a list beside another file is a real clash: told once, nothing pushed" "1 $sl_before" "$(sl_count '^notify 7') $(git -C "$sl_o" rev-parse mine)"
sl_repo drainrefused list; sl_before=$(git -C "$sl_o" rev-parse mine)
mkdir -p "$sl_o/hooks"; printf '#!/bin/sh\nexit 1\n' > "$sl_o/hooks/pre-receive"; chmod +x "$sl_o/hooks/pre-receive"; sl_out=$(sl_drain drainrefused)
eq "a refused push at the drain's end is told as a conflict, once, and nothing changes" "1 $sl_before 1" "$(sl_count '^notify 7') $(git -C "$sl_o" rev-parse mine) $(sl_count '^rc 0$')"

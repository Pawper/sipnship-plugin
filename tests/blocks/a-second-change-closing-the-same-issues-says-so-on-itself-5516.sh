section 'a second change closing the same issues says so on itself (drive, #5516)'
# Maya's rooftop-garden app: two agents built the watering schedule and the shade map the same night, and two changes closed the
# same two issues. The later one is told at once, by the first one's title, so one of them is closed before both run checks.
. "$root/scripts/drive/open-change-lib.sh"; . "$root/scripts/drive/twin-changes-lib.sh"
tw_t=$(printf '\t')
tw_pulls=$(printf '41\tno\t11,12\n44\tno\t11,12\n45\tyes\t13\n47\tno\t12,14\n')
eq "a change closing what a lower-numbered one closes is named with that one and what they share" "44${tw_t}41${tw_t}11,12
47${tw_t}41${tw_t}12" "$(twin_changes "$tw_pulls")"
eq "changes that close different issues are no twins" "" "$(twin_changes "$(printf '41\tno\t11\n42\tno\t12\n43\tno\t\n')")"
eq "the note names the first change by its title, in plain words" 'Another open change, "Water the beds on a timer" (pull request #41), already carries the same work. Close this one, or merge it into that one, before both run their checks; the first one stays on the line.' "$(twin_note "Water the beds on a timer" 41)"
eq "a change already told is not told again" "yes no" "$(twin_note_said "$(twin_note "Water the beds" 41)") $(twin_note_said "looks good")"
tw_dir=$(mktemp -d); mkdir -p "$tw_dir/bin"
cat > "$tw_dir/bin/gh" <<'GHEOF'
#!/bin/sh
case "$*" in
  *"issues/44/comments"*) [ -f "$TW_DIR/told" ] && echo "$(cat "$TW_DIR/told")" ;;
  *"pulls/41 "*) echo "Water the beds on a timer" ;;
esac
exit 0
GHEOF
chmod +x "$tw_dir/bin/gh"
app_post_note_text() { printf '%s\n' "$1: $2" >> "$tw_dir/posted"; }
eq "the later change is told once and the line says so" "told: change 44 closes what change 41 already carries" "$(TW_DIR=$tw_dir PATH="$tw_dir/bin:$PATH" twin_changes_post "$(printf '41\tno\t11,12\n44\tno\t11,12\n')")"
eq "the note was posted on the later change only" "1" "$(grep -c '^44: Another open change, "Water the beds on a timer"' "$tw_dir/posted")"
twin_note "Water the beds on a timer" 41 > "$tw_dir/told"
eq "a second look posts nothing more" "" "$(TW_DIR=$tw_dir PATH="$tw_dir/bin:$PATH" twin_changes_post "$(printf '41\tno\t11,12\n44\tno\t11,12\n')")"
eq "the plan runs it" "1" "$(grep -c 'twin_changes_post "\$pull_links"' "$root/scripts/drive/plan.sh")"
# 2026-12-22 (#5590): the note was written on the queue's own batches about their own members, and on a change that says it replaces the other.
# A batch carries a "Closes" line for each issue its members close, so it shares them with its member by design.
tw_us=$(printf '\037')
cat > "$tw_dir/bin/gh" <<'GHEOF'
#!/bin/sh
case "$*" in
  *"/comments"*) exit 0 ;;
  *"--jq .title"*) echo "A title" ;;
  *"pulls/"*"u001f"*) all="$*"; n=${all#*pulls/}; n=${n%% *}; cat "$TW_DIR/info-$n" ;; # "$*" in a variable first: ${*#...} cuts each argument alone in bash, the joined line in dash
esac
exit 0
GHEOF
rm -f "$tw_dir/posted"
tw_post() { TW_DIR=$tw_dir PATH="$tw_dir/bin:$PATH" "$@"; }
# What each change's branch and body read as, given to the stub in files (never in the environment or as a byte on a command line, which
# the runner's shell does not carry the same way): tw_pair BRANCH5159 BODY5159 BRANCH5610 BODY5610 PAIRS.
tw_pair() { printf '%s\037%s\n' "$1" "$2" > "$tw_dir/info-5159"; printf '%s\037%s\n' "$3" "$4" > "$tw_dir/info-5610"; tw_post twin_changes_post "$5"; }
tw_two=$(printf '5159\tno\t4299\n5610\tno\t4299\n')
eq "a batch against its own member is told nothing (branch)" "" "$(tw_pair "issue-5159" "Builds the thing. Closes #4299" "batch-2026-12-22-130000" "Closes #4299" "$tw_two")"
eq "a batch known only by its body marker is told nothing" "" "$(tw_pair "issue-5159" "Closes #4299" "queue-run" "<!-- merge-queue:batch --> Closes #4299" "$tw_two")"
eq "a rush change is told nothing" "" "$(tw_pair "issue-5159" "Closes #4299" "queue-run" "<!-- merge-queue:rush --> Closes #4299" "$tw_two")"
eq "a batch's body words alone are enough" "" "$(tw_pair "issue-5159" "Closes #4299" "x" "One integration run for the pull requests below. Closes #4299" "$tw_two")"
eq "a member is not told it duplicates a batch that is the lower number" "" "$(tw_pair "batch-2026-12-22-130000" "Closes #4299" "issue-5610" "Closes #4299" "$(printf '5159\tno\t4299\n5610\tno\t4299\n')")"
eq "a change that says it replaces the other is told nothing" "" "$(tw_pair "issue-5159" "Closes #4299" "issue-5610" "This replaces #5159, which carries another change's work. Closes #4299" "$tw_two")"
eq "a change that names the other number without saying it replaces it is still told" "told: change 5610 closes what change 5159 already carries" "$(tw_pair "issue-5159" "Closes #4299" "issue-5610" "Follows #5159. Closes #4299" "$tw_two")"
eq "replaces #51590 is not replaces #5159" "no yes" "$(twin_replaces "x${tw_us}replaces #51590" 5159) $(twin_replaces "x${tw_us}it replaces #5159." 5159)"
eq "two ordinary changes closing the same issue are still told, as before" "told: change 5610 closes what change 5159 already carries" "$(tw_pair "issue-5159" "Closes #4299" "issue-5610" "Closes #4299" "$tw_two")"
unset -f app_post_note_text
rm -rf "$tw_dir"

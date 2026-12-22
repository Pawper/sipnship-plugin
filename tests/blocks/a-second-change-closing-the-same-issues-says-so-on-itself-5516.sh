section 'a second change closing the same issues says so on itself (drive, #5516)'
# Maya's rooftop-garden app: two agents built the watering schedule and the shade map the same night, and two changes closed the
# same two issues. The later one is told at once, by the first one's title, so one of them is closed before both run checks.
. "$root/scripts/drive/twin-changes-lib.sh"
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
unset -f app_post_note_text
rm -rf "$tw_dir"

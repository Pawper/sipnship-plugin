section 'freeing a design build costs one call a pass, not one an issue (queue)'
# Maya's rooftop-garden app: ready issues 301 and 303 carry comments but no hold note; 302 "Water the beds" waits on the
# read of design 71. Before, the step read the comments of every ready issue with a comment (3 reads here, plus 1 list).
# Now one list names the labelled issues, so only 302 is read.
fd_dir=$(mktemp -d)
mkdir -p "$fd_dir/bin"
cat > "$fd_dir/bin/gh" <<'FDEOF'
#!/bin/sh
printf '%s\n' "$*" >> "$FD_DIR/calls"
case "$*" in
  *"issues?state=open"*"queue:design-held"*) cat "$FD_DIR/labelled" ;;
  *"issues?state=open"*) printf '301\n302\n303\n' ;;
  *"issues/302/comments"*) printf 'Held because this build waits on the read of its design (pull request #71). It starts once the design is approved.\n'; cat "$FD_DIR/said" 2>/dev/null ;;
  *"issues/30"*"/comments"*) printf 'Please start on the watering schedule first.\n' ;;
  *"pulls/71"*) printf '%s\n' "${FD_STATE:-open}" ;;
esac
exit 0
FDEOF
chmod +x "$fd_dir/bin/gh"
fd_run() {
  : > "$fd_dir/calls"
  FD_DIR=$fd_dir PATH="$fd_dir/bin:$PATH" sh -c 'set -e; . "$1"
    queue_note_post() { printf "%s|%s\n" "$1" "$2" >> "$FD_DIR/notes"; printf "<!-- sipnship-design-free-71 -->\n" > "$FD_DIR/said"; }
    gh_write() { gh "$@"; if [ "$3" = DELETE ]; then : > "$FD_DIR/labelled"; fi; }
    free_design_builds' sh "$root/templates/scripts/ci/queue/held.sh"
}
: > "$fd_dir/notes"; printf '302\n' > "$fd_dir/labelled"
fd_run
eq "a design still open: one list, one read of the labelled issue, one read of the design" "3" "$(grep -c . "$fd_dir/calls")"
eq "the issues without the hold label are never read" "0" "$(grep -c 'issues/30[13]/comments' "$fd_dir/calls")"
FD_STATE=merged fd_run
eq "the design landed: the build is freed once and its label comes off" "1 1" "$(grep -c '^302|No longer held' "$fd_dir/notes") $(grep -c 'DELETE.*issues/302/labels/queue:design-held' "$fd_dir/calls")"
FD_STATE=merged fd_run
eq "a build freed once is not read again: one call, no second note" "1 1" "$(grep -c . "$fd_dir/calls") $(grep -c '^302|' "$fd_dir/notes")"
# The status note drops the oldest words past what it keeps, never a hidden mark: the mark alone still names the design.
sed 's/printf .Held because this build waits[^;]*;/printf "<!-- sipnship-design-waits-71 -->\\n";/' "$fd_dir/bin/gh" > "$fd_dir/bin/gh.new" && cat "$fd_dir/bin/gh.new" > "$fd_dir/bin/gh"
: > "$fd_dir/notes"; : > "$fd_dir/said"; printf '302\n' > "$fd_dir/labelled"
FD_STATE=merged fd_run
eq "a note whose words were dropped is still freed by its mark" "1" "$(grep -c '^302|No longer held' "$fd_dir/notes")"
eq "the hold note puts the label on the build" "1" "$(grep -c "labels\[\]=queue:design-held" "$root/templates/scripts/ci/queue/held.sh")"
rm -rf "$fd_dir"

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
# Holding the design change 71, whose body leaves the build 302 over, runs the queue's own step (specs/046, step 14).
: > "$fd_dir/writes"
(
  . "$root/templates/scripts/ci/queue/held.sh"
  gh() { case "$*" in *"pulls?state=open"*) echo '71:false' ;; *"pulls/71"*) echo 'Leftover: #302' ;; esac; }
  pr_design_files() { printf 'specs/021-beds/spec.md\036'; }
  design_change_why() { echo 'it changes the design of the beds'; }
  pr_approval_state() { echo none; }
  queue_note_post() { :; }; settle_held() { :; }; say() { :; }
  gh_write() { printf '%s\n' "$*" >> "$fd_dir/writes"; }
  here=$fd_dir hold_designs
)
eq "holding a design puts the label on the build left over from it" "1" "$(grep -c 'issues/302/labels -f labels\[\]=queue:design-held' "$fd_dir/writes")"
rm -rf "$fd_dir"

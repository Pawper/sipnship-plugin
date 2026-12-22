section 'the wake edits its one hidden repeat count on the drive issue instead of adding a comment each time (drive, #5285)'
. "$root/scripts/drive/wake-repeat-lib.sh"
wr_d=$(mktemp -d); wr_t=$(printf '\t')
gh() { echo "$*" >> "$wr_d/edited"; return "${wr_refuse:-0}"; }
app_post_log_text() { echo "$1 $2" >> "$wr_d/posted"; }
: > "$wr_d/edited"; : > "$wr_d/posted"
wr_note='<!-- sipnship-wake-repeat {"key":"12","count":2} -->'
wr_rows=$(printf '500%sall\n501%s<!-- sipnship-wake-repeat {"key":"12","count":1} -->\n502%s> <!-- sipnship-wake-repeat quoted by maya -->\n' "$wr_t" "$wr_t" "$wr_t")
wake_repeat_post 9 "$wr_note" "$wr_rows"
eq "with a count already there it is edited, and a quoted one is left alone" "1 0" "$(grep -c 'PATCH.*issues/comments/501 ' "$wr_d/edited") $(grep -c . "$wr_d/posted")"
wake_repeat_post 9 "$wr_note" ""
eq "with none it is posted" "1" "$(grep -c '^9 <!-- sipnship-wake-repeat' "$wr_d/posted")"
wr_refuse=1; wake_repeat_post 9 "$wr_note" "$wr_rows"
eq "a refused edit is posted, so the count is never lost" "2" "$(grep -c . "$wr_d/posted")"
unset -f gh app_post_log_text

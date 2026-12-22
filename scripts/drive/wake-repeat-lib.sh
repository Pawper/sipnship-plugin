#!/bin/sh
# The wake's hidden repeat count is one comment on the drive issue, edited in place, not a new one for each change
# (#5285): it was among the most frequent notes there, toward GitHub's cap of comments an issue. Its readers take the
# count and the time from the mark itself (wake-lib.sh), never from when the comment was made. Sourced by
# wake-check.sh after app-post-lib.sh. REST only, and no read of its own: the look has read the comments already.

# wake_repeat_post ISSUE TEXT ROWS: puts TEXT, a wake_repeat_comment line, on the newest comment among ROWS
# ("ID<TAB>BODY" lines, oldest first) that is such a line and nothing a person wrote (it begins with the mark), and
# posts a new one when ROWS holds none or the edit is refused.
wake_repeat_post() {
  wrp_id=$(printf '%s\n' "$3" | awk -F'\t' 'index($2, "<!-- sipnship-wake-repeat ") == 1 && $1 ~ /^[0-9]+$/ { id = $1 } END { print id }')
  [ -z "$wrp_id" ] || ! gh api -X PATCH "repos/{owner}/{repo}/issues/comments/$wrp_id" -f "body=$2" >/dev/null 2>&1 || return 0
  app_post_log_text "$1" "$2"
}

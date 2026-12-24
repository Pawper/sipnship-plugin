#!/bin/sh
# Which page of an issue's comments holds the newest ones (#5770). GitHub lists an issue's comments oldest first, 100 a
# page, and ignores sort and direction on that list, so "the first page, newest first" is really the oldest 100: on a long
# issue the newest claim, "Taken by" note or release is never read. Sourced by every script that reads one issue's comments.

# comments_page ISSUE
# Prints "per_page=M&page=P": the query for the page that ends the list. A short list (100 or fewer) is page 1 of 100. A
# longer one is cut at the size M from 100 down to 50 that leaves the most comments on its last page, so that page holds at
# least about fifty and never just the one comment that spilled over. The page comes oldest first: a reader that wants the
# newest first puts `reverse | ` in front of its filter. When the count cannot be read, the first page of 100, as before.
# COMMENT_COUNTS, when the caller has read a list that names them ("NUMBER<TAB>COUNT" a line), saves that read (#5877).
comments_page() {
  cp_n=""
  [ -z "${COMMENT_COUNTS:-}" ] || cp_n=$(printf '%s\n' "$COMMENT_COUNTS" | awk -F'\t' -v n="$1" '$1 == n { print $2; exit }')
  [ -n "$cp_n" ] || cp_n=$(gh api "repos/{owner}/{repo}/issues/$1" --jq .comments 2>/dev/null | tr -d '\r')
  case "$cp_n" in ''|*[!0-9]*) echo "per_page=100&page=1"; return 0 ;; esac
  [ "$cp_n" -gt 100 ] || { echo "per_page=100&page=1"; return 0; }
  cp_best=100; cp_left=$(( (cp_n - 1) % 100 + 1 )); cp_m=99
  while [ "$cp_m" -ge 50 ]; do
    cp_r=$(( (cp_n - 1) % cp_m + 1 ))
    [ "$cp_r" -le "$cp_left" ] || { cp_best=$cp_m; cp_left=$cp_r; }
    cp_m=$(( cp_m - 1 ))
  done
  echo "per_page=$cp_best&page=$(( (cp_n - 1) / cp_best + 1 ))"
}

#!/bin/sh
# Two open changes that close the same issue (#5516): the second says so on itself at once, naming the first by its title, so
# it is closed or merged into the first before both run their checks. Sourced by plan.sh after app-post-lib.sh.

# twin_changes PULLS: PULLS are "NUMBER<TAB>HELD<TAB>CLOSES" lines (pull_link_row's). One "LATER<TAB>EARLIER<TAB>ISSUES" line for
# each change that closes an issue a lower-numbered open change closes, EARLIER the lowest such change, ISSUES (comma separated)
# the ones they share. Pure.
twin_changes() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF >= 3 && $1 ~ /^[0-9]+$/ && $3 != "" { n++; num[n] = $1 + 0; cl[n] = $3 }
    END {
      for (i = 1; i <= n; i++) for (j = 1; j <= n; j++) ord[i, j] = (num[j] < num[i])
      for (i = 1; i <= n; i++) {
        best = 0; shared = ""
        for (j = 1; j <= n; j++) {
          if (!ord[i, j]) continue
          split(cl[i], a, ","); split(cl[j], b, ","); s = ""
          for (x in a) for (y in b) if (a[x] != "" && a[x] == b[y]) s = s (s == "" ? "" : ",") a[x]
          if (s != "" && (best == 0 || num[j] < best)) { best = num[j]; shared = s }
        }
        if (best) print num[i] "\t" best "\t" shared
      }
    }'
}

# twin_note TITLE NUMBER: what the later change is told, in plain words, naming the first by its title (its number only beside).
twin_note() {
  printf 'Another open change, "%s" (pull request #%s), already carries the same work. Close this one, or merge it into that one, before both run their checks; the first one stays on the line.\n' "$1" "$2"
}

# twin_note_said COMMENTS: yes when a change's comments (one a line) already hold the note, so it is said once.
twin_note_said() {
  case "$1" in *"already carries the same work. Close this one"*) echo yes ;; *) echo no ;; esac
}

# twin_changes_post PULLS: posts the note on each later change that has none yet, and prints one line for each it posted. REST:
# one read of the first change's title and of the later one's comments, for each twin pair only. A read that fails posts nothing.
twin_changes_post() {
  tw_tab=$(printf '\t')
  twin_changes "$1" | while IFS="$tw_tab" read -r tw_later tw_first tw_shared; do
    [ -n "$tw_later" ] || continue
    tw_said=$(gh api "repos/{owner}/{repo}/issues/$tw_later/comments?per_page=100" --jq '.[] | .body | gsub("[\r\n]+"; " ")' 2>/dev/null) || continue
    [ "$(twin_note_said "$tw_said")" = no ] || continue
    tw_title=$(gh api "repos/{owner}/{repo}/pulls/$tw_first" --jq .title 2>/dev/null | tr -d '\r') || continue
    [ -n "$tw_title" ] || continue
    ! app_post_note_text "$tw_later" "$(twin_note "$tw_title" "$tw_first")" "the drive" || printf 'told: change %s closes what change %s already carries\n' "$tw_later" "$tw_first"
  done
}

#!/bin/sh
# Two open changes that close the same issue (#5516): the second says so on itself at once, naming the first by its title, so
# it is closed or merged into the first before both run their checks. Sourced by plan.sh after app-post-lib.sh, with open-change-lib.sh
# for the one case that turns it round: a clean copy of a red-main fix that carries unlanded work (#5606).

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

# twin_land_note TITLE NUMBER: what the first change is told when it is a red-main fix carrying unlanded work and the later
# one is a clean copy of it, so the later is not told to close.
twin_land_note() {
  printf 'Another open change, "%s" (pull request #%s), is a clean copy of this fix for the broken main version, and it is the one to land: this one carries work that has not landed. Close this one.\n' "$1" "$2"
}

# twin_land_said COMMENTS: yes when the first change already holds that note.
twin_land_said() {
  case "$1" in *"is the one to land: this one carries work"*) echo yes ;; *) echo no ;; esac
}

# twin_clean_copy LATER FIRST SHARED REDS: yes when they share a red-main issue, FIRST carries unlanded work and LATER does not.
twin_clean_copy() {
  [ "$(closes_red "$3" "$4")" = yes ] || { echo no; return 0; }
  tc_first=$(gh api "repos/{owner}/{repo}/pulls/$2" --jq .head.sha </dev/null 2>/dev/null | tr -d '\r')
  [ -n "$tc_first" ] && [ "$(change_carries "$2" "$tc_first")" = yes ] || { echo no; return 0; }
  tc_later=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha </dev/null 2>/dev/null | tr -d '\r')
  [ -n "$tc_later" ] && [ "$(change_carries "$1" "$tc_later")" = no ] && echo yes || echo no
}

# twin_queue_made INFO: yes when INFO ("BRANCH<US>BODY", body on one line) is a change the queue made itself: a batch or a rush
# change, known by its branch ("batch-...") or its body (a merge-queue marker, or "One integration run for the pull requests below").
# Such a change carries its members' Closes lines by design, so it is never one side of a twin pair (#5590). Pure.
twin_queue_made() {
  tq_ref=${1%%$(printf '\037')*}
  case "$tq_ref" in batch-*) echo yes; return 0 ;; esac
  case "$1" in *"<!-- merge-queue:batch -->"*|*"<!-- merge-queue:rush -->"*|*"One integration run for the pull requests below"*) echo yes ;; *) echo no ;; esac
}

# twin_replaces INFO NUMBER: yes when INFO's body says this change replaces change NUMBER ("replaces #N"): the pair is then on purpose
# and the note would only be noise (#5590). Pure.
twin_replaces() {
  if printf '%s\n' "${1#*$(printf '\037')}" | grep -qiE "replaces[^#]{0,60}#$2([^0-9]|$)"; then echo yes; else echo no; fi
}

# twin_info NUMBER: "BRANCH<US>BODY" for change NUMBER, the body on one line; nothing when it cannot be read.
twin_info() {
  gh api "repos/{owner}/{repo}/pulls/$1" --jq '.head.ref + "\u001f" + ((.body // "") | gsub("[\r\n]+"; " "))' 2>/dev/null | tr -d '\r'
}

# twin_note_said COMMENTS: yes when a change's comments (one a line) already hold the note, so it is said once.
twin_note_said() {
  case "$1" in *"already carries the same work. Close this one"*) echo yes ;; *) echo no ;; esac
}

# twin_changes_post PULLS: posts the note on each later change that has none yet, and prints one line for each it posted. REST:
# one read of the first change's title and of the later one's comments, and one of each change's branch and body, for each twin pair
# only (a pair on a red main reads their commits too). A read that fails posts nothing; a pair with a change the queue made, or one that says it replaces the other, posts nothing.
twin_changes_post() {
  tw_tab=$(printf '\t')
  twin_changes "$1" | { tw_reds=""; tw_reds_read=no; while IFS="$tw_tab" read -r tw_later tw_first tw_shared; do
    [ -n "$tw_later" ] || continue
    if [ "$tw_reds_read" = no ]; then tw_reds=$(red_main_issues) && tw_reds_read=yes; fi
    if [ "$(twin_clean_copy "$tw_later" "$tw_first" "$tw_shared" "$tw_reds")" = yes ]; then
      tw_said=$(gh api "repos/{owner}/{repo}/issues/$tw_first/comments?per_page=100" --jq '.[] | .body | gsub("[\r\n]+"; " ")' </dev/null 2>/dev/null) || continue
      [ "$(twin_land_said "$tw_said")" = no ] || continue
      tw_title=$(gh api "repos/{owner}/{repo}/pulls/$tw_later" --jq .title </dev/null 2>/dev/null | tr -d '\r') || continue
      [ -n "$tw_title" ] || continue
      ! app_post_note_text "$tw_first" "$(twin_land_note "$tw_title" "$tw_later")" "the drive" </dev/null || printf 'told: change %s is replaced by its clean copy, change %s\n' "$tw_first" "$tw_later"
      continue
    fi
    tw_said=$(gh api "repos/{owner}/{repo}/issues/$tw_later/comments?per_page=100" --jq '.[] | .body | gsub("[\r\n]+"; " ")' 2>/dev/null) || continue
    [ "$(twin_note_said "$tw_said")" = no ] || continue
    tw_info_later=$(twin_info "$tw_later"); tw_info_first=$(twin_info "$tw_first")
    [ "$(twin_queue_made "$tw_info_later")" = no ] && [ "$(twin_queue_made "$tw_info_first")" = no ] || continue # the queue's own batch is never one side of a pair (#5590)
    [ "$(twin_replaces "$tw_info_later" "$tw_first")" = no ] || continue # it says it replaces the other, on purpose (#5590)
    tw_title=$(gh api "repos/{owner}/{repo}/pulls/$tw_first" --jq .title 2>/dev/null | tr -d '\r') || continue
    [ -n "$tw_title" ] || continue
    ! app_post_note_text "$tw_later" "$(twin_note "$tw_title" "$tw_first")" "the drive" || printf 'told: change %s closes what change %s already carries\n' "$tw_later" "$tw_first"
  done; }
}

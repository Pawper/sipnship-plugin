#!/bin/sh
# What a look reads again right before it writes a State, and the safety net for an
# approved change put back to waiting (#4748): the pull request, the issue's comments
# and the issue as they are at that moment, whether the newest question has an
# approval after it, the write from the labels as they now are, and the issues that
# wait although they were approved. Sourced by plan.sh after answers-lib.sh and
# stale-lib.sh (stale_apply uses these); functions only, REST only.

# stale_pull_now PR: the pull request as it is right now, over REST (one call), as
# TITLE<TAB>URL<TAB>STATE<TAB>HELD (yes when a queue:hold or hold label, or a
# "Queue: hold" line, holds it). Fails, printing nothing, when it cannot be read.
stale_pull_now() {
  gh api "repos/{owner}/{repo}/pulls/$1" --jq '[.title, .html_url, .state, ((([.labels[].name | ascii_downcase] | (index("queue:hold") // index("hold"))) != null) or ((.body // "") | test("(^|\n)[ \t]*Queue:[ \t]*hold"; "i")) | if . then "yes" else "no" end)] | @tsv' 2>/dev/null | tr -d '\r' | grep .
}

# stale_comments_now ISSUE: the issue's comments right now over REST (one call), one
# comment a line, oldest first, a line end inside a comment written as "\n". Fails
# when they cannot be read; an issue with no comment prints nothing and succeeds.
stale_comments_now() {
  gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | gsub("\n"; "\\n")' 2>/dev/null
}

# stale_ask_age ISSUE PULL: the seconds since the newest comment on ISSUE carrying PULL's held-ask
# mark was posted; prints 0 when it cannot be read, so an unreadable age never posts a second question.
stale_ask_age() {
  sk_at=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq "[.[] | select(.body | contains(\"$(held_ask_mark "$2")\"))] | last | .created_at" 2>/dev/null | tr -d '\r')
  [ -n "$sk_at" ] && sk_ep=$(date -u -d "$sk_at" +%s 2>/dev/null) || { echo 0; return 0; }
  echo $(( $(date +%s) - sk_ep ))
}

# stale_ask_old ISSUE PULL: "yes" when the question about PULL on ISSUE is older than ten minutes
# (STALE_ASK_FRESH seconds), so it is not in force once the State is set now (the audit counts only a
# question since the State or in the ten minutes before) and stale_apply asks again; else "no" (#6629).
stale_ask_old() {
  [ "$(stale_ask_age "$1" "$2")" -gt "${STALE_ASK_FRESH:-600}" ] 2>/dev/null && echo yes || echo no
}

# stale_issue_now ISSUE: the issue as it is right now over REST (one call): its
# state on the first line, then its labels, one a line. Fails when it cannot be read.
stale_issue_now() {
  gh api "repos/{owner}/{repo}/issues/$1" --jq '.state, (.labels[].name)' 2>/dev/null | tr -d '\r' | grep .
}

# stale_answered COMMENTS PULL ISSUE: "yes" when the newest question about PULL (the
# comment carrying its held-ask mark) has an approval after it, else "no". COMMENTS
# are stale_comments_now's lines. The approval is the fixed answer line the dashboard
# writes, read by answer_line (answers-lib.sh), naming ISSUE, and the newest answer
# after the question decides: choice 1 approves; choice 2, asking for changes, does
# not. A change held again with a newer question has no answer after it yet, so "no".
stale_answered() {
  sd_mark=$(held_ask_mark "$2"); sd_asked=no; sd_ok=no
  while IFS= read -r sd_c; do
    case "$sd_c" in *"$sd_mark"*) sd_asked=yes; sd_ok=no; continue ;; esac
    [ "$sd_asked" = yes ] || continue
    sd_a=$(answer_line "$sd_c"); [ -n "$sd_a" ] || continue
    [ "$(printf '%s' "$sd_a" | cut -d' ' -f1)" = "$3" ] || continue
    if [ "$(printf '%s' "$sd_a" | cut -d' ' -f2)" = 1 ]; then sd_ok=yes; else sd_ok=no; fi
  done <<EOF_STALE_ANSWERED
$1
EOF_STALE_ANSWERED
  echo "$sd_ok"
}

# words_hold_cleared PULL ISSUES: "yes" when the builder has answered the question about
# PULL on any of ISSUES (comma separated, what the change closes): its held-ask mark and an
# approval after it (stale_answered). A hold read only from a description's wording ends
# with the answer (#4781); one that cannot be read, or an issue never asked, says "no".
words_hold_cleared() {
  wc_o=$IFS; IFS=,; set -f
  for wc_i in $2; do
    [ -n "$wc_i" ] || continue
    wc_c=$(stale_comments_now "$wc_i") || continue
    if [ "$(stale_answered "$wc_c" "$1" "$wc_i")" = yes ]; then IFS=$wc_o; set +f; echo yes; return 0; fi
  done
  IFS=$wc_o; set +f; echo no
}

# pull_lines_settle LINES: the approval's pull lines ("NUMBER<TAB>held<TAB>CLOSES<TAB>REFS"),
# where a hold read only from wording is marked "words": it is "yes" while the question is
# unanswered and "no" once answered (words_hold_cleared). Any other line is left as it is.
pull_lines_settle() {
  printf '%s\n' "$1" | while IFS="	" read -r pls_n pls_h pls_c pls_r; do
    [ -n "$pls_n" ] || continue
    if [ "$pls_h" = words ]; then pls_h=yes; [ "$(words_hold_cleared "$pls_n" "$pls_c")" != yes ] || pls_h=no; fi
    printf '%s\t%s\t%s\t%s\n' "$pls_n" "$pls_h" "$pls_c" "$pls_r"
  done
}

# stale_put_state ISSUE FROM SLUG: set ISSUE's State to SLUG from the issue as it is
# at this moment: read again (one call), every label on it now kept, only its State
# swapped, and only when its State is still FROM (the plan's read may be old; an
# issue someone moved since is left as they put it). A read that fails writes nothing.
stale_put_state() {
  sp_now=$(stale_issue_now "$1") || { echo "stale: could not read #$1 just now, so nothing is written for it this time; the next look tries again."; return 0; }
  [ "$(printf '%s\n' "$sp_now" | head -n 1)" = open ] || return 0
  sp_labels=$(printf '%s\n' "$sp_now" | sed 1d)
  [ "$(state_of_labels "$(printf '%s\n' "$sp_labels" | tr '\n' ',')")" = "$2" ] || return 0
  stale_labels_json "$sp_labels" "$3" | gh api -X PUT "repos/{owner}/{repo}/issues/$1/labels" --input - >/dev/null 2>&1 \
    || echo "stale: could not change #$1's State; it is read as $3 for this plan only."
}

# stale_approved_candidates FACTS PULLS: the issues that wait on the builder
# (Waiting on you) while an open pull request that closes them has no hold, one
# "approved<TAB>ISSUE<TAB>PULL<TAB>TITLE" line each. No call: a guess from the look's
# own read, which stale_approved_lines confirms before anything is said or written.
stale_approved_candidates() {
  sc_us=$(printf '\037')
  printf '%s\n' "$1" | tr -d '\r' | tr '\t' "$sc_us" | while IFS="$sc_us" read -r sc_kind sc_num sc_title sc_labels sc_rest; do
    [ "$sc_kind" = issue ] || continue
    if command -v labels_facts >/dev/null 2>&1; then labels_facts "$sc_labels"; else lf_state=$(state_of_labels "$sc_labels"); fi; [ "$lf_state" = waiting-on-owner ] || continue  # no process an issue where labels-lib.sh is loaded (#3955)
    pull_closing "$2" "$sc_num"; [ "$pc_found" = yes ] || continue
    [ "$pc_held" != yes ] || continue
    printf 'approved\t%s\t%s\t%s\n' "$sc_num" "$pc_pr" "$sc_title"
  done
}

# stale_approved_lines FACTS PULLS: the safety net. An issue that waits on the builder
# although the newest question about its change has an approval after it, and that
# change has no hold, was put back by a look that began before the approval; it is
# said as a `stale` line, "stale<TAB>ISSUE<TAB>approved<TAB>PULL<TAB>TITLE", so the
# plan puts it right. An issue that waits for any other reason is never said. REST:
# two reads (its comments, its pull request) for each issue whose pull request is open
# with no hold, at most PLAN_APPROVED_READS (20) a look; a read that fails says nothing.
stale_approved_lines() {
  sn_n=0
  stale_approved_candidates "$1" "$2" | while IFS="	" read -r sn_k sn_num sn_pr sn_title; do
    [ "$sn_n" -lt "${PLAN_APPROVED_READS:-20}" ] || break
    sn_n=$((sn_n + 1))
    sn_c=$(stale_comments_now "$sn_num") || continue
    [ "$(stale_answered "$sn_c" "$sn_pr" "$sn_num")" = yes ] || continue
    sn_p=$(stale_pull_now "$sn_pr") || continue
    [ "$(printf '%s' "$sn_p" | cut -f3)" = open ] && [ "$(printf '%s' "$sn_p" | cut -f4)" = no ] || continue
    printf 'stale\t%s\tapproved\t%s\t%s\n' "$sn_num" "$sn_pr" "$sn_title"
  done
}

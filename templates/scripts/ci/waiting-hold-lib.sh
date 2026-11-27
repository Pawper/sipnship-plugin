#!/bin/sh
# A change made for the owner's read is held while its issue waits on the owner (#2030), label or not.
# Sourced by the merge queue, the drive's approval step, scripts/state.sh and the nightly audit; the
# pure helper is text in and text out, the two readers use REST (gh api), never GraphQL.
# hold_prs_for_issue, which sets the label from the state, holds only a pull request the issue's own
# comments name as held (issue_held_ask_prs): only a new or amended design, a change to prices, policy
# or what is asked of users, or one the issue says the owner wants to read is ever held this way. A fix
# with tests, a change to the project's own scripts, a release and a regenerated file are never held, so
# an issue that merely shares an unrelated wait with such a pull request holds nothing of it (#3109).

# prs_closing_waiting PAIRS WAITING
# PAIRS is one "PR<TAB>BODY" line a pull request (BODY on one line); WAITING the numbers of the issues
# waiting on the owner, one per line. Prints "PR<TAB>ISSUE" for each pull request whose body closes
# (Closes, Fixes or Resolves #N, any case) one of them, ISSUE being the first that waits.
prs_closing_waiting() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v waiting="$2" '
    BEGIN { n = split(waiting, w, "\n"); for (i = 1; i <= n; i++) { gsub(/[ \t\r#]/, "", w[i]); if (w[i] != "") wait[w[i]] = 1 } }
    NF >= 2 {
      body = tolower($2)
      while (match(body, /(close[sd]?|fix(e[sd])?|resolve[sd]?):? #[0-9]+/)) {
        ref = substr(body, RSTART, RLENGTH); sub(/.*#/, "", ref)
        if (ref in wait) { print $1 "	" ref; break }
        body = substr(body, RSTART + RLENGTH)
      }
    }'
}

# waiting_issue_numbers: the open issues waiting on the owner, one number per line (either label form).
waiting_issue_numbers() {
  gh api "repos/{owner}/{repo}/issues?state=open&per_page=100" --paginate \
    --jq '.[] | select(.pull_request | not) | select([.labels[].name | ascii_downcase | test("^state: ?waiting-on-owner$")] | any) | .number' 2>/dev/null | tr -d '\r'
}

# open_pr_pairs: every open pull request as "NUMBER<TAB>HOLD<TAB>BODY", HOLD being held or free (a queue:hold or
# hold label, or a "Queue: hold" line), BODY on one line.
open_pr_pairs() {
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --paginate --jq '.[] | [.number, ((([.labels[].name | ascii_downcase] | (index("queue:hold") // index("hold"))) != null) or ((.body // "") | test("(^|\n)[ \t]*Queue:[ \t]*hold"; "i")) | if . then "held" else "free" end), ((.body // "") | gsub("[\r\n]+"; " "))] | @tsv' 2>/dev/null | tr -d '\r'
}

# open_pr_body_only_holds: the open pull requests whose body says "Queue: hold" but which carry no hold label,
# one number per line. The queue holds them anyway; the audit names them so the label is put right.
open_pr_body_only_holds() {
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --paginate --jq '.[] | select(((.body // "") | test("(^|\n)[ \t]*Queue:[ \t]*hold"; "i")) and (([.labels[].name | ascii_downcase] | (index("queue:hold") // index("hold"))) == null)) | .number' 2>/dev/null | tr -d '\r'
}

# issue_held_ask_prs ISSUE: the pull request numbers ISSUE's comments name with
# the held-ask mark (held_ask_mark, scripts/ci/ask-lib.sh: "<!-- sipnship-held-ask
# #N -->"), one per line. Its wait is then about approving that pull request
# itself: a new or amended design, a change to prices, policy or what is asked
# of users, or one the issue says the owner wants to read. REST, one call;
# nothing when its wait names none, as for a fix with tests, a change to the
# project's own scripts, a release or a regenerated file, none of which is
# ever held (specs/022-asks, #3109).
issue_held_ask_prs() {
  gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[].body' 2>/dev/null | tr -d '\r' \
    | grep -oE '<!-- sipnship-held-ask #[0-9]+ -->' | grep -oE '[0-9]+' | sort -un
}

# hold_prs_for_issue ISSUE
# Puts queue:hold on every open pull request that closes ISSUE, has no hold yet, and ISSUE's own comments
# name as held (issue_held_ask_prs): only then is the issue's wait about approving that pull request
# itself, never an unrelated decision it happens to share (#3109). Says each in one line. state.sh calls
# it in the same step that sets the issue to waiting on the owner.
hold_prs_for_issue() {
  hp_pairs=$(open_pr_pairs | awk -F'\t' '$2 == "free" { print $1 "\t" $3 }')
  hp_marked=" $(issue_held_ask_prs "$1" | tr '\n' ' ') "
  for hp_pr in $(prs_closing_waiting "$hp_pairs" "$1" | cut -f1); do
    case "$hp_marked" in *" $hp_pr "*) ;; *) continue ;; esac
    if gh api -X POST "repos/{owner}/{repo}/issues/$hp_pr/labels" -f 'labels[]=queue:hold' >/dev/null 2>&1; then
      echo "Pull request #$hp_pr closes #$1, which now waits on you: queue:hold is on it, so it is not merged unread."
    else
      echo "Pull request #$hp_pr closes #$1, which now waits on you: queue:hold could not be set; set it by hand." >&2
    fi
  done
}

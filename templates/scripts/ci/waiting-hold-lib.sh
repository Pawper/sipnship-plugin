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

# held_names NUMBERS PAIRS: the pull requests the queue names as held, " #N" each, and for one held through its issue,
# " #N (its issue #I waits on the owner)", from the "PR<TAB>ISSUE" lines prs_closing_waiting prints (#4629).
held_names() {
  for hn_n in $1; do
    hn_i=$(printf '%s\n' "${2:-}" | awk -F'\t' -v n="$hn_n" '$1 == n { print $2; exit }')
    if [ -n "$hn_i" ]; then printf ' #%s (its issue #%s waits on the owner)' "$hn_n" "$hn_i"; else printf ' #%s' "$hn_n"; fi
  done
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
    # One the owner already read and approved stays free (#3543); only a changed design asks again.
    [ "$(pr_approval_state "$hp_pr" | cut -f1)" != kept ] || continue
    if gh api -X POST "repos/{owner}/{repo}/issues/$hp_pr/labels" -f 'labels[]=queue:hold' >/dev/null 2>&1; then
      echo "Pull request #$hp_pr closes #$1, which now waits on you: queue:hold is on it, so it is not merged unread."
    else
      echo "Pull request #$hp_pr closes #$1, which now waits on you: queue:hold could not be set; set it by hand." >&2
    fi
  done
}

# An approval is kept (#3543). When the owner lets a held change land, the service leaves a comment carrying
# the approval mark; a hold the drive or a coordinator took off by hand leaves the earlier design-held mark.
# Either is the record that the owner has read it, and nothing puts a hold back on a change it covers: not the
# queue's design hold, not the "Queue: hold" line it still carries, not the hold a waiting issue sets, and not a
# later commit that only brings main in. Only a commit that changes what the owner read (a file under specs/ or
# design/mocks/, by a commit that is not a merge) asks again, and it names the files.

# design_files_of FILES: the lines of FILES (one path per line) that are what the owner reads: specs and mocks.
design_files_of() {
  printf '%s\n' "$1" | tr -d '\r' | grep -E '^(specs/|design/mocks/)' | sort -u
}

# approval_changed_words FILES: the plain line saying what changed since the approval, FILES one per line.
approval_changed_words() {
  printf 'Held again for your read: this changed since you approved it: %s.' "$(printf '%s\n' "$1" | tr -d '\r' | awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 }')"
}

# pr_hold_baseline PR: when the owner last read it (the latest approval mark's comment, else the latest
# design-held mark's), as GitHub's UTC time, or nothing when no mark is on it. REST, one call.
pr_hold_baseline() {
  pb_c=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --paginate --jq '.[] | [.created_at, (if (.body | contains("sipnship-hold-approved")) then "approved" elif (.body | contains("sipnship-design-held")) then "held" else "" end)] | @tsv' 2>/dev/null | tr -d '\r')
  pb_a=$(printf '%s\n' "$pb_c" | awk -F'\t' '$2 == "approved" { print $1 }' | sort | tail -n 1)
  [ -n "$pb_a" ] || pb_a=$(printf '%s\n' "$pb_c" | awk -F'\t' '$2 == "held" { print $1 }' | sort | tail -n 1)
  printf '%s' "$pb_a"
}

# pr_design_changed_since PR TIME: the spec and mock files a commit of PR's own (not a merge of main) changed
# after TIME, one per line. REST: the commit list, then each later single-parent commit's files.
pr_design_changed_since() {
  for pd_sha in $(gh api "repos/{owner}/{repo}/pulls/$1/commits?per_page=100" --paginate --jq ".[] | select((.parents | length) == 1) | select(.commit.committer.date > \"$2\") | .sha" 2>/dev/null | tr -d '\r'); do
    gh api "repos/{owner}/{repo}/commits/$pd_sha" --jq '.files[].filename' 2>/dev/null | tr -d '\r'
  done | grep -E '^(specs/|design/mocks/)' | sort -u
}

# pr_approval_state PR: "none" (no record of a read), "kept" (read, and the design not changed since), or
# "changed" followed by a tab and the changed files joined by commas.
pr_approval_state() {
  pa_at=$(pr_hold_baseline "$1")
  [ -n "$pa_at" ] || { echo none; return 0; }
  pa_files=$(pr_design_changed_since "$1" "$pa_at")
  if [ -n "$pa_files" ]; then printf 'changed\t%s\n' "$(printf '%s\n' "$pa_files" | awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 }')"; else echo kept; fi
}

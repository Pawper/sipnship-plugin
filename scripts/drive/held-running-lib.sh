#!/bin/sh
# An issue whose only open pull request is held for the owner's read has no
# agent at work, whatever its State label says, so it is not a running unit:
# nothing waits behind it (#2055). Pure helpers, text in and text out.
# PULLS are the plan's pull lines: NUMBER<TAB>HELD(yes|no)<TAB>CLOSES[<TAB>REFS],
# issue numbers comma separated.

# held_only_issues PULLS
# The issues (one a line) that an open pull request held for the owner closes
# (its Closes line alone: a Part of or Refs line holds nothing, #2269), and that no open pull request not held closes or names: the held
# read is all there is of their work.
held_only_issues() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $1 == "" { next }
    {
      n = split($3, a, ",")
      for (i = 1; i <= n; i++) if (a[i] != "") { if ($2 == "yes") held[a[i]] = 1; else live[a[i]] = 1 }
    }
    END { for (k in held) if (!(k in live)) print k }' | sort -n
}

# held_pull_of_issues PULLS
# "ISSUE<TAB>PULL" for every issue (a Closes line alone) of a pull request held for the owner, one a line. The hold on an issue whose guess is empty because its only change waits for a read says so, never "names no file" (#2273).
held_pull_of_issues() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 != "" && $2 == "yes" { n = split($3, a, ","); for (i = 1; i <= n; i++) if (a[i] != "" && !(a[i] in seen)) { seen[a[i]] = 1; print a[i] "\t" $1 } }'
}

# without_issues LIST OMIT: the numbers of LIST (one a line) that are not in OMIT (one a line).
without_issues() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v omit="$(printf '%s\n' "$2" | tr -d '\r' | tr '\n' ' ')" '
    BEGIN { n = split(omit, a, " "); for (i = 1; i <= n; i++) skip[a[i]] = 1 }
    NF && !($1 in skip)'
}

# held_pull_numbers PULLS: the numbers of the pull requests held for the owner, one a line.
held_pull_numbers() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$2 == "yes" && $1 != "" { print $1 }'
}

# issue_titles_from_facts FACTS: "NUMBER<TAB>TITLE" for every issue fact line
# (facts are "issue<TAB>NUMBER<TAB>TITLE<TAB>..."), one a line. An area hold
# names the issue it waits behind by title, so this must be set on its own
# reachable line, never hidden after a trailing comment (#2066).
issue_titles_from_facts() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" { print $2 "\t" $3 }'
}

# plan_running COMMENTS SNAPSHOT PR_LIST PULLS
# The issues of the round really at work, by the one rule approval.sh reads too
# (running_round, round-state-lib.sh): an issue of the latest started round is in
# progress without its only pull request held for the owner, or a pull request of
# a unit is open and not held; a unit whose pull request merged or closed has
# landed, whatever State its issues are left in (#2104). SNAPSHOT is the plan's
# snapshot lines, PR_LIST the open pull requests (number first, unit separator
# between fields), PULLS
# the plan's pull lines.
plan_running() {
  pr_all=$(printf '%s\n' "$3" | cut -d"$(printf '\037')" -f1 | sed '/^$/d')
  pr_inprog=$(without_issues "$(printf '%s\n' "$2" | awk -F'\t' '$1 == "issue" && $4 == "in-progress" { print $2 }')" "$(held_only_issues "$4")")
  pr_open=$(without_issues "$pr_all" "$(held_pull_numbers "$4")")
  running_round "$1" "$pr_inprog" "$pr_open" "$pr_all"
}

# refs_held_pr PR_LIST NUMBER: the number of an open pull request held for the
# owner's read that only refers to the issue (Part of, Refs: the Closes line
# alone holds an issue, #2269), or nothing. PR_LIST is the plan's pull request
# list, one a line, fields separated by the unit separator (number, branch,
# head sha, labels, hold line, closes, refs). An issue whose earlier draft
# waits for the builder's read is not started again for the part built after
# it (#3102).

refs_held_pr() {
  rh_us=$(printf '\037')
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$rh_us" read -r rh_num rh_ref rh_sha rh_labels rh_hold rh_closes rh_refs; do
    [ -n "$rh_num" ] || continue
    case ",$rh_refs," in *",$2,"*) ;; *) continue ;; esac
    [ "$(held_by "$rh_labels" "$rh_hold")" = yes ] || continue
    echo "$rh_num"; break
  done
}

# refs_open_pr PR_LIST NUMBER: the number of an open pull request that is not held and only refers to the issue (Part of, Refs, a Spec line, Follows), or nothing. Its draft is already open, so the part left is not started again (#3208).
refs_open_pr() {
  ro_us=$(printf '\037')
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$ro_us" read -r ro_num ro_ref ro_sha ro_labels ro_hold ro_closes ro_refs; do
    [ -n "$ro_num" ] || continue
    case ",$ro_refs," in *",$2,"*) echo "$ro_num"; break ;; esac
  done
}

# held_draft_hold: for the issue the plan loop is on (num, title, left_say, pr_list, reasons): adds a hold line and returns 0 when it has a part left and its earlier draft is held for the builder's read (#3102).
held_draft_hold() {
  case "$left_say" in left*) ;; *) return 1 ;; esac
  hd_pr=$(refs_held_pr "$pr_list" "$num"); hd_why="Its draft is waiting for your read (#$hd_pr); no agent is started on it"
  if [ -z "$hd_pr" ]; then hd_pr=$(refs_open_pr "$pr_list" "$num"); [ -n "$hd_pr" ] || return 1; hd_why="Its pull request (#$hd_pr) is already open and carries it; no agent is started on it"; fi
  reasons=$(printf '%s\nhold\t%s\t%s\t%s\n' "$reasons" "$num" "$title" "$hd_why" | sed '/^$/d')
}

# design_held_pr PR_LIST NUMBER [TEXT]: the number of an open pull request held for the owner's read, on a design branch (its name says design, spec or mock), that refers to the issue, or nothing. Answering that design's open decisions is not approving it: the build waits for the design to land (#3230). TEXT is the issue's own words: a held pull request it names as its design (the word design or spec within sixty characters before the number) is the design too, whatever its branch is called, so a build filed ahead of its design waits whichever of the two names the other (#3367).
design_held_pr() {
  dh_us=$(printf '\037')
  dh_named=$(printf '%s\n' "${3:-}" | tr -d '\r' | tr '\n' ' ' | grep -oiE '(design|spec)[^#]{0,60}#[0-9]+' | grep -oE '[0-9]+$' | tr '\n' ',')
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$dh_us" read -r dh_num dh_ref dh_sha dh_labels dh_hold dh_closes dh_refs; do
    [ -n "$dh_num" ] || continue
    [ "$(held_by "$dh_labels" "$dh_hold")" = yes ] || continue
    case ",$dh_named" in *",$dh_num,"*) echo "$dh_num"; break ;; esac
    case ",$dh_refs," in *",$2,"*) ;; *) continue ;; esac
    case "$dh_ref" in *[Dd]esign*|*[Ss]pec*|*[Mm]ock*) ;; *) continue ;; esac
    echo "$dh_num"; break
  done
}

# design_held_hold: for the issue the plan loop is on (num, title, issue_text, pr_list, reasons): adds a hold line and returns 0 when a pull request carrying its design is open and held for the builder's read, whatever the state of the design's decisions (#3230). It runs before held_draft_hold, so a part-left issue gets these words too. The design landing frees the build with no one touching it: its pull request is no longer open, so it is no longer in the list.
design_held_hold() {
  dd_pr=$(design_held_pr "$pr_list" "$num" "${issue_text:-}"); [ -n "$dd_pr" ] || return 1
  reasons=$(printf '%s\nhold\t%s\t%s\tIts design is waiting for your read (#%s); no agent is started on it\n' "$reasons" "$num" "$title" "$dd_pr" | sed '/^$/d')
}

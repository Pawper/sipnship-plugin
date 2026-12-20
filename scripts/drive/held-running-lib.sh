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
    held_by "$rh_labels" "$rh_hold" >/dev/null; [ "$hb" = yes ] || continue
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

# own_words TEXT: TEXT without what someone else said in it, since a number inside a quotation is not a note of the issue's own (#3476): the section headed "What the builder said" (or "What was seen") up to the next heading, any line starting with ">", and any span in double quotes. A design in #N named by the issue's own sentences stays.
own_words() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^#+[ \t]/ { skip = ($0 ~ /[Ww]hat (the builder said|was seen)/) }
    skip || /^[ \t]*>/ { next }
    { gsub(/"[^"]*"/, ""); print }'
}

# design_held_pr PR_LIST NUMBER [TEXT]: the number of an open pull request held for the owner's read, on a design branch (its name says design, spec or mock), that refers to the issue, or nothing. Answering that design's open decisions is not approving it: the build waits for the design to land (#3230). TEXT is the issue's own words: a held pull request it names as its design (the word design or spec within sixty characters before the number) is the design too, whatever its branch is called, so a build filed ahead of its design waits whichever of the two names the other (#3367).
design_held_pr() {
  design_held_pick "$@"; [ -z "$dd_pick" ] || echo "$dd_pick"
}

# design_held_pick PR_LIST NUMBER [TEXT]: design_held_pr's answer left in dd_pick, with no process started unless a held
# pull request's number is in TEXT (#3876). The plan asks it for every ready issue: reading every open pull request's labels
# and the issue's words with a handful of tools each time was thousands of process starts on a board of 70 ready issues.
hr_us=$(printf '\037')
design_held_pick() {
  held_rows_of "$1"; dd_pick=""; dp_named_read=no
  while IFS="$hr_us" read -r dp_num dp_ref dp_refs; do
    [ -n "$dp_num" ] || continue
    # Only a number the text holds can be one it names; its own words are read once, and only then.
    case "${3:-}" in *"$dp_num"*)
      [ "$dp_named_read" = yes ] || { dp_named=$(design_named "${3:-}"); dp_named_read=yes; }
      case ",$dp_named" in *",$dp_num,"*) dd_pick=$dp_num; return 0 ;; esac ;;
    esac
    case ",$dp_refs," in *",$2,"*) ;; *) continue ;; esac
    case "$dp_ref" in *[Dd]esign*|*[Ss]pec*|*[Mm]ock*) ;; *) continue ;; esac
    dd_pick=$dp_num; return 0
  done <<EOF_HELD_ROWS
$hr_rows
EOF_HELD_ROWS
  return 0
}

# held_rows_of PR_LIST: hr_rows, the held pull requests of PR_LIST in order ("NUMBER US BRANCH US REFS" a line), read
# once for a list and kept while the same list is asked again. No process started.
held_rows_of() {
  [ "${hr_set:-}" = 1 ] && [ "${hr_in-}" = "$1" ] && return 0
  hr_in=$1; hr_set=1; hr_rows=""
  while IFS="$hr_us" read -r hr_num hr_ref hr_sha hr_labels hr_hold hr_closes hr_refs; do
    [ -n "$hr_num" ] || continue
    held_by "$hr_labels" "$hr_hold" >/dev/null; [ "$hb" = yes ] || continue
    hr_rows="${hr_rows}${hr_num}${hr_us}${hr_ref}${hr_us}${hr_refs}
"
  done <<EOF_PR_ROWS
$1
EOF_PR_ROWS
  return 0
}

# design_named TEXT: the numbers TEXT's own words (own_words) name as a design, "N," each: "design" or "spec" with at
# most sixty characters but no "#" before "#N", ignoring case, read left to right as grep -o reads them. One process.
design_named() {
  printf '%s\n' "$1" | awk '
    { gsub(/\r/, "") }
    /^#+[ \t]/ { skip = ($0 ~ /[Ww]hat (the builder said|was seen)/) }
    skip || /^[ \t]*>/ { next }
    { gsub(/"[^"]*"/, ""); t = t $0 " " }
    END {
      s = tolower(t); L = length(s); i = 1
      while (i <= L) {
        w = 0
        if (substr(s, i, 6) == "design") w = 6; else if (substr(s, i, 4) == "spec") w = 4
        if (w) {
          rest = substr(s, i + w); j = index(rest, "#")
          if (j > 0 && j - 1 <= 60 && substr(rest, j + 1, 1) ~ /[0-9]/) {
            d = substr(rest, j + 1); match(d, /^[0-9]+/); out = out substr(d, 1, RLENGTH) ","
            i += w + j + RLENGTH; continue
          }
        }
        i++
      }
      printf "%s", out
    }'
}

# design_issue_number TEXT: the design issue a build names in its own literal
# "Design: #N" line (a field a design-first flow fills at the top of a
# build's body, read line by line so a line that merely starts with the word
# "Redesign:" is never read as this field): the number after it, or nothing
# when TEXT has no such line (#3389).
design_issue_number() {
  printf '%s\n' "$1" | tr -d '\r' | grep -im1 -E '^[ \t]*Design: *#[0-9]+' | grep -oE '[0-9]+' | head -1
}

# design_issue_hold FACTS PR_LIST TEXT: the whole reason (no caller
# formatting needed) a build is held when its own "Design: #N" line
# (design_issue_number) names a design issue whose pull request is open and
# held for the owner's read (its Closes line names the design: a Refs or
# Part of line holds nothing, the same rule #2269 reads elsewhere), or that
# has no pull request open yet but is itself labeled state:waiting-on-owner:
# the design is not settled either way, so the build is held too, in plain
# words (#3389). Nothing when the build names no design or that design is
# free. design_held_pr, above, finds a design named more loosely, or one
# whose own pull request already refs the build; this follows the one
# explicit field straight to the design issue's own state, which a build
# naming its design before the design has anything open needs, since
# nothing yet refs the build for design_held_pr to find.
design_issue_hold() {
  di_n=$(design_issue_number "${3:-}"); [ -n "$di_n" ] || return 1
  di_us=$(printf '\037')
  di_row=$(printf '%s\n' "$2" | tr -d '\r' | awk -F"$di_us" -v d="$di_n" '
    { m = split($6, a, ","); for (i = 1; i <= m; i++) if (a[i] == d) { print $1 "\t" $4 "\t" $5; exit } }')
  if [ -n "$di_row" ]; then
    di_pr=$(printf '%s\n' "$di_row" | cut -f1); di_labels=$(printf '%s\n' "$di_row" | cut -f2); di_hold=$(printf '%s\n' "$di_row" | cut -f3)
    if [ "$(held_by "$di_labels" "$di_hold")" = yes ]; then
      printf 'Its design is waiting for your read (#%s); no agent is started on it\n' "$di_pr"; return 0
    fi
  fi
  if printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' -v d="$di_n" '$1 == "issue" && $2 == d { if ("," $4 "," ~ /,(state: ?)?waiting-on-owner,/) f = 1 } END { exit !f }'; then
    printf 'Its design (#%s) waits on your answer; no agent is started on it\n' "$di_n"; return 0
  fi
  return 1
}

# design_held_hold: for the issue the plan loop is on (num, title, issue_text, pr_list, reasons, and facts): adds a hold line and returns 0 when a pull request carrying its design is open and held for the builder's read, whatever the state of the design's decisions (#3230), or when its own "Design: #N" line names a design issue held or waiting on the owner (design_issue_hold, #3389). It runs before held_draft_hold, so a part-left issue gets these words too. The design landing frees the build with no one touching it: its pull request is no longer open, so it is no longer in the list.
design_held_hold() {
  design_held_pick "$pr_list" "$num" "${issue_text:-}"; dd_pr=$dd_pick
  if [ -n "$dd_pr" ]; then
    reasons=$(printf '%s\nhold\t%s\t%s\tIts design is waiting for your read (#%s); no agent is started on it\n' "$reasons" "$num" "$title" "$dd_pr" | sed '/^$/d')
    return 0
  fi
  dd_why=$(design_issue_hold "${facts:-}" "$pr_list" "${issue_text:-}"); [ -n "$dd_why" ] || return 1
  reasons=$(printf '%s\nhold\t%s\t%s\t%s\n' "$reasons" "$num" "$title" "$dd_why" | sed '/^$/d')
}

# only_left_alone LEFT LIVE
# The issues (one a line) that a left-alone change (paused by a person, held for a read, a draft) closes and no other open change does:
# nobody works on them, so propose_round gives them no slot (#4819). LEFT and LIVE are issue numbers, comma or line separated.
only_left_alone() {
  printf '%s\n' "$1" | tr -d '\r' | tr ',' '\n' | awk -v live=" $(printf '%s' "$2" | tr -d '\r' | tr ',\n' '  ') " 'NF && !seen[$1]++ && !index(live, " " $1 " ")'
}

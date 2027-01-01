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

# held_through_issue PULL CLOSES WAITING LANDING
# "yes" when the queue holds PULL through an issue it closes: one of CLOSES (comma separated) is in WAITING, the issues
# waiting on the builder, and PULL is not in LANDING, the changes the builder pressed Land on (both space separated),
# as the queue's own batch_member_hold_why reads it, with no hold label needed (#5901).
held_through_issue() {
  case " $4 " in *" $1 "*) echo no; return 0 ;; esac
  for hti_i in $(printf '%s' "$2" | tr ',' ' '); do
    case " $3 " in *" $hti_i "*) echo yes; return 0 ;; esac
  done
  echo no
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

# held_rows_of PR_LIST: hr_rows, the held pull requests of PR_LIST in order ("NUMBER US BRANCH US REFS" a line), read
# once for a list and kept while the same list is asked again. No process started.
hr_us=$(printf '\037')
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

# NAMED_AWK: what a text's own words name, as awk functions: one reading for HELD_AWK and for the short body the
# board makes (board_body_facts, hold-reasons-lib.sh, #5755). No apostrophe may appear in it.
NAMED_AWK='
  # The numbers the own words of a text name as a design, "N," each: what someone else said in it (the section headed "What the
  # builder said" or "What was seen", a quoted line, a span in double quotes) is not a note of the issue own (#3476).
  function own_words(text,   L, n, i, skip, t, s) {
    n = split(text, L, "\n")
    for (i = 1; i <= n; i++) {
      s = L[i]; gsub(/\r/, "", s)
      if (s ~ /^#+[ \t]/) skip = (s ~ /[Ww]hat (the builder said|was seen)/)
      if (skip || s ~ /^[ \t]*>/) continue
      gsub(/"[^"]*"/, "", s); t = t s " "
    }
    return t
  }
  function design_named(text,   s, len, i, w, rest, j, d, out) {
    s = tolower(own_words(text)); len = length(s); i = 1
    while (i <= len) {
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
    return out
  }
  # The numbers a text says it waits to have read, "N," each: "held until ... #N is read", "waits on the read of #N" (#5179).
  function read_waits(text,   s, L, n, i, t, out) {
    s = tolower(own_words(text)); n = split(s, L, /[.;!?]( |$)/)
    for (i = 1; i <= n; i++) {
      t = L[i]
      if (t !~ /(^|[^a-z])(read|decided)($|[^a-z])/) continue
      while (match(t, /(held (until|for|on)|hold until|waits? (on|for)|waiting (on|for)|blocked (by|on|until)|not (to be )?(built|started) until)/)) {
        t = substr(t, RSTART + RLENGTH)
        if (match(t, /#[0-9]+/) && RSTART <= 80) out = out substr(t, RSTART + 1, RLENGTH - 1) ","
      }
    }
    return out
  }
  # The numbers S names as "#N", "issue N", "pull request N" or "PR N", "N," each.
  function refs_in(s,   out, t) {
    while (match(s, /(#|(issue|pull request|pr) #?)[0-9]+/)) {
      t = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
      match(t, /[0-9]+/); out = out substr(t, RSTART) ","
    }
    return out
  }
  # The numbers S names right after "design", "spec" or "mock", "N," each; a landing between the two words and the
  # number ("once the design lands, #13 starts") names something else.
  function design_refs(s,   out, gap) {
    while (match(s, /(design|spec|mock)/)) {
      s = substr(s, RSTART + RLENGTH)
      if (!match(s, /(#|(issue|pull request|pr) #?)[0-9]+/) || RSTART > 40) continue
      gap = substr(s, 1, RSTART - 1)
      if (gap !~ /land|merg/) out = out refs_in(substr(s, RSTART, RLENGTH))
    }
    return out
  }
  # The numbers a text says it is built only after its design lands, "L" before each: "starts only after its design has
  # landed", "the design is not landed; PR N still open" (#5869). "this design" is the text s own, and holds nothing.
  # A sentence that says it has not landed gives every number in it; else the ones named beside "design", there or in
  # CONTEXT (the text itself when empty).
  function land_waits(text, context,   s, L, n, i, j, m, a, t, r, out, no) {
    s = tolower(own_words(text)); n = split(s, L, /[.!?]( |$)/)
    for (i = 1; i <= n; i++) {
      t = " " L[i] " "
      gsub(/ this (design|spec|mock)/, " it", t)
      no = (t ~ /[^a-z](design|spec|mock)s?[^a-z]([^.!?]*[^a-z])?(not|hasn.t|has not)( yet)?( been)? (landed|merged)[^a-z]/)
      if (!no && t !~ /[^a-z](after|until|once|when) ([^.!?]*[^a-z])?(design|spec|mock)s?[^a-z]([^.!?]*[^a-z])?(lands|landed|has merged|is merged|merges)[^a-z]/) continue
      r = no ? refs_in(t) : design_refs(t)
      if (r == "") r = design_refs(tolower(own_words(context == "" ? text : context)))
      m = split(r, a, ",")
      for (j = 1; j <= m; j++) if (a[j] != "") out = out "L" a[j] ","
    }
    return out
  }
'

# HELD_AWK: why a ready issue is not started because a pull request is held or open, as awk functions the plan runs over
# every ready issue at once (plan-ready-lib.sh, #3955). ROWS are held_rows_of's lines, PRS the plan's pull request list
# (number, branch, head sha, labels, hold line, closes, refs), FACTS the board's lines. No apostrophe may appear in it.
HELD_AWK="$NAMED_AWK"'
  function held_load(rows, prs, facts,   L, n, i, f, m, a, j) {
    n = split(rows, L, "\n")
    for (i = 1; i <= n; i++) if (split(L[i], f, "\037") > 0 && f[1] != "") { nh++; hnum[nh] = f[1]; href[nh] = f[2]; hrefs[nh] = f[3]; isheld[f[1]] = 1 }
    n = split(prs, L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); split(L[i], f, "\037"); if (f[1] == "") continue
      np++; pnum[np] = f[1]; prefs[np] = f[7]; openpull[f[1]] = 1
      m = split(f[6], a, ","); for (j = 1; j <= m; j++) if (a[j] != "" && !(a[j] in closer)) closer[a[j]] = f[1]
    }
    n = split(facts, L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); split(L[i], f, "\t")
      if (f[1] == "issue") openissue[f[2]] = f[3]
      if (f[1] == "issue" && ("," f[4] ",") ~ /,(state: ?)?waiting-on-owner,/ && !(f[2] in waiting)) waiting[f[2]] = f[3]
    }
  }
  # The held pull request carrying the design of issue NUM, or "": one on a design branch (its name says design, spec or mock)
  # that refers to the issue, or one the issue own words name as its design, whatever its branch is called (#3230, #3367).
  function design_held_pr(num, text,   i, named, read) {
    for (i = 1; i <= nh; i++) {
      if (index(text, hnum[i])) {
        if (!read) { named = design_named(text); read = 1 }
        if (index("," named, "," hnum[i] ",")) return hnum[i]
      }
      if (index("," hrefs[i] ",", "," num ",") && href[i] ~ /[Dd]esign|[Ss]pec|[Mm]ock/) return hnum[i]
    }
    return ""
  }
  # The number a build names in its own literal "Design: #N" line, so "Redesign:" is never read as the field (#3389).
  # From the board a line end before it is one record-separator byte (board_body_facts, #3024).
  function design_issue_number(text,   L, n, i, s) {
    n = split(text, L, /[\n\036]/)
    for (i = 1; i <= n; i++) {
      s = L[i]; gsub(/\r/, "", s)
      if (tolower(s) ~ /^[ \t]*design: *#[0-9]+/) { match(s, /[0-9]+/); return substr(s, RSTART, RLENGTH) }
    }
    return ""
  }
  # The reason a build is held by the design its Design line names: the pull request closing that design is held for the read,
  # or the design issue itself waits on the owner (#3389). A Refs or Part of line holds nothing (#2269).
  function design_issue_why(text,   d) {
    d = design_issue_number(text); if (d == "") return ""
    if ((d in closer) && (closer[d] in isheld)) return "Its design is waiting for your read (#" closer[d] "); no agent is started on it"
    if (d in waiting) return "Its design (#" d ") waits on your answer; no agent is started on it"
    return ""
  }
  # Why the build waits on its design, or "" (#3230, #3389).
  function design_why(num, text,   p) {
    p = design_held_pr(num, text)
    if (p != "") return "Its design is waiting for your read (#" p "); no agent is started on it"
    return design_issue_why(text)
  }
  # The note an agent that built nothing left, the newest of the issue notes (one comment a line), or "" (#5179).
  function nothing_built(notes,   L, n, i, a, last) {
    n = split(notes, L, "\n")
    for (i = 1; i <= n; i++) if (L[i] ~ /^[ \t]*Nothing was built here:/) { split(L[i], a, /\\n/); last = a[1] }
    return last
  }
  # The newest entry of the issue status note (one comment a line), or "": a build may say there that it starts only after
  # its design is read (#5567). Earlier entries are folded away and hold nothing.
  function status_note(notes,   L, n, i, s) {
    n = split(notes, L, "\n")
    for (i = n; i >= 1; i--) if (L[i] ~ /^[ \t]*<!-- sipnship-status/) { s = L[i]; sub(/<!-- sipnship-earlier.*/, "", s); gsub(/\\n/, "\n", s); return s }
    return ""
  }
  # Why the build waits on a read or a landing it names, "" once what it names has landed: REFS as read_waits and
  # land_waits give them ("A" entries are a left note s own wait, read by left_wait_why).
  function read_wait_why(num, refs,   a, n, i, d, land) {
    n = split(refs, a, ",")
    for (i = 1; i <= n; i++) {
      d = a[i]; land = sub(/^L/, "", d); if (d == "" || d ~ /^A/ || d == num) continue
      if (d in isheld) return "Its design is waiting for your read (#" d "); no agent is started on it"
      if ((d in closer) && (closer[d] in isheld)) return "Its design is waiting for your read (#" closer[d] "); no agent is started on it"
      if (d in waiting) return "Its design (#" d ") waits on your answer; no agent is started on it"
      if (land && ((d in openissue) || (d in openpull) || (d in closer))) return "Its design (#" d ") has not landed yet; no agent is started on it"
    }
    return ""
  }
  # The issue the newest status note says it waits on, from its "Waits on: #N" line, or "" (#6204).
  function status_wait_ref(note,   L, n, i, s) {
    n = split(note, L, "\n")
    for (i = 1; i <= n; i++) {
      s = tolower(L[i])
      if (s ~ /^[ \t>*_-]*waits on:/ && match(s, /#[0-9]+/)) return substr(s, RSTART + 1, RLENGTH - 1)
      # The same said in a sentence: "It waits on #N", or a fix that is an open change waiting to land (#7174). A line
      # saying the wait is over ends the look: the newest entry comes first.
      if (s ~ /(no longer|not) (waits|waiting|blocked)|wait (is|has) (now )?(over|ended)/) return ""
      if (match(s, /(waits|waiting|blocked)( (on|for|by))?:? [^#.;]*#[0-9]+/) || match(s, /open (change|pull request)[^#.;]*#[0-9]+/) || match(s, /#[0-9]+[^.;#]* waiting to land/)) {
        s = substr(s, RSTART, RLENGTH); match(s, /#[0-9]+/); return substr(s, RSTART + 1, RLENGTH - 1)
      }
    }
    return ""
  }
  # The open issue a left note says its remainder waits on holds the issue, in the words a wait in the body gets, until it
  # closes (#6019).
  function left_wait_why(num, ref) {
    if (ref == "" || ref == num || !((ref in openissue) || (ref in openpull))) return ""
    if (!(ref in openissue)) return "Waits for change " ref " to land (after: " ref ")"
    if (ref in waiting) return "Waits on your answer on \"" openissue[ref] "\" (after: " ref ")"
    if ((ref in closer) && (closer[ref] in isheld)) return "Waits on your read of \"" openissue[ref] "\" (after: " ref ")"
    return "Waits for \"" openissue[ref] "\" to land (after: " ref ")"
  }
  # An issue with a part left whose earlier draft is held for the read (#3102), or whose pull request that only refers to it is
  # already open (#3208), is not started again.
  function draft_why(num, say,   i) {
    if (say !~ /^left\t/) return ""
    for (i = 1; i <= nh; i++) if (index("," hrefs[i] ",", "," num ",")) return "Its draft is waiting for your read (#" hnum[i] "); no agent is started on it"
    for (i = 1; i <= np; i++) if (index("," prefs[i] ",", "," num ",")) return "Its pull request (#" pnum[i] ") is already open and carries it; no agent is started on it"
    return ""
  }
'

# only_left_alone LEFT LIVE
# The issues (one a line) that a left-alone change (paused by a person, held for a read, a draft) closes and no other open change does:
# nobody works on them, so propose_round gives them no slot (#4819). LEFT and LIVE are issue numbers, comma or line separated.
only_left_alone() {
  printf '%s\n' "$1" | tr -d '\r' | tr ',' '\n' | awk -v live=" $(printf '%s' "$2" | tr -d '\r' | tr ',\n' '  ') " 'NF && !seen[$1]++ && !index(live, " " $1 " ")'
}

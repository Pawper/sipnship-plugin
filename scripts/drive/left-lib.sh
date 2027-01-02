#!/bin/sh
# What is left of an issue, when an agent that built only part said so (#1623).
# One change closes its issue and a leftover is a new issue, so nothing here
# reads an issue as partly landed. A note in the fixed form, on a line of its
# own in a comment, sizes and places the issue from what it names:
#     Left: <what is still to build> | areas: <area names>
# The newest note wins, but a wait any such note named stays until it is over (#6502). Pure; sourced by plan.sh and the plugin tests.

# LEFT_AWK: the readers of an issue's comments as awk functions, used by the
# shell functions below and by the plan over every ready issue at once
# (plan-ready-lib.sh, #3955). No apostrophe may appear in it.
LEFT_AWK='
  function left_nothing(w) { return tolower(w) ~ /^nothing( left( to build)?| to build)?[.]*$/ }
  function left_trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
  # A status note (one comment a line, newest entry on top) read as its entries, one a line, oldest first, so a
  # reader that goes by the newest line finds the newest entry; any other comment is left as it is (#5754).
  function note_unfold(c,   L, n, i, sep, rest, p, q, k, e, ent, out, j) {
    sep = "\\n<!-- sipnship-entry "
    n = split(c, L, "\n")
    for (i = 1; i <= n; i++) {
      if (L[i] !~ /^[ \t]*<!-- sipnship-status -->/) { out = out L[i] "\n"; continue }
      rest = L[i]; k = 0
      while ((p = index(rest, sep)) > 0) {
        rest = substr(rest, p + length(sep)); e = rest; q = index(e, sep)
        if (q) e = substr(e, 1, q - 1)
        ent[++k] = e
      }
      if (k == 0) out = out L[i] "\n"
      for (j = k; j >= 1; j--) out = out ent[j] "\n"
    }
    return out
  }
  function left_say(c,   L, n, i, ln, m, j, l, w, a, p, words, areas, state) {
    n = split(note_unfold(c), L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); if (L[i] ~ /^[ \t]*$/) continue
      m = split(L[i], ln, /\\n/)
      for (j = 1; j <= m; j++) if (ln[j] ~ /^[ \t]*Left:[ \t]*[^|]+(\|[ \t]*areas:.*)?$/) {
        l = ln[j]; sub(/^[ \t]*Left:[ \t]*/, "", l)
        w = l; a = ""; p = index(l, "|")
        if (p) { w = substr(l, 1, p - 1); a = substr(l, p + 1); sub(/^[ \t]*areas:[ \t]*/, "", a) }
        words = left_trim(w); areas = left_trim(a); state = "left"
      }
    }
    return (state == "left" && words != "") ? "left\t" words "\t" areas : ""
  }
  function answer_leads(c,   L, n, i, ln, m, j, said, last) {
    n = split(c, L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); if (L[i] ~ /^[ \t]*$/) continue
      m = split(L[i], ln, /\\n/); said = 0
      for (j = 1; j <= m; j++) if (ln[j] ~ /^[ \t>*_]*Builder answer:[ *_]* #[0-9]+ choice [0-9]/) said = 1
      last = said
    }
    return last
  }
  function ask_open(c,   L, n, i, k, a, q, ln, m, j, pos) {
    n = split(c, L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); if (L[i] ~ /^[ \t]*$/) continue
      k++
      m = split(L[i], ln, /\\n/)
      for (j = 1; j <= m; j++) {
        pos = k + j / 10000
        if (ln[j] ~ /Builder answer:[ *_]* #[0-9]+ choice [0-9]/) a = pos
        else if (ln[j] ~ /Recommended\.|<!-- sipnship-held-ask #[0-9]+ -->/) q = pos  # the ask about a held change is one by its mark (#6102)
        else if (ln[j] ~ /([Nn]othing (is|was) (being )?asked|[Ww]ithdr[ae]w|[Bb]ack to [Rr]eady|[Rr]eturned to [Rr]eady|left by mistake|(do|does|did) not stand|Read your answer|I read your answer|Read the answer)/) a = pos
      }
    }
    return (q > 0 && q > a)
  }
  function left_words(say,   f) { if (say !~ /^left\t/) return ""; split(say, f, "\t"); return f[2] }
  function left_title(title, say,   w, room) {
    if (say !~ /^left\t/) return title
    sub(/ \(left: .*$/, "", title)
    if (length(title) > 120) title = substr(title, 1, 117) "..."
    w = left_words(say); room = 240 - length(title) - 9
    if (length(w) > room) w = substr(w, 1, room - 3) "..."
    return title " (left: " w ")"
  }
  function left_areas_files(say, areas,   f, want, L, n, i, w, out) {
    if (say !~ /^left\t/) return ""
    split(say, f, "\t"); if (f[3] == "") return ""
    want = tolower(f[3]); gsub(/,/, " ", want); gsub(/  +/, " ", want); want = " " want " "
    n = split(areas, L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); if (L[i] ~ /^#/ || split(L[i], w) < 2) continue
      if (index(want, " " tolower(w[1]) " ")) out = out (out == "" ? "" : ",") w[2]
    }
    return out
  }
  # 1 when every part of W, the words of what is left, says a design call is what it needs (#6593). A part that starts
  # with building, or says nothing about design, is work an agent can do.
  function left_design_only(w,   s, P, n, i, p, seen) {
    s = tolower(w); gsub(/;|[.] |, (and|plus|then) | then /, "\n", s)
    n = split(s, P, "\n")
    for (i = 1; i <= n; i++) {
      p = P[i]; gsub(/^[ \t]+|[ \t.]+$/, "", p); if (p == "") continue
      if (p ~ /^(build|implement|add|wire|apply|fix|make|write|test|ship|finish)([^a-z]|$)/) return 0
      if (p !~ /(needs?|needing|requires?|waits? (for|on)|waiting (for|on)|blocked (by|on)|awaiting|pending) (a |an |the |its |their |one |two |some |more |further |new |another )*(design|mock)s?( (call|decision|choice|question|pass|round|board)s?)?($|[,):]| (first|before|for|of|on|about|from|to|in|#))/ &&
          p !~ /^((the|a|an|only|all|one|two|three|remaining|open) )*design (call|decision|choice|question|work)s?($|[^a-z])/ &&
          p !~ /^((the|a|an|only) )?design(ing)? (of|for|the|how|what|whether|a|an) / &&
          p !~ /design (call|decision|choice|question)s?( first| only)?$/) return 0
      seen = 1
    }
    return seen + 0
  }
  # 1 when every part of W, the words of what is left, says a person has to do it, so there is nothing for an agent to
  # build (#7298). A part that starts with a word for building or changing something is work an agent can do.
  function left_person_only(w,   s, P, n, i, p, seen) {
    s = tolower(w); gsub(/;|[.] |, (and|plus|then) | then /, "\n", s)
    n = split(s, P, "\n")
    for (i = 1; i <= n; i++) {
      p = P[i]; gsub(/^[ \t]+|[ \t.]+$/, "", p); if (p == "") continue
      if (p ~ /^(build|implement|add|wire|apply|fix|make|write|test|ship|finish|hold|say|show|ask|tell|put|keep|stop|teach|let|detect)([^a-z]|$)/) return 0
      if (p !~ /(needs?|needing|requires?|requiring|waits? (for|on)|waiting (for|on)) (a |the )?(real )?person($|[,):]| (at|to|with|in front) )/ &&
          p !~ /^((a|an|the) ([a-z]+ )?(step|run|check|recording) )?(that )?only (a|the) (person|owner|builder) can/) return 0
      seen = 1
    }
    return seen + 0
  }
  # Why nothing is started on TITLE whose newest note is SAY: nothing is left to build, or what is left is a person s to
  # do (the note s words, else the "(left: ...)" of the title). "" when an agent has something to build.
  function say_stop_why(title, say,   w) {
    w = left_words(say)
    if (left_nothing(w)) return "Its last note says nothing is left to build, so nothing is started; close it, or write a note saying what is left"
    if (w == "" && match(title, /\(left: .*\)$/)) w = substr(title, RSTART + 7, RLENGTH - 8)
    if (!left_person_only(w)) return ""
    if (length(w) > 160) w = substr(w, 1, 157) "..."
    return "What is left is a step only a person can take (" w "), so no agent is started on it; its steps are yours, as Instructions on it"
  }
  # 1 when a release note itself says that all that is left needs a design call (#6593).
  function note_design_only(t) {
    return tolower(t) ~ /(everything|all|each|what)[^.;]{0,30}(left|remain[a-z]*)[^.;]{0,30}(needs?|waits? (for|on)|is|are) (only )?(a |an |the )?design (call|decision|choice)/
  }
  # 1 when the newest note an agent left on releasing a round that built nothing says nothing is left to build, or that
  # closing the issue is all that remains, and no later "Left:" note names a piece still to build (#6704).
  function release_nothing(c,   L, n, i, k, ln, m, j, pos, np, lp, oth, t, w) {
    n = split(c, L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); if (L[i] ~ /^[ \t]*$/) continue
      k++; m = split(L[i], ln, /\\n/)
      for (j = 1; j <= m; j++) {
        pos = k + j / 10000
        if (ln[j] ~ /^[ \t]*Nothing was built here:/) {
          t = tolower(ln[j]); np = pos
          if (t ~ /(nothing|no part|no piece|no work)[^.;]{0,40}(left|remain[a-z]*)|only (a |the )?(question of |step of )?(clos(e|ing)|asking)[^.;]{0,40}(is |was )?(left|remain[a-z]*)|(left|remain[a-z]*)[^.;]{0,30}(is|was) (only |just )?(to |a question of )?(clos(e|ing)|asking)|(every|all)[^.;]{0,40}(is |are |was |were )?(built|landed|done)[^.;]{0,60}(clos(e|ing)|asking)/) last_np = np; else last_np = 0
        } else if (ln[j] ~ /^[ \t]*Left:[ \t]*[^ \t]/) {
          w = ln[j]; sub(/^[ \t]*Left:[ \t]*/, "", w); sub(/[ \t]*\|.*$/, "", w)
          if (!left_nothing(w)) lp = pos
        } else if (ln[j] !~ /^[ \t]*(Claim|Settled|Set back|<!--)/ && ln[j] !~ /^[ \t]*$/) oth = pos  # a word written after the note lifts it
      }
    }
    return (last_np > 0 && last_np > lp && last_np > oth)
  }
  function left_wait_ref(say,   s, r) {
    s = tolower(left_words(say))
    if (!match(s, /(after|behind|depends on|blocked by|waits on|waiting on|once|when) #[0-9]+|(waits|waiting) for #[0-9]+|(depends on|blocked by|waits on|waits for|waiting on|waiting for) issue #?[0-9]+|issue #?[0-9]+,? which this( issue| change| one)? (waits|is waiting) (for|on)/)) return ""
    r = substr(s, RSTART, RLENGTH); match(r, /[0-9]+/)
    return substr(r, RSTART, RLENGTH)
  }
  # Every issue a left line of any comment has said the remainder waits on, "N " each: a later note that does not
  # repeat the wait does not end it (#6502). A line that says a wait is over ends the ones it names, or every one
  # when it says "the wait is over" and names none. The plan drops those that have closed.
  function left_waits(c,   L, n, i, ln, m, j, t, over, named, r, on, order, k, out) {
    n = split(note_unfold(c), L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); m = split(L[i], ln, /\\n/)
      for (j = 1; j <= m; j++) {
        t = tolower(ln[j])
        over = (t ~ /wait( (on|for) (#|issue #?)?[0-9]+)? (is|has)( now)? (over|ended)/)
        if (over || t ~ /no longer (waits?|waiting|blocked)|(does|do) not( have to| need to)? wait (on|for)/) {
          named = 0
          while (match(t, /(#|issue #?)[0-9]+/)) {
            r = substr(t, RSTART, RLENGTH); t = substr(t, RSTART + RLENGTH); match(r, /[0-9]+/)
            delete on[substr(r, RSTART)]; named = 1
          }
          if (over && !named) for (r in on) delete on[r]
          continue
        }
        if (ln[j] !~ /^[ \t]*Left:/) continue
        r = left_wait_ref("left\t" ln[j] "\t")
        if (r != "") { if (!(r in on)) order[++k] = r; on[r] = 1 }
      }
    }
    for (i = 1; i <= k; i++) if (order[i] in on) { out = out order[i] " "; delete on[order[i]] }
    return out
  }
'

# left_comment_lines COMMENTS: COMMENTS as left_comments_say reads them, given back as plain lines, a status note's
# entries oldest first, for a reader that goes by the newest line (#5754).
left_comment_lines() {
  LC_SAID=$1 awk "$LEFT_AWK"'BEGIN { s = note_unfold(ENVIRON["LC_SAID"]); n = split(s, L, "\n"); for (i = 1; i <= n; i++) { m = split(L[i], ln, /\\n/); for (j = 1; j <= m; j++) print ln[j] } }'
}

# left_comments_say COMMENTS
# COMMENTS is one comment per line, oldest first, a line end inside a comment
# written as the two characters "\n" (gh's --jq does this). Prints
#   left<TAB>WORDS<TAB>AREAS   when the newest note is in the fixed form,
# and nothing otherwise: an issue is closed by the change that lands it, and what a
# change leaves undone is a new issue, so no issue is read as partly landed.
left_comments_say() {
  LC_SAID=$1 awk "$LEFT_AWK"'BEGIN { s = left_say(ENVIRON["LC_SAID"]); if (s != "") print s }'
}

# ask_open_in COMMENTS
# COMMENTS as left_comments_say reads them (one a line, oldest first, "\n" inside one). Prints "yes" when the newest ask
# on the issue (a comment with a "Recommended." choice) has no answer after it (a "Builder answer:" line, or a note that
# the issue went back to Ready or that the answer was read, as ask_answered reads them), else "no": an issue whose agent
# stopped with a question is the builder's turn, never offered to another agent (#5016).
ask_open_in() {
  LC_SAID=$1 awk "$LEFT_AWK"'BEGIN { print ask_open(ENVIRON["LC_SAID"]) ? "yes" : "no" }'
}

# left_is_nothing SAY: "yes" when a note says nothing is left to build (#5332), else "no".
left_is_nothing() {
  LN_SAY=$1 awk "$LEFT_AWK"'BEGIN { print left_nothing(left_words(ENVIRON["LN_SAY"])) ? "yes" : "no" }'
}

# left_title TITLE SAY
# The title a proposal line shows. A note says what is left, in its words; any
# other issue keeps its title.
left_title() {
  LT_TITLE=$1 LT_SAY=$2 awk "$LEFT_AWK"'BEGIN { print left_title(ENVIRON["LT_TITLE"], ENVIRON["LT_SAY"]) }'
}

# left_areas_files SAY AREAS_TEXT
# The first path of each area a note names (comma or space separated names),
# comma separated, from the areas file; nothing when the note names none or
# the file has no such area.
left_areas_files() {
  LA_SAY=$1 LA_AREAS=$2 awk "$LEFT_AWK"'BEGIN { s = left_areas_files(ENVIRON["LA_SAY"], ENVIRON["LA_AREAS"]); if (s != "") print s }'
}

# answer_leads COMMENTS
# COMMENTS is one comment a line, oldest first, a line end inside a comment
# written as "\n" (left_comments_say's own shape). "yes" when the newest
# comment is a "Builder answer:" line, the fixed form the service and the
# dashboard both write (specs/022-asks): the issue just left Needs you by an
# answer, with no question left open on it, so it leads the next round by
# itself, with no second press (#2079); "no" otherwise, including an issue
# no comment ever answered.
answer_leads() {
  LC_SAID=$1 awk "$LEFT_AWK"'BEGIN { print answer_leads(ENVIRON["LC_SAID"]) ? "yes" : "no" }'
}

# left_wait_ref SAY
# When a Left note's words name another issue the remaining part waits on
# ("waits on #N", "waiting on #N", "once #N is answered", "after #N",
# "depends on #N", "blocked by #N", "behind #N", "waits for issue N",
# "issue N, which this waits for"), the number; nothing
# otherwise. Read the same way hold-reasons-lib.sh reads a title or body's
# own "after #N", but from the newest comment's own words instead, since a
# note that sizes what is left can also say what that part waits on (#3290).
left_wait_ref() {
  LW_SAY=$1 awk "$LEFT_AWK"'BEGIN { s = left_wait_ref(ENVIRON["LW_SAY"]); if (s != "") print s }'
}

# left_release_nothing COMMENTS: "yes" when the newest release note says nothing is left to build, or that only closing
# the issue is, with no later "Left:" naming a piece (#6704); else "no". COMMENTS as left_comments_say reads them.
left_release_nothing() {
  LC_SAID=$1 awk "$LEFT_AWK"'BEGIN { print release_nothing(ENVIRON["LC_SAID"]) ? "yes" : "no" }'
}

#!/bin/sh
# Why a ready issue is held, and the stall line when all are (specs/023-drive-on-work, #2055). Text in, text out.

# WAIT_AWK: the forms a wait is written in, one reading for hold_reasons and board_body_facts. No apostrophe in it.
# wait_re names the number beside the wait; in slice_re a few words stand between, in the same clause ("waits on
# slice 4, #12"). "after" and "behind" keep the number right beside them, common words as they are (#5246).
WAIT_AWK='
  function wait_re() { return "(after|behind|depends on|blocked by|waits on|waiting on) #[0-9]+|(waits|waiting) for #[0-9]+|(depends on|blocked by|waits on|waits for|waiting on|waiting for) issue #?[0-9]+|issue #?[0-9]+,? which this( issue| change| one)? (waits|is waiting) (for|on)|(after|once|until) (the )?(change|fix|work|pull request) (for|in|of|from) #[0-9]+,? (is|has|goes|lands|merges|ships)" }
  function slice_re() { return "(depends on|blocked by|waits on|waiting on) [^.;:!?#]*#[0-9]+" }
'

# board_body_facts FACTS: board-now.sh's lines, an issue's body field whole with each line end one record-separator
# byte, made short without losing what the plan reads in it (#3024): the first 300 characters, cut at a word so no
# number is halved, then every wait written anywhere in the body, every design it names in running words and every
# read it says it waits for (#5755; NAMED_AWK, so held-running-lib.sh is sourced too), and each "Design: #N" line,
# its line end kept.
board_body_facts() {
  printf '%s\n' "$1" | awk -F'\t' -v OFS='\t' "$WAIT_AWK$NAMED_AWK"'
    # Each number of LIST ("N," each) once, written in the words its own reading knows it by.
    function restate(list, before, after,   a, n, i, seen) {
      n = split(list, a, ",")
      for (i = 1; i <= n; i++) if (a[i] != "" && !(a[i] in seen)) { seen[a[i]] = 1; more = more " . " before a[i] after }
    }
    function collect(re, most,   s, o) {
      s = tolower(flat); o = flat
      while (match(s, re)) {
        if (!most || RLENGTH <= most) more = more " . " substr(o, RSTART, RLENGTH)
        o = substr(o, RSTART + RLENGTH); s = substr(s, RSTART + RLENGTH)
      }
    }
    $1 == "issue" {
      lines = $6; gsub(/\036/, "\n", lines)
      n = split($6, L, "\036"); flat = L[1]
      for (i = 2; i <= n; i++) flat = flat " " L[i]
      head = flat; more = ""
      if (length(flat) > 300) {
        head = substr(flat, 1, 301); sub(/[^ ]*$/, "", head); sub(/ $/, "", head)
        collect(wait_re(), 0); collect(slice_re(), 60)
        restate(design_named(flat), "design #", ""); restate(read_waits(flat), "held until #", " is read")
        lw = land_waits(lines, ""); gsub(/L/, "", lw); restate(lw, "built after the design in #", " has landed")
      }
      for (i = 1; i <= n; i++)
        if (tolower(L[i]) ~ /^[ \t]*design: *#[0-9]+/ && match(L[i], /#[0-9]+/)) more = more "\036Design: " substr(L[i], RSTART, RLENGTH)
      $6 = head more
    }
    { print }'
}

# hold_reasons FACTS [HELDONLY]
# FACTS are board-now.sh's lines. A ready issue whose title or body says it
# comes after another open issue ("after #N", "behind #N", "depends on #N",
# "blocked by #N", "waits on #N", "waits for issue N", "issue N, which this
# waits for" (#5672), or "waits on slice 4, #N" with a few words between) is held back, naming what it waits on, in the builder's words. A chain (A after B after C) is followed to its first
# cause, so the hold names the one thing that frees the whole chain:
#   hold  NUMBER  TITLE  Waits on your answer on "TITLE" (after: N)
#                        when the cause waits on the owner
#   hold  NUMBER  TITLE  Waits on your read of "TITLE" (after: N)
#                        when the cause is in HELDONLY (issue numbers whose
#                        only pull request is held for the owner's read)
#   hold  NUMBER  TITLE  Waits for "TITLE" to land (after: N)
#                        when the cause is open with an agent at work
# An issue named that is not open (closed, or landed) holds nothing: the
# reason ended with it. Read afresh from the facts on every run; nothing kept.
# A title's own quotation marks and every other character pass through whole: the quotes this
# function wraps a title in are plain ASCII ("), never curly ones, because a curly mark written
# directly into this awk program's own source is a command-line argument when sh execs awk, and on
# this project's Windows runners that argument is re-encoded through a narrow code page before awk
# ever sees it, turning each multi-byte mark into the Unicode replacement character (#2397). A
# title's own characters, which arrive as piped data rather than as part of the awk program text,
# are never exec'd as an argument anywhere in this path and so are not at risk the same way.
hold_reasons() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v heldonly=" $(printf '%s' "${2:-}" | tr '\n' ' ') " "$WAIT_AWK"'
    # The first issue the text says it waits for that is still open: an earlier wait that has ended hides no later one (#6929).
    function refof(k,   s, t, r) {
      s = tolower(text[k]); t = s
      while (match(t, wait_re())) {
        r = substr(t, RSTART, RLENGTH); t = substr(t, RSTART + RLENGTH)
        match(r, /[0-9]+/); r = substr(r, RSTART, RLENGTH)
        if ((r in open) && r != num[k]) return r
      }
      while (match(s, slice_re())) {
        r = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
        if (RLENGTH <= 60) { sub(/.*#/, "", r); if ((r in open) && r != num[k]) return r }
      }
      return ""
    }
    $1 == "issue" { n++; num[n] = $2; title[n] = $3; labels[n] = "," $4 ","; text[n] = $3 " " $6; open[$2] = n }
    END {
      for (i = 1; i <= n; i++) {
        if (labels[i] !~ /,(state: ?)?ready,/) continue
        ref = refof(i)
        if (ref == "" || !(ref in open) || ref == num[i]) continue
        j = open[ref]; first = ref
        # Follow the chain while the cause itself waits behind another open issue and no owner answer or read stops it.
        for (d = 0; d < 10; d++) {
          if (labels[j] ~ /,(state: ?)?waiting-on-owner,/ || index(heldonly, " " num[j] " ")) break
          r2 = refof(j)
          if (r2 == "" || !(r2 in open) || open[r2] == i || r2 == num[j]) break
          j = open[r2]
        }
        if (labels[j] ~ /,(state: ?)?waiting-on-owner,/) why = "Waits on your answer on \"" title[j] "\""
        else if (index(heldonly, " " num[j] " ")) why = "Waits on your read of \"" title[j] "\""
        else why = "Waits for \"" title[j] "\" to land"
        printf "hold\t%s\t%s\t%s (after: %s)\n", num[i], title[i], why, first
      }
    }'
}

# stall_note ROUND [RUNNERS_ONLINE]
# ROUND is the plan's result after apply_units. When no unit is dispatched
# and every ready issue is held, the round says so as a stall and names the
# one or two owner actions that free the most issues:
#   stall: every ready issue is held; answering "T"
#   frees K issues, reading "U" frees J
# When no owner action frees any of them, the round says that instead, in plain words: how many
# issues are held and how many wait on what is left of them being written down (#2047), so a round
# that holds everything is never a quiet one. A RUNNERS_ONLINE of 0 says nothing here: no runner is
# a different cause, told elsewhere.
stall_note() {
  [ "${2:-}" != 0 ] || return 0
  printf '%s\n' "$1" | awk -F'\t' '
    /^dispatch / { go = 1 }
    /^hold / {
      h++
      if ($3 ~ /^(After: |Waits for ")/) {
        w = $3; sub(/ \(after: [0-9 ,#]+\)$/, "", w); sub(/ \[(shares: [^]]*|area: [^]]*|tooling)\]$/, "", w); sub(/^(After: |Waits for ")/, "", w); sub(/" to land.*$/, "", w); wc[w]++
        if (wc[w] > wtop) { wtop = wc[w]; wname = w }
      }
      if ($3 ~ /held for your read/) rd++  # an issue its held change carries waits on a read by the builder (#2267)
      if (match($3, /^Waits on your (answer|read) on "[^"]*"/)) {
        c = substr($3, RSTART, RLENGTH); verb = (c ~ /^Waits on your read/) ? "reading" : "answering"
        sub(/^Waits on your (answer|read) on /, "", c); key = verb " " c; cnt[key]++
        if (!(key in seen)) { seen[key] = 1; ord[++k] = key }
      }
    }
    END {
      if (go || h == 0) exit
      if (k == 0) {
        if (rd > 0) printf "stall: every ready issue is held (%d), and %d of them wait on your read of a held change", h, rd
        else printf "stall: every ready issue is held (%d), and nothing in it waits on you", h
        if (wtop * 2 > h) printf "; %d of them wait for \"%s\" to land, the reason most share", wtop, wname
        printf "\n"
        exit
      }
      for (a = 1; a <= k; a++) for (b = a + 1; b <= k; b++) if (cnt[ord[b]] > cnt[ord[a]]) { t = ord[a]; ord[a] = ord[b]; ord[b] = t }
      out = ""
      for (a = 1; a <= k && a <= 2; a++) out = out (a > 1 ? ", " : "") ord[a] " frees " cnt[ord[a]] " issue" (cnt[ord[a]] == 1 ? "" : "s")
      printf "stall: every ready issue is held; %s\n", out
    }'
}

# unplaced_holds UNITS GUESSES RUNNING TITLES
# GUESSES are the plan's "NUMBER<TAB>TITLE<TAB>FILES" lines; an issue whose
# FILES are empty has no area the plan can see. While a unit is running
# (RUNNING, running_units' lines) such an issue is not dispatched blind: its
# unit line becomes a hold that says its area is unknown and names the running
# unit. With nothing running every line passes as it came. TITLES are
# "NUMBER<TAB>TITLE" lines. HELD are held_pull_of_issues' lines.
# LIST, the areas file's text, when given: an issue whose files are all on no
# area of it (a test named without its folder, say) is held the same way, naming
# them, since the approval step would hold its dispatch on every look while the
# unit runs; the hold's words are the ones name_files_goals follows with an
# agent to name its files (#6529). Needs AREA_AWK (area-plan-lib.sh) for that.
# UNPLACED_OPEN (environment, spaced) are the issues with an open change not held: an issue that lists its files by
# their whole path (PLAN_LISTED) is compared with such a change by file (plan_change_holds), so a running unit that has
# one no longer holds it for an unknown area (#6784).
unplaced_holds() {
  if [ -z "$3" ]; then printf '%s\n' "$1"; return 0; fi
  up_off=""
  if [ -n "${6:-}" ] && [ -n "${AREA_AWK:-}" ]; then
    up_off=$(printf '%s\n' "$2" | tr -d '\r' | UP_LIST=$6 awk -F'\t' "$AREA_AWK"'
      $1 != "" && $3 != "" { s = $3; gsub(/(^|,)@tooling(,|$)/, ",", s); gsub(/,,+/, ",", s); sub(/^,/, "", s); sub(/,$/, "", s)
        if (s != "" && unit_areas(ENVIRON["UP_LIST"], s) == "") { gsub(/,/, " ", s); print $1 "\t" s } }')
  fi
  { printf '%s\n' "$2" | sed 's/^/G\t/'; printf '%s\n' "$up_off" | sed 's/^/O\t/'; printf '%s\n' "$3" | sed 's/^/R\t/'; printf '%s\n' "$4" | sed 's/^/T\t/'; printf '%s\n' "${5:-}" | sed 's/^/H\t/'; printf '%s\n' "$1" | sed 's/^/U\t/'; } | tr -d '\r' | awk -F'\t' '
    $1 == "G" && $2 != "" && $4 == "" { none[$2] = 1 }
    $1 == "O" && $2 != "" { none[$2] = 1; off[$2] = substr($3, 1, 120) }
    $1 == "H" && $2 != "" { hp[$2] = $3 }
    $1 == "R" && $2 != "" { nr++; rr[nr] = $2 }
    $1 == "T" && $2 != "" { tt[$2] = $3 }
    $1 == "U" && $2 != "" { u[++n] = $0 }
    function listed(x) { return index(" " ENVIRON["PLAN_LISTED"] " ", " " x " ") > 0 }
    function whole(x,   w, k, j) { if (!(x in off)) return 0; k = split(off[x], w, " "); for (j = 1; j <= k; j++) if (!index(w[j], "/")) return 0; return listed(x) }
    function open(r,   w, k, j) { k = split(r, w, /[ ,]+/); for (j = 1; j <= k; j++) if (w[j] != "" && index(" " ENVIRON["UNPLACED_OPEN"] " ", " " w[j] " ")) return 1; return 0 }
    # The first running unit that holds: for an issue compared by file, the first with no open change.
    function holder(byfile,   j) { for (j = 1; j <= nr; j++) if (!byfile || !open(rr[j])) return rr[j]; return "" }
    END {
      for (i = 1; i <= n; i++) {
        split(u[i], f, "\t"); all = (f[2] == "unit")
        m = split(f[3], ns, " ")
        if (all) for (k = 1; k <= m; k++) if (!(ns[k] in none)) all = 0
        byfile = 1
        for (k = 1; k <= m; k++) if ((ns[k] in hp) || !whole(ns[k])) byfile = 0
        runall = holder(byfile)
        if (!all || runall == "") { print substr(u[i], 3); continue }
        first = runall; sub(/[ ,].*/, "", first); gsub(/[ ,]+/, " ", runall)
        run = ((first in tt) && tt[first] != "") ? "\"" tt[first] "\"" : "#" first
        q = split(f[4], ts, " \\| ")
        for (k = 1; k <= m; k++) {
          if (ns[k] in hp) printf "hold\t%s\t%s\tIts pull request (#%s) is held for your read; no agent is started on it\n", ns[k], (q == m ? ts[k] : f[4]), hp[ns[k]]
          else if (ns[k] in off) printf "hold\t%s\t%s\tIts area is not known: no area holds the files it names (%s), and %s is running. The agent'"'"'s turn: name its files by their whole path on its first line to place it (after: %s)\n", ns[k], (q == m ? ts[k] : f[4]), off[ns[k]], run, runall
          else printf "hold\t%s\t%s\tIts area is not known: it names no file or area, and %s is running. The agent'"'"'s turn: name its files on its first line to place it (after: %s)\n", ns[k], (q == m ? ts[k] : f[4]), run, runall
        }
      }
    }'
}

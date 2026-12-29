#!/bin/sh
# A running round takes new units (#2122). One round still lands as one batch,
# but a proposed unit that conflicts with no unit running in it starts at once,
# as a unit of that round, whether it was asked for or not; one that shares an
# area with a running unit waits for that unit alone. Pure helpers, text in and
# text out; tests/run.sh covers each. Sourced by approval.sh.

# proposed_units COMMENTS
# The units of the latest proposed round published on the drive issue (its
# sipnship-proposal marker with status proposed), one
# "ISSUES<TAB>AREAS<TAB>LISTED" line each, ISSUES and AREAS comma separated,
# LISTED "yes" when the unit was published `listed: yes` (every one of its
# issues lists its own files, publish-round.sh, #2452). Nothing when there is
# none.
proposed_units() {
  printf '%s\n' "$1" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"proposed"' | tail -n 1 \
    | sed 's/.*sipnship-proposal {"status":"proposed",//; s/"held":.*//' | awk '
      {
        k = split($0, part, /\{"issues":/)
        for (p = 2; p <= k; p++) {
          u = part[p]
          if (!match(u, /^\[[0-9, ]*\]/)) continue
          is = substr(u, 2, RLENGTH - 2); gsub(/ /, "", is)
          ar = ""
          if (match(u, /"areas":\[[^]]*\]/)) { ar = substr(u, RSTART + 9, RLENGTH - 10); gsub(/"/, "", ar) }
          ld = (u ~ /"listed":true/) ? "yes" : ""
          if (is != "") print is "\t" ar "\t" ld
        }
      }'
}

# keep_running_units ROUND RUNNING
# ROUND is the round file's text (as round_areas printed it); RUNNING running_units'
# lines with the pull request as a third column ("ISSUES<TAB>AREAS<TAB>PR"). The
# round with a "unit:" line added for each running unit that none of its lines
# names, so a started round published while another runs holds both: one round,
# its running units kept beside the added ones.
keep_running_units() {
  printf '%s\n' "$1"
  printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v round="$(printf '%s\n' "$1" | tr -d '\r' | grep -E '^[ 	]*(unit|hold|apart):' | sed 's/^[^:]*://; s/|.*//' | tr -d ',#' | tr '\n' ' ')" '
    BEGIN { n = split(round, a, " "); for (i = 1; i <= n; i++) named[a[i]] = 1 }
    $1 != "" {
      k = split($1, t, ","); hit = 0; for (i = 1; i <= k; i++) if (t[i] in named) hit = 1
      if (hit) next
      iss = $1; gsub(/,/, " ", iss); ar = $2; gsub(/,/, ", ", ar)
      print "unit: " iss " | areas: " ar ($3 != "" ? " | pr: " $3 : "")
    }'
}

# join_dispatch GOALS RUNNING RUN_UNITS PROPOSED
# GOALS are the approved goals; RUNNING the issues of the running round (space
# separated); RUN_UNITS running_units' lines (the units still at work, with their
# areas); PROPOSED proposed_units' lines (ISSUES, AREAS and, since #2452,
# LISTED). A dispatch goal goes ahead, joining the
# running round, when its unit shares no area with any running unit and names no
# issue already running; a unit whose areas are unknown waits, since nothing shows
# it is free. A unit published `listed: yes` (every one of its issues lists its
# own files) never waits for sharing an area alone: its own file list is the
# literal truth the plan already checked, the same rule area_units and
# publish-round.sh's area check hold to (#2452). A goal that went First goes
# ahead as before. A running round with no unit anyone is at work in (RUN_UNITS
# empty) is waiting, not running: it shares no area with anything and holds
# nothing back, so a goal joins it in this same look whether or not the proposed
# round names its areas (#2723). Either way a goal naming an issue the round
# already took is never started a second time. Every other goal goes ahead.
# Prints the goals left, then one
# "held:" line when a dispatch waited. Without PROPOSED (no round on the tab to
# read areas from) every dispatch waits, as hold_dispatch says.
join_dispatch() {
  if [ -z "$2" ]; then
    # LOOSE (the fifth argument, #3823): issues In progress that no started round names, so no unit of theirs says its areas. A
    # guessed dispatch whose areas are unknown or span more than six areas shows nothing that it is free of them (a unit on nearly
    # every area meets whatever runs), so it waits, whether or not that tick's plan finished; a narrow one goes ahead as before,
    # and so does a unit published `listed: yes`, whose own file list is the truth the plan checked (#2452). The held line says
    # what releases it: that work ending, or its issues listing their files. A dispatch never waits on its own issues (Start now),
    # and the line names only the issues it waits on. The caller passes only loose work with evidence (approval.sh).
    if [ -n "${5:-}" ] && [ -n "$4" ]; then
      printf '%s\n' "$1" | awk -v loose="$5" -v prop="$4" '
        BEGIN { n = split(prop, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] == "") continue; split(a[i], f, "\t"); k = split(f[1], t, ","); for (j = 1; j <= k; j++) { pa[t[j]] = f[2]; pl[t[j]] = f[3] } }; nl = split(loose, lw, " ") }
        /^dispatch / {
          if (index($0, "	First: ")) { print; next }
          split(substr($0, 10), w, /[ \t]+/); first = w[1]
          split("", own); for (j = 1; w[j] ~ /^[0-9]+$/; j++) own[w[j]] = 1
          other = 0; for (j = 1; j <= nl; j++) if (lw[j] != "" && !(lw[j] in own)) other = 1
          if (other && pl[first] != "yes" && (!(first in pa) || pa[first] == "" || split(pa[first], q, ",") > 6)) {
            held++
            for (j = 1; j <= nl; j++) if (lw[j] != "" && !(lw[j] in own) && !(lw[j] in said)) { said[lw[j]] = 1; names = names (names == "" ? "#" : ", #") lw[j] }
            next
          }
        }
        NF > 0 { print }
        END { if (held) print "held: " held " dispatch goal(s) wait: their files are not known well enough to show they stay clear of work already in progress (" names "); they start once that work lands, or once their issues list their files (Touches: PATH PATH)" }'
      return 0
    fi
    printf '%s\n' "$1"; return 0
  fi
  if [ -z "$4" ]; then hold_dispatch "$1" "$2"; return 0; fi
  printf '%s\n' "$1" | awk -v r="$2" -v run="$3" -v prop="$4" '
    function share(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, ","); ny = split(b, y, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] == y[j]) return x[i]
      return ""
    }
    function hashed(s) { gsub(/,/, ", #", s); return "#" s }
    BEGIN {
      n = split(r, a, " ")
      for (i = 1; i <= n; i++) if (a[i] != "") inround[a[i]] = 1
      n = split(run, a, "\n")
      for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] == "") continue; split(a[i], f, "\t"); nr++; ri[nr] = f[1]; ra[nr] = f[2]; rk[nr] = f[3]; k = split(f[1], t, ","); for (j = 1; j <= k; j++) on[t[j]] = 1 }
      n = split(prop, a, "\n")
      for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] == "") continue; split(a[i], f, "\t"); k = split(f[1], t, ","); for (j = 1; j <= k; j++) { pa[t[j]] = f[2]; pl[t[j]] = f[3] } }
    }
    /^dispatch / {
      if (index($0, "	First: ")) { print; next }
      split(substr($0, 10), w, /[ \t]+/); first = w[1]
      # Nothing of the running round is being worked: it waits, so it conflicts with nothing and a goal joins it now (#2723).
      ok = (nr == 0) || ((first in pa) && pa[first] != "")
      for (j = 1; ok && w[j] ~ /^[0-9]+$/; j++) if ((w[j] in on) || (w[j] in inround)) ok = 0
      # A running unit with no area meets everything only when nothing else says where it is: one whose files are known ("files",
      # fit-lib.sh) holds a listed unit by file alone, in fit_dispatches (#6801). Each held unit says which pieces hold it.
      behind = ""
      for (q = 1; (first in pa) && pa[first] != "" && q <= nr; q++) {
        why = ""
        if (ra[q] == "") { if (rk[q] != "files") why = "its files are not known"; else if (pl[first] != "yes") why = "no area holds its files and this unit does not list all of its own" }
        else if (pl[first] != "yes" && share(pa[first], ra[q]) != "") why = "both are in the " share(pa[first], ra[q]) " area"
        if (why != "") behind = behind (behind == "" ? "" : "; and for ") hashed(ri[q]) ", since " why
      }
      if (behind != "") ok = 0
      if (ok) { print; next }
      # A unit with no known area is held for that reason, said apart, so the stall line says why (#3192).
      blind = 1
      for (j = 1; w[j] ~ /^[0-9]+$/; j++) if ((w[j] in on) || (w[j] in inround)) blind = 0
      if (blind && !((first in pa) && pa[first] != "")) noarea++
      else {
        held++; mine = ""
        for (j = 1; w[j] ~ /^[0-9]+$/; j++) mine = mine (mine == "" ? "#" : ", #") w[j]
        if (!blind) said[held] = "held: dispatch " mine " waits: it is already part of the running round"
        else if (behind != "") said[held] = "held: dispatch " mine " waits for " behind
      }
      next
    }
    NF > 0 { print }
    END {
      gsub(/ /, ", #", r)
      if (held) print "held: " held " dispatch goal(s) wait for the running round (#" r ") to land"
      for (i = 1; i <= held; i++) if (i in said) print said[i]
      if (noarea) print "held: " noarea " dispatch goal(s) name no known area, so nothing shows they are free of the running round (#" r "); name their areas in the plan to start them"
    }'
}

# bundle_idle_notes UNITS FREED
# UNITS are started_units' lines ("PR<TAB>ISSUES", ISSUES spaced); FREED the issues this
# same look found no agent on and set back to Ready (the `idle` stale lines, idle-lib.sh),
# spaced or one a line. A started bundle (a unit of two issues or more) that has no agent
# on it is not a unit the round keeps waiting for: its freed issues are Ready again and
# planned in this look (running_units counts only issues with evidence), so the round
# stops holding it. Prints one plain `stale:` line a bundle, saying which happened: all
# of it picked up, or some issues freed and the rest still at work (#2828). A unit of one
# issue has its own line already (stale_say), so it is not said twice.
bundle_idle_notes() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v freed="$(printf '%s\n' "$2" | tr -d '\r' | tr '\n' ' ')" '
    BEGIN { n = split(freed, a, " "); for (i = 1; i <= n; i++) if (a[i] != "") fr[a[i]] = 1 }
    {
      k = split($2, t, " "); if (k < 2) next
      nf = 0; nl = 0; fl = ""; ll = ""; all = ""
      for (i = 1; i <= k; i++) {
        all = all (i > 1 ? ", " : "") "#" t[i]
        if (t[i] in fr) { nf++; fl = fl (nf > 1 ? ", " : "") "#" t[i] } else { nl++; ll = ll (nl > 1 ? ", " : "") "#" t[i] }
      }
      if (nf == 0) next
      if (nl == 0) printf "stale: the bundle %s had no agent on it, so this look picked it up: %s back to Ready and planned with the rest, and the round does not wait for it.\n", all, (k == 2 ? "both are" : "all are")
      else printf "stale: in the bundle %s no agent was on %s, so %s back to Ready and planned; the round waits for %s alone.\n", all, fl, (nf == 1 ? "it is" : "they are"), ll
    }'
}

#!/bin/sh
# Pure helpers for wake-report.sh (#2957): which word started each round on
# the drive issue, and roughly how long it ran, read back out of the
# sipnship-started-by and sipnship-proposal markers publish-round.sh writes
# on every comment it posts (#2984). Nothing here runs git or gh; a date
# conversion is the same two forms round-state-lib.sh's started_at uses.

# wake_report_rows COMMENTS
# COMMENTS is "created_at<TAB>login<TAB>body" lines (plan-read-lib.sh's own
# shape for a comment, oldest first). Prints "EPOCH<TAB>ISO<TAB>WORD<TAB>
# STATUS" for every comment that carries a sipnship-started-by marker
# (every comment publish-round.sh posts does): WORD is one of the five
# words wake_started_by prints (wake-lib.sh); STATUS is "started" when the
# same comment's sipnship-proposal marker says the round's units were
# dispatched, "looked" when it only proposed a round (nothing started yet)
# or carried no proposal marker at all. EPOCH is empty when the comment's
# time cannot be read; the row is kept anyway, just unable to anchor a
# duration.
#
# A comment carrying the sipnship-wake-passed marker instead (wake-passed-lib.sh's
# wake_passed_comment, #3013) is a start a connected plugin wake heard and
# did not take: its row's STATUS is "passed", WORD the marker's "by", and a
# fifth field says why in the marker's own word (runner-wake-busy,
# check-failed, agent-not-started, other) and, after a space and "on ", the
# machine's name when the marker carries one. A marker that carries "more"
# (repeats that were never posted, #6763) gets that number as a sixth field.
wake_report_rows() {
  # One awk over every comment, no process per comment: a multi-day window of
  # over a thousand comments took minutes when each one forked grep, sed and
  # date several times (#6958). The ISO time becomes an epoch here by hand.
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    function epoch(iso,   p, y, m, d, yy, era, yoe, doy, doe, days) {
      if (iso !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/) return ""
      split(iso, p, /[-T:Z]/)
      y = p[1] + 0; m = p[2] + 0; d = p[3] + 0
      yy = y - (m <= 2 ? 1 : 0); era = int(yy / 400); yoe = yy - era * 400
      doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
      doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      days = era * 146097 + doe - 719468
      return days * 86400 + p[4] * 3600 + p[5] * 60 + p[6]
    }
    # the text from the last occurrence of NEEDLE on, or ""
    function lastfrom(body, needle,   i, rest, out) {
      out = ""; rest = body
      while ((i = index(rest, needle)) > 0) { out = substr(rest, i); rest = substr(rest, i + length(needle)) }
      return out
    }
    function jstr(m, key) {
      if (match(m, "\"" key "\":\"[^\"]*\"")) return substr(m, RSTART + length(key) + 4, RLENGTH - length(key) - 5)
      return ""
    }
    NF < 3 || $1 == "" { next }
    {
      iso = $1; body = $3
      for (k = 4; k <= NF; k++) body = body "\t" $k
      detail = ""; more = ""
      if (index(body, "sipnship-wake-passed {") > 0) {
        m = lastfrom(body, "sipnship-wake-passed {")
        sub(/\}.*/, "}", m)
        word = jstr(m, "by"); why = jstr(m, "why"); mach = jstr(m, "machine")
        if (match(m, /"more":[0-9]+/)) more = substr(m, RSTART + 7, RLENGTH - 7)
        status = "passed"; detail = (why != "" ? why : "other")
        if (mach != "") detail = detail " on " mach
        if (word == "") word = "wake"
      } else if (index(body, "sipnship-started-by") > 0) {
        t = lastfrom(body, "sipnship-started-by ")
        word = substr(t, length("sipnship-started-by ") + 1)
        if (index(word, " -->") > 0) word = substr(word, 1, index(word, " -->") - 1)
        status = "looked"
        if (index(body, "sipnship-proposal {\"status\":\"started\"") > 0) status = "started"
      } else if (body ~ /^Queue request: (start-round|start-now|start-next)/) {
        word = body; sub(/^Queue request: /, "", word); sub(/[ #:].*/, "", word); status = "press"
      } else if (body ~ /^Queue ahead: #/) {
        word = "queue"; status = "landing"
      } else next
      ep = epoch(iso)
      if (more != "") printf "%s\t%s\t%s\t%s\t%s\t%s\n", ep, iso, word, status, detail, more
      else if (detail != "") printf "%s\t%s\t%s\t%s\t%s\n", ep, iso, word, status, detail
      else printf "%s\t%s\t%s\t%s\n", ep, iso, word, status
    }'
}

# wake_report_lines ROWS SINCE_EPOCH NOW_EPOCH
# ROWS is wake_report_rows's lines, oldest first. A row older than
# SINCE_EPOCH is dropped (SINCE_EPOCH empty or 0 keeps every row); a row
# with no EPOCH is kept but never anchors a duration. NOW_EPOCH is "now",
# so the latest started round with no later round yet says how long it has
# been running instead of leaving its duration blank.
# Prints the whole report as plain text: one line per kept event, in order,
# a started one followed by roughly how long it ran (to the next started
# row, or "still running" against NOW_EPOCH, or that it cannot be told);
# a passed one followed by why and on which machine; then totals by word,
# started, looked and passed counted apart; then the count of starts a
# connected plugin wake heard and did not take, by reason (#3013), or that
# none is recorded in this window.
wake_report_lines() {
  printf '%s\n' "$1" | awk -F'\t' -v since="${2:-0}" -v now="${3:-0}" '
    function fmtdur(s,   h, m) {
      if (s == "") return "unknown"
      h = int(s / 3600); m = int((s % 3600) / 60)
      if (h > 0) return h "h " m "m"
      return m "m"
    }
    BEGIN { since = since + 0; now = now + 0; n = 0 }
    NF == 0 || $2 == "" { next }
    {
      if (since > 0 && $1 != "" && ($1 + 0) < since) next
      if ($4 == "press" || $4 == "landing") next
      n++; ep[n] = $1; iso[n] = $2; word[n] = $3; status[n] = $4; detail[n] = $5; more[n] = $6 + 0
    }
    function because(d,   w, rest) {
      w = d; rest = ""
      if (index(d, " on ")) { w = substr(d, 1, index(d, " on ") - 1); rest = "," substr(d, index(d, " on ")) }
      if (w == "runner-wake-busy") w = "the runner wake was already on it"
      else if (w == "check-failed") w = "the check could not run there"
      else if (w == "agent-not-started") w = "the coding agent could not be started there"
      else if (w == "nothing-started") w = "the look ended with no agent still working"
      else if (w == "held-back") w = "nothing had changed there, or the GitHub allowance was nearly used"
      else if (w == "signed-out") w = "the coding agent is signed out there"
      else if (w == "did-not-finish") w = "the look there did not finish"
      else w = "not taken there"
      return w rest
    }
    END {
      if (n == 0) { print "0 events: no comment in this window carries the sipnship-started-by or sipnship-wake-passed marker."; exit }
      print n " event(s) on record in this window:"
      passes = 0
      for (i = 1; i <= n; i++) {
        line = "  " iso[i] "  " status[i] "  by: " word[i]
        tot[word[i], status[i]] += 1 + more[i]
        words[word[i]] = 1
        if (status[i] == "passed") {
          passes += 1 + more[i]; r = because(detail[i]); sub(/, on .*/, "", r); if (!(r in why)) order[++nr] = r; why[r] += 1 + more[i]
          line = line "  (" because(detail[i]) (more[i] ? "; and " more[i] " more like it before this note" : "") ")"
        }
        if (status[i] == "started") {
          nxt = ""; nxtword = ""
          for (j = i + 1; j <= n; j++) { if (status[j] == "started") { nxt = ep[j]; nxtword = word[j]; break } }
          if (ep[i] != "" && nxt != "") line = line "  (ran " fmtdur(nxt - ep[i]) ", until " nxtword " started)"
          else if (ep[i] != "" && now > 0) line = line "  (still running, started " fmtdur(now - ep[i]) " ago)"
          else line = line "  (how long it ran cannot be told: a time here could not be read)"
        }
        print line
      }
      print "Totals (started / looked but nothing started / heard a press and did not take it):"
      plugin = 0; for (w in words) if (w == "wake" || w == "look") plugin = 1
      for (w in words) printf "  %s: %d started, %d looked, %d passed\n", w, tot[w, "started"] + 0, tot[w, "looked"] + 0, tot[w, "passed"] + 0
      if (passes == 0) {
        print "Plugin wake connected but did not take the start: none recorded in this window."
        if (!plugin) print "No plugin wake started a round, looked, or recorded a pass here: no computer was connected, or one was and left no record."
        exit
      }
      print "Plugin wake connected but did not take the start: " passes " time" (passes == 1 ? "" : "s") ", because:"
      for (k = 1; k <= nr; k++) printf "  %s: %d\n", order[k], why[order[k]]
    }'
}

# wake_report_counts ROWS SINCE_EPOCH
# One line: how many presses of Start this round or Start now, and how many
# landings the service announced (its "Queue ahead" line, the one record a
# landing leaves on the drive issue), in the same window as the report (#6958).
wake_report_counts() {
  printf '%s\n' "$1" | awk -F'\t' -v since="${2:-0}" '
    NF == 0 || $2 == "" { next }
    since + 0 > 0 && $1 != "" && ($1 + 0) < since + 0 { next }
    $4 == "press" { p++ }
    $4 == "landing" { l++ }
    END { printf "Presses and landings in this window: %d press%s of Start this round or Start now, %d landing%s announced by the service (a Queue ahead line).\n", p + 0, (p == 1 ? "" : "es"), l + 0, (l == 1 ? "" : "s") }'
}

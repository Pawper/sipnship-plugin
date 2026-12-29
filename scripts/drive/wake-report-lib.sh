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
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$(printf '\t')" read -r wr_iso wr_login wr_body; do
    [ -n "$wr_iso" ] || continue
    wr_detail=""; wr_more=""
    if printf '%s' "$wr_body" | grep -qF 'sipnship-wake-passed {'; then
      wr_m=$(printf '%s' "$wr_body" | grep -o 'sipnship-wake-passed {[^}]*}' | tail -n 1)
      wr_word=$(printf '%s' "$wr_m" | sed -n 's/.*"by":"\([^"]*\)".*/\1/p')
      wr_why=$(printf '%s' "$wr_m" | sed -n 's/.*"why":"\([^"]*\)".*/\1/p')
      wr_mach=$(printf '%s' "$wr_m" | sed -n 's/.*"machine":"\([^"]*\)".*/\1/p')
      wr_more=$(printf '%s' "$wr_m" | sed -n 's/.*"more":\([0-9][0-9]*\).*/\1/p')
      wr_status=passed; wr_detail=${wr_why:-other}
      [ -n "$wr_mach" ] && wr_detail="$wr_detail on $wr_mach"
      [ -n "$wr_word" ] || wr_word=wake
    else
      printf '%s' "$wr_body" | grep -qF 'sipnship-started-by' || continue
      wr_word=$(printf '%s' "$wr_body" | sed 's/.*sipnship-started-by //; s/ -->.*//')
      wr_status=looked
      printf '%s' "$wr_body" | grep -qF 'sipnship-proposal {"status":"started"' && wr_status=started
    fi
    wr_epoch=$(date -u -d "$wr_iso" +%s 2>/dev/null || date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$wr_iso" +%s 2>/dev/null || true)
    if [ -n "$wr_more" ]; then printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${wr_epoch:-}" "$wr_iso" "$wr_word" "$wr_status" "$wr_detail" "$wr_more"
    elif [ -n "$wr_detail" ]; then printf '%s\t%s\t%s\t%s\t%s\n' "${wr_epoch:-}" "$wr_iso" "$wr_word" "$wr_status" "$wr_detail"
    else printf '%s\t%s\t%s\t%s\n' "${wr_epoch:-}" "$wr_iso" "$wr_word" "$wr_status"; fi
  done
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

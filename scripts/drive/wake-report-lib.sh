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
wake_report_rows() {
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$(printf '\t')" read -r wr_iso wr_login wr_body; do
    [ -n "$wr_iso" ] || continue
    printf '%s' "$wr_body" | grep -qF 'sipnship-started-by' || continue
    wr_word=$(printf '%s' "$wr_body" | sed 's/.*sipnship-started-by //; s/ -->.*//')
    wr_status=looked
    printf '%s' "$wr_body" | grep -qF 'sipnship-proposal {"status":"started"' && wr_status=started
    wr_epoch=$(date -u -d "$wr_iso" +%s 2>/dev/null || date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$wr_iso" +%s 2>/dev/null || true)
    printf '%s\t%s\t%s\t%s\n' "${wr_epoch:-}" "$wr_iso" "$wr_word" "$wr_status"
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
# then totals by word, started and looked counted apart; then one line
# always saying the one count this report cannot yet build from these
# records (no case exists today of a plugin machine connected but not
# taking a start, #2957).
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
      n++; ep[n] = $1; iso[n] = $2; word[n] = $3; status[n] = $4
    }
    END {
      if (n == 0) { print "0 events: no comment in this window carries the sipnship-started-by marker."; exit }
      print n " event(s) carry the sipnship-started-by marker in this window:"
      for (i = 1; i <= n; i++) {
        line = "  " iso[i] "  " status[i] "  by: " word[i]
        tot[word[i], status[i]]++
        words[word[i]] = 1
        if (status[i] == "started") {
          nxt = ""; nxtword = ""
          for (j = i + 1; j <= n; j++) { if (status[j] == "started") { nxt = ep[j]; nxtword = word[j]; break } }
          if (ep[i] != "" && nxt != "") line = line "  (ran " fmtdur(nxt - ep[i]) ", until " nxtword " started)"
          else if (ep[i] != "" && now > 0) line = line "  (still running, started " fmtdur(now - ep[i]) " ago)"
          else line = line "  (how long it ran cannot be told: a time here could not be read)"
        }
        print line
      }
      print "Totals (started / looked but nothing started):"
      for (w in words) printf "  %s: %d started, %d looked\n", w, tot[w, "started"] + 0, tot[w, "looked"] + 0
      print "Plugin wake available but did not take the start: cannot be told from these records yet (nothing here records a connected machine that passed on a start)."
    }'
}

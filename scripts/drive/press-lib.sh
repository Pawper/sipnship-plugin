#!/bin/sh
# A press on Start approves the round the builder was shown when they pressed (specs/030-plugin-wake). Sourced by
# approval.sh. The look the press wakes may publish the round again before it reads the press; that newer round asks
# for no second approval, and it starts nothing the builder was not shown. Text in, text out.

# press_old AT: "yes" when the press made at AT (the comment's own UTC time) is more than PRESS_MINUTES (30) old, so it
# starts nothing; "no" otherwise, and when the time cannot be read.
press_old() {
  po_at=$(date -u -d "$1" +%s 2>/dev/null || date -j -u -f %Y-%m-%dT%H:%M:%SZ "$1" +%s 2>/dev/null) || po_at=
  case "$po_at" in ''|*[!0-9]*) echo no; return 0 ;; esac
  if [ $(( $(date -u +%s) - po_at )) -gt $(( ${PRESS_MINUTES:-30} * 60 )) ]; then echo yes; else echo no; fi
}

# press_filter APPROVED SHOWN: APPROVED's goal lines with every dispatch cut to the issues SHOWN (space separated, the
# round at the time of the press) names, then a "held:" line for what was left out: issues the newer round adds, and
# issues pressed for that the round no longer holds. Every other line is kept.
press_filter() {
  printf '%s\n' "$1" | tr -d '\r' | PF_SHOWN=$2 awk '
    BEGIN { n = split(ENVIRON["PF_SHOWN"], a, " "); for (i = 1; i <= n; i++) shown[a[i]] = 1 }
    !/^dispatch [0-9]/ { if (length($0)) print; next }
    {
      nums = substr($0, 10); rest = ""
      if (match(nums, /^[0-9]+:?( [0-9]+:?)*/)) { rest = substr(nums, RLENGTH + 1); nums = substr(nums, 1, RLENGTH) }
      colon = nums ~ /:$/; gsub(/:/, "", nums); k = split(nums, m, " "); keep = ""
      for (i = 1; i <= k; i++) {
        if (m[i] in shown) { keep = keep " " m[i]; there[m[i]] = 1 }
        else if (!(m[i] in new)) { new[m[i]] = 1; added = added (added == "" ? "#" : ", #") m[i] }
      }
      if (keep != "") print "dispatch" keep (colon ? ":" : "") rest
    }
    END {
      for (i = 1; i <= n; i++) if (!(a[i] in there)) gone = gone (gone == "" ? "#" : ", #") a[i]
      if (added != "") print "held: not started, because they were not in the round you pressed Start on (" added "); press Start again to start them"
      if (gone != "") print "held: left out of the round you pressed Start on (" gone "), which closed, were taken, are done or are no longer ready"
    }'
}

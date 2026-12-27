#!/bin/sh
# A round is over when every issue it took is settled (specs/023-drive-on-work, #2128). Settled is: closed, or handed
# on in a way that needs nothing more from this round (what is left filed as its own issue and the original closed,
# waiting on the owner with its question, or blocked with what it waits on named). An issue of a landed unit that is
# still open in Ready with no word of how it was handed on is unsettled, and the round is not over while one is.
# Pure helpers, text in and text out; settle-round.sh does the gh work and the tests cover each. Sourced by
# approval.sh and plan.sh after round-state-lib.sh.

# settle_candidates COMMENTS ALL_OPEN FACTS
# COMMENTS are the drive issue's comments (started_units' shape), ALL_OPEN every open pull request's number, one a
# line, FACTS "NUMBER<TAB>STATE<TAB>NOTED" a line for each open issue (STATE is its State label's word, NOTED "yes"
# when a "Settled:" note was written on it since the round started). Prints, one a line, the issues of the latest
# started round whose unit's pull request is no longer open (it landed or closed) and that are still open in Ready
# with no such note: the issues that round has not settled.
settle_candidates() {
  started_units "$1" | awk -F'\t' -v open="$2" -v facts="$3" '
    BEGIN {
      n = split(open, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); if (a[i] != "") op[a[i]] = 1 }
      n = split(facts, a, "\n")
      for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); split(a[i], f, "\t"); if (f[1] != "") { st[f[1]] = f[2]; nt[f[1]] = f[3] } }
    }
    $1 != "" && !($1 in op) {
      m = split($2, is, " ")
      for (i = 1; i <= m; i++) if ((is[i] in st) && st[is[i]] == "ready" && nt[is[i]] != "yes" && !(is[i] in seen)) { seen[is[i]] = 1; print is[i] }
    }'
}

# settling_say NUMBERS
# The Work tab's line for the round's last step: "settling 2 issues"; nothing when none is left.
settling_say() {
  ss_n=$(printf '%s\n' "$1" | tr -d '\r' | awk 'NF { c++ } END { print c + 0 }')
  case "$ss_n" in 0) return 0 ;; 1) echo "settling 1 issue" ;; *) echo "settling $ss_n issues" ;; esac
}

# settle_swap_dispatches APPROVED MOVED_FILE (#6295)
# The approved goals with each issue the settle step closed in this look replaced, in its dispatch, by the issue filed for what
# was left of it; one with nothing left is dropped and said in a "held:" line. A dispatch with no number left goes. Other goals
# pass as they are. MOVED_FILE holds "OLD<TAB>NEW" a line.
settle_swap_dispatches() {
  [ -s "${2:-/dev/null}" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | awk -F'\t' -v OFS='\t' -v mf="$2" '
    BEGIN { while ((getline l < mf) > 0) { sub(/\r$/, "", l); split(l, f, "\t"); if (f[1] != "") { mv[f[1]] = 1; to[f[1]] = f[2] } } }
    {
      if ($1 !~ /^dispatch /) { print; next }
      n = split(substr($1, 10), a, " "); keep = ""; hit = 0
      for (i = 1; i <= n; i++) {
        k = a[i]; sub(/:$/, "", k)
        if (!(k in mv)) { keep = keep " " a[i]; continue }
        hit = 1
        if (to[k] != "") keep = keep " " to[k]
        else print "held: issue #" k " is not started: it was closed in this look with nothing left to build"
      }
      if (!hit) { print; next }
      if (keep == "") next
      $1 = "dispatch" keep; print
    }'
}

# settle_swap_round_file ROUND_FILE MOVED_FILE (#6358)
# The round file a look hands to publishing, with each issue the settle step closed in this look replaced, on its "unit:" line,
# by the issue filed for what was left of it; a unit left with no issue goes. The published round then never names an issue the
# look closed, the same swap settle_swap_dispatches makes in the approved goals. MOVED_FILE holds "OLD<TAB>NEW" a line.
settle_swap_round_file() {
  [ -s "${2:-/dev/null}" ] && [ -f "$1" ] || return 0
  ssr_tmp="$1.swap.$$"
  awk -F'\t' -v mf="$2" '
    BEGIN { while ((getline l < mf) > 0) { sub(/\r$/, "", l); split(l, f, "\t"); if (f[1] != "") { mv[f[1]] = 1; to[f[1]] = f[2] } } }
    /^unit: / {
      line = $0; rest = ""; p = index(line, " | ")
      if (p) { rest = substr(line, p); line = substr(line, 1, p - 1) }
      n = split(substr(line, 7), a, " "); keep = ""; hit = 0
      for (i = 1; i <= n; i++) {
        if (!(a[i] in mv)) { keep = keep " " a[i]; continue }
        hit = 1; if (to[a[i]] != "") keep = keep " " to[a[i]]
      }
      if (!hit) { print; next }
      if (keep == "") next
      print "unit:" keep rest; next
    }
    { print }' "$1" > "$ssr_tmp" 2>/dev/null && mv -f "$ssr_tmp" "$1" || rm -f "$ssr_tmp"
}

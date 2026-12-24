#!/bin/sh
# What a started round has left behind, and which of its units nobody is on (#2513, #3740, #3789). Pure: text in, text out.
# Sourced by approval.sh. Split from wake-lib.sh, which had reached its size limit.

# dead_round_issues NOW STARTED_EPOCH BRANCHES UNITS [MINUTES [PULLS]]
# PULLS are the plan's pull lines ("NUMBER<TAB>HELD<TAB>CLOSES<TAB>REFS"): an open pull request that names one
# of a unit's issues is evidence too, so a change whose checks wait in line is never read as nothing left (#3740).
# A round counts a unit as running only while there is evidence of it
# (specs/025-drive-wake, "A round that left nothing"). UNITS is what
# started_units printed ("PR<TAB>ISSUES", one unit a line); BRANCHES is every
# branch name on the remote, one a line. Prints the issues, space separated,
# of the units that left nothing for MINUTES (default 20) after the round
# started: no pull request and no branch named for any of their issues
# ("issue-N" or "issue-N-..."). Those units are dead, and their issues go
# back to Ready first. Nothing while the round is young or has evidence.
dead_round_issues() {
  case "$2" in ''|*[!0-9]*) return 0 ;; esac
  [ $(( $1 - $2 )) -ge $(( ${5:-20} * 60 )) ] || return 0
  printf '%s\n' "$4" | tr -d '\r' | awk -F'\t' -v br="$3" -v pulls="${6:-}" '
    BEGIN {
      n = split(br, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); sub(/^(refs\/heads\/|origin\/)/, "", a[i]); if (a[i] != "") b[a[i]] = 1 }
      # An open pull request that names an issue is evidence of its unit, however long its checks wait in line (#3740).
      n = split(pulls, a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); k = split(f[3] "," f[4], c, ","); for (j = 1; j <= k; j++) if (c[j] != "") pr[c[j]] = 1 }
    }
    $1 == "" && $2 != "" {
      m = split($2, is, " "); live = 0
      for (i = 1; i <= m && !live; i++) { if (is[i] in pr) live = 1; else for (k in b) if (k == "issue-" is[i] || index(k, "issue-" is[i] "-") == 1) { live = 1; break } }
      if (!live) for (i = 1; i <= m; i++) out = out (out == "" ? "" : " ") is[i]
    }
    END { if (out != "") print out }'
}

# release_dead_units UNITS DEAD INPROG
# INPROG (one issue a line) without the issues of the units that left nothing, saying on stderr which they were.
# A unit whose issue holds a live claim is at work before its first push, so it is kept (#5624): the claims are read
# here (idle-lib.sh's idle_claimed, one REST call an issue) only for the DEAD issues.
release_dead_units() {
  rd_gone=$(dead_unclaimed "$1" "$2" "$(idle_claimed "$2")")
  [ -n "$rd_gone" ] || { printf '%s\n' "$3"; return 0; }
  echo "note: the running round's units left nothing in twenty minutes (#$(printf '%s' "$rd_gone" | sed 's/ /, #/g')); it no longer holds the next round" >&2
  printf '%s\n' "$3" | grep -vxF "$(printf '%s\n' $rd_gone)"
}

# round_pull_names ROUND_ISSUES PULLS
# The open pull requests (PULLS as above) that name an issue of the running round, as "#N, #M", for the
# "held:" line, so a dispatch held for a unit with an open change says which change (#3740). Nothing when none does.
round_pull_names() {
  printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v r="$1" '
    BEGIN { n = split(r, a, /[ \n]+/); for (i = 1; i <= n; i++) if (a[i] != "") on[a[i]] = 1 }
    $1 != "" { k = split($3 "," $4, c, ","); for (j = 1; j <= k; j++) if (c[j] in on) { out = out (out == "" ? "" : ", ") "#" $1; break } }
    END { if (out != "") print out }'
}

# unattended_round_issues NOW STARTED_EPOCH INPROG BRANCHES PULLS [GRACE]
# The issues of INPROG (one a line, In progress and in the running round) with no branch ("issue-N" or
# "issue-N-...") and no open pull request naming them, once the round has had GRACE seconds (default 300)
# to make one. Nobody is at work on these; the caller still asks whether a live claim holds one before it
# frees it. A round never waits on work nobody is on (#3789). Nothing while the round is young or its start is unknown.
unattended_round_issues() {
  case "$2" in ''|*[!0-9]*) return 0 ;; esac
  [ $(( $1 - $2 )) -ge ${6:-300} ] || return 0
  printf '%s\n' "$3" | tr -d '\r' | awk -v br="$4" -v pulls="$5" '
    BEGIN {
      n = split(br, a, "\n"); for (i = 1; i <= n; i++) { gsub(/\r/, "", a[i]); sub(/^(refs\/heads\/|origin\/)/, "", a[i]); if (a[i] != "") b[a[i]] = 1 }
      n = split(pulls, a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); k = split(f[3] "," f[4], c, ","); for (j = 1; j <= k; j++) if (c[j] != "") pr[c[j]] = 1 }
    }
    NF { live = ($1 in pr); for (k in b) if (k == "issue-" $1 || index(k, "issue-" $1 "-") == 1) live = 1; if (!live) print $1 }'
}

# dead_round_comment
# The one line left on an issue whose round left nothing, and said in the round's report.
dead_round_comment() {
  echo "Restarted: the round that took this made no branch, commit or pull request in twenty minutes, so nothing was lost. It is back in Ready and starts first in the next round."
}


# dead_unclaimed UNITS DEAD CLAIMED
# DEAD is dead_round_issues' output (spaced); CLAIMED the issues (spaced) that hold a live claim, read by the caller
# (idle_claimed). A unit that holds a live claim on any of its issues is at work before its first push, so none of its
# issues is dead (#5624). A claim that expired or whose run is over is not in CLAIMED, so that unit is freed as before.
dead_unclaimed() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v dead="$2" -v claimed="${3:-}" '
    BEGIN { n = split(claimed, a, /[ \n]+/); for (i = 1; i <= n; i++) if (a[i] != "") cl[a[i]] = 1
      n = split(dead, a, /[ \n]+/); for (i = 1; i <= n; i++) if (a[i] != "") d[a[i]] = 1 }
    $1 == "" && $2 != "" { m = split($2, is, " "); held = 0; for (i = 1; i <= m; i++) if (is[i] in cl) held = 1
      for (i = 1; i <= m; i++) if ((is[i] in d) && !held) out = out (out == "" ? "" : " ") is[i] }
    END { if (out != "") print out }'
}

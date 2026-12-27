#!/bin/sh
# How the plan reads the files an issue touches (specs/010-work, "The drive
# plans rounds by files"): the list its first line gives, or a guess from its
# text when it gives none. Pure, text in and text out; needs bundle-lib.sh
# (body_paths, changed_paths, mocks_files, spec_areas). tests/run.sh covers each.

# GUESS_AWK: mocks_files, listed_files and guess_files as awk functions (needs BUNDLE_AWK),
# used by the two functions below and by the plan (plan-ready-lib.sh, #3955).
# No apostrophe may appear in it.
GUESS_AWK='
  # A shell pattern as a regular expression: * any run, ? one character, [..] a class.
  function glob_re(g,   i, c, r, inc) {
    r = "^"
    for (i = 1; i <= length(g); i++) {
      c = substr(g, i, 1)
      if (inc) { if (c == "]") inc = 0; r = r c; continue }
      if (c == "*") r = r ".*"
      else if (c == "?") r = r "."
      else if (c == "[" && index(substr(g, i + 1), "]")) { inc = 1; r = r "["; if (substr(g, i + 1, 1) == "!") { r = r "^"; i++ } }
      else if (index(".+()|^$\\{}[]", c)) r = r "\\" c
      else r = r c
    }
    return r "$"
  }
  # The files of every mocks line a named path hits, added to OUT in order; returns the count.
  function mocks_files(P, n, mocks, OUT,   L, nl, l, w, m, i, j, hit, x, y, c) {
    nl = split(mocks, L, "\n"); c = 0
    for (l = 1; l <= nl; l++) {
      x = L[l]; gsub(/\r/, "", x)
      if (x == "" || x ~ /^#/) continue
      sub(/^[ \t]+/, "", x); m = split(x, w, /[ \t]+/)
      hit = 0
      for (i = 2; i <= m && !hit; i++) {
        y = w[i]; if (y == "" || y ~ /^@/) continue
        for (j = 1; j <= n; j++) {
          x = P[j]
          # A bare top-level folder (packages/web/, plugin/) is a whole package, not one screen: it matches nothing by itself (#2285).
          if (x !~ /^packages\/.*\/.*\/$/) { if (x ~ /^packages\/.*\/$/) continue; if (x !~ /^.*\/.*\/$/ && x ~ /\/$/) continue }
          if (x ~ glob_re(y)) hit = 1
          if (x ~ /\/$/ && index(y, x) == 1) hit = 1
        }
      }
      if (hit) for (i = 2; i <= m; i++) if (w[i] != "" && w[i] !~ /^@/) OUT[++c] = w[i]
    }
    return c
  }
  function listed_files(body,   s, p, w, n, i, t, S) {
    s = body; gsub(/\r/, "", s); p = index(s, "\n"); if (p) s = substr(s, 1, p - 1)
    sub(/^[ \t]+/, "", s)
    if (s !~ /^Touches:/) return ""
    s = substr(s, 9); gsub(/[`,;()<>"]/, " ", s)
    n = split(s, w, /[ \t]+/)
    for (i = 1; i <= n; i++) {
      t = w[i]; if (t == "") continue
      sub(/[.:!?]+$/, "", t); sub(/^\.\//, "", t)
      if (t !~ /\// && t !~ /\.[A-Za-z0-9]+$/ && !(t ~ /^[A-Za-z0-9_.]+-$/ && length(t) > 3)) break  # a bare name prefix (ending in a hyphen) is a path too (#6396)
      if (t ~ /^specs\/[0-9]+-[A-Za-z0-9_-]+$/) t = t "/"
      set_add(S, t)
    }
    return set_join(S, ",")
  }
  function speaks_of_tooling(body,   L, n, i) {
    n = split(tolower(body), L, "\n")
    for (i = 1; i <= n; i++) if (L[i] ~ /(^|[^a-z])(plugin|project-drive|publish-round|plan\.sh|drive(.s)? (plan|round|script|skill)s?|[a-z0-9_-]+\.ya?ml|(github )?workflows?|github actions|queue[- ]drain|merge[- ]queue|scheduled (deploy|drain|queue)|deploy (run|job)s?|ci (jobs?|checks?|scripts?)|checks? (job|step)s?|[a-z-]+-check\.sh|scripts\/ci|\.github)([^a-z]|$)/) return 1
    return 0
  }
  function guess_files(body, mocks, past,   l, P, Q, M, S, SP, n, c, m, i, j, k, L, np, f, s) {
    l = listed_files(body); if (l != "") return l
    n = body_paths(body, P); c = changed_paths(P, n, Q)
    # No path named, but plugin or CI work still shares one test suite: an issue that speaks of the plugin, the drive skill, a workflow, the queue drain or a check of the CI is guessed as plugin/, so it goes into the one bundle (#1879).
    if (c == 0) return speaks_of_tooling(body) ? "plugin/" : ""
    for (i = 1; i <= c; i++) { set_add(S, Q[i]); s = spec_of(Q[i]); if (s != "") SP[s] = 1 }
    m = mocks_files(Q, c, mocks, M); for (i = 1; i <= m; i++) set_add(S, M[i])
    np = split(past, L, "\n")
    for (s in SP) {
      set_add(S, s "/")
      for (j = 1; j <= np; j++) { k = split(L[j], f, "\t"); if (k > 1 && f[1] == s) set_add(S, f[2]) }
    }
    return set_join(S, ",")
  }
'

# mocks_files PATHS MOCKS
# MOCKS is the text of a project's scripts/ci/mocks.txt: NAME UI_PATH
# MOCK_PATH... per line. When a named path matches one of a line's paths
# (globs allowed), every path of that line is a file the issue touches.
mocks_files() {
  MF_NAMED=$1 MF_MOCKS=$2 awk "$BUNDLE_AWK$GUESS_AWK"'BEGIN { n = split(ENVIRON["MF_NAMED"], P, /[ \t\n]+/); c = mocks_files(P, n, ENVIRON["MF_MOCKS"], O); for (i = 1; i <= c; i++) print O[i] }'
}

# listed_files BODY
# The comma-separated, sorted, unique paths a body's first line lists when it
# reads "Touches: PATH PATH ...": the issue's own word on the files it
# changes. The list ends at the first word that is no path (one with no slash
# and no file extension). Nothing when the first line is not a Touches line.
listed_files() {
  LF_BODY=$1 awk "$BUNDLE_AWK$GUESS_AWK"'BEGIN { s = listed_files(ENVIRON["LF_BODY"]); if (s != "") print s }'
}

# guess_files BODY MOCKS PAST
# The comma-separated, sorted, unique files an issue is guessed to touch.
# An issue whose first line lists its files (listed_files) touches those and
# nothing more: no path its prose mentions, no spec its Spec line names, no
# spec history and no mock is added, so it is never held for a file it does
# not list (#2444). Only an issue with no list is guessed: the paths its body
# names, the files of any mocks line they hit, and the past files of any spec
# it names. PAST is past_spec_files' output. Prints nothing when the body
# names no path.
guess_files() {
  GF_BODY=$1 GF_MOCKS=$2 GF_PAST=$3 awk "$BUNDLE_AWK$GUESS_AWK"'BEGIN { s = guess_files(ENVIRON["GF_BODY"], ENVIRON["GF_MOCKS"], ENVIRON["GF_PAST"]); if (s != "") print s }'
}

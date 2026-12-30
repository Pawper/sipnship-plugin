#!/bin/sh
# A path no line of the areas list holds is an area of its own for one look,
# named by the path (specs/010-work, "Areas"), so nobody edits the list before
# the work can be placed (#6895). Only a path written whole (with a folder)
# that exists in the project counts: a bare file name, or a path that is not
# there, cannot be compared by file. tests/run.sh covers both functions.

# areas_own LIST NAMED: LIST (areas_read's lines), then one "PATH PATH" line for each such path in NAMED (any text of
# paths, apart by spaces, commas, quotes or lines). Run from the project's folder. An empty LIST stays empty.
areas_own() {
  [ -n "$1" ] || return 0
  printf '%s\n' "$1"
  printf '%s\n' "${2:-}" | AREA_LIST=$1 awk '
    BEGIN {
      n = split(ENVIRON["AREA_LIST"], L, "\n")
      for (l = 1; l <= n; l++) {
        s = L[l]; gsub(/\r/, "", s); if (s ~ /^[ \t]*#/) continue
        k = split(s, w, /[ \t]+/); j = 1; while (j <= k && w[j] == "") j++
        for (i = j + 1; i <= k; i++) { sub(/^\.\//, "", w[i]); if (w[i] != "") path[++np] = w[i] }
      }
    }
    {
      gsub(/["\[\]\\,\r\t]/, " "); m = split($0, t, / +/)
      for (x = 1; x <= m; x++) {
        v = t[x]; sub(/^\.\//, "", v)
        if (v !~ /\// || v ~ /^\// || (v in seen)) continue
        seen[v] = 1; held = 0
        for (i = 1; i <= np && !held; i++) held = (index(v, path[i]) == 1 || index(path[i], v) == 1)
        if (!held) print v
      }
    }' | while IFS= read -r ao_p; do [ ! -e "$ao_p" ] || printf '%s %s\n' "$ao_p" "$ao_p"; done
}

# areas_named TEXT: what TEXT names as areas, one list a line: the "areas" of each published round in it, and the
# areas: (or files:) field of each line of a round file.
areas_named() {
  printf '%s\n' "$1" | awk '
    { s = $0; while (match(s, /"areas":\[[^]]*\]/)) { print substr(s, RSTART + 9, RLENGTH - 10); s = substr(s, RSTART + RLENGTH) } }
    /^[ \t]*(unit|hold|apart):/ { n = split($0, f, /\|/); for (i = 2; i <= n; i++) if (f[i] ~ /^[ \t]*(areas|files):/) { v = f[i]; sub(/^[^:]*:/, "", v); print v } }'
}

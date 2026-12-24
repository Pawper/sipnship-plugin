#!/bin/sh
# Pure helper for checking a round (specs/010-work): text in, text out. It reads
# bundle-lib.sh's plan_units lines.

# units_disjoint UNITS
# "yes" when no two unit lines share a file (or a folder and a file in it).
units_disjoint() {
  printf '%s\n' "$1" | awk -F'\t' '
    function ov(a, b) { return a == b || (a ~ /\/$/ && index(b, a) == 1) || (b ~ /\/$/ && index(a, b) == 1) }
    $1 == "unit" { u++; c[u] = split($5, tmp, ","); for (i = 1; i <= c[u]; i++) f[u, i] = tmp[i] }
    END {
      for (a = 1; a <= u; a++) for (b = a + 1; b <= u; b++)
        for (i = 1; i <= c[a]; i++) for (j = 1; j <= c[b]; j++)
          if (f[a, i] != "" && ov(f[a, i], f[b, j])) { print "no"; exit }
      print "yes"
    }'
}

#!/bin/sh
# A project that keeps no list of areas (specs/010-work, "Areas"; #7066):
# publishing a round never asks for one. A unit's areas are then the files
# themselves, the ones its line names or else the ones its issues list on their
# Touches lines, and two units are kept apart by those. tests/run.sh covers it.

# keeps_areas FILE: whether FILE names at least one area.
keeps_areas() { [ -f "$1" ] && grep -qv '^[[:space:]]*\(#.*\)*$' "$1"; }

# no_list_areas VALUES: the comma separated VALUES of one line, tidied: no "./", no "none", nothing twice.
no_list_areas() {
  printf '%s\n' "$1" | tr -d '\r' | awk '{
    n = split($0, v, ","); out = ""
    for (i = 1; i <= n; i++) {
      x = v[i]; gsub(/^[ \t]+|[ \t]+$/, "", x); sub(/^\.\//, "", x)
      if (x == "" || tolower(x) == "none" || x == "@tooling" || (x in seen)) continue
      seen[x] = 1; out = out (out == "" ? "" : ", ") x
    }
    print out }'
}

# no_list_round ROUND: ROUND (the round file's text) with each unit, hold and apart line's areas: (or files:) field tidied.
# A unit line that names no path (no field, "none", or only a word) also gets the files its issues list: one REST read
# an issue, from fit-lib.sh's unit_files.
no_list_round() {
  printf '%s\n' "$1" | tr -d '\r' | while IFS= read -r nl_line; do
    case "$nl_line" in
      unit:*|hold:*|apart:*) ;;
      *) printf '%s\n' "$nl_line"; continue ;;
    esac
    nl_values=$(printf '%s\n' "$nl_line" | awk '{ n = split($0, f, "|"); for (i = 2; i <= n; i++) if (f[i] ~ /^[ \t]*(areas|files):/) { v = f[i]; sub(/^[^:]*:/, "", v); out = out "," v } print out }')
    case "$nl_line" in
      unit:*)
        case "$nl_values" in
          */*|*.*) ;;
          *) nl_nums=$(printf '%s' "${nl_line#unit:}" | sed 's/|.*//' | tr ',#' '  ')
             nl_values="$nl_values,$(unit_files "$nl_nums")" ;;
        esac ;;
    esac
    nl_rest=$(printf '%s\n' "$nl_line" | awk '{ n = split($0, f, "|"); out = f[1]; sub(/[ \t]+$/, "", out); for (i = 2; i <= n; i++) if (f[i] !~ /^[ \t]*(areas|files):/) { v = f[i]; gsub(/^[ \t]+|[ \t]+$/, "", v); out = out " | " v } print out }')
    printf '%s | areas: %s\n' "$nl_rest" "$(no_list_areas "$nl_values")"
  done
}

# no_list_shared ADD_ONLY: stdin's areas less the paths ADD_ONLY names (spaced; a folder ends in /), which changes
# only add to, so two units may both name one.
no_list_shared() {
  NL_ADD=$1 awk -F'\t' -v OFS='\t' '
    function added(x,   i) { for (i = 1; i <= na; i++) if (x == a[i] || (a[i] ~ /\/$/ && index(x, a[i]) == 1)) return 1; return 0 }
    function less(s,   n, v, i, out) { n = split(s, v, /, */); out = ""; for (i = 1; i <= n; i++) if (v[i] != "" && !added(v[i])) out = out (out == "" ? "" : ", ") v[i]; return out }
    BEGIN { na = split(ENVIRON["NL_ADD"], a, /[ \t\n]+/) }
    /^(unit|hold|apart):/ {
      n = split($0, f, /\|/); out = f[1]; sub(/[ \t]+$/, "", out)
      for (i = 2; i <= n; i++) {
        s = f[i]; gsub(/^[ \t]+|[ \t]+$/, "", s)
        if (s ~ /^listed:/) continue
        if (s ~ /^areas:/) s = "areas: " less(substr(s, 8))
        out = out " | " s
      }
      print out; next
    }
    NF > 1 { $2 = less($2) }
    { print }'
}

# round_in_areas FILE AREAS_FILE DIR: sets round to FILE's lines with their areas, from the list the caller read; where the
# project keeps none (only of its own list, never of one named with --areas), sets nolist to yes and empties list.
round_in_areas() {
  nolist=no
  if [ "$2" = .claude/areas.txt ] && ! keeps_areas "$2"; then
    nolist=yes; list=""; . "$3/bundle-lib.sh"; . "$3/guess-lib.sh"; . "$3/fit-lib.sh"
    round=$(no_list_round "$(cat "$1")")
  else
    round=$(round_areas "$list" "$(cat "$1")" "$2")
  fi
}

# checked_round: sets checked to the round as publishing checks it, and narrows running the same way: with no list, the
# paths changes only add to keep no two units apart.
checked_round() {
  checked=$round
  [ "$nolist" = yes ] || return 0
  cr_add=""; [ ! -f .claude/add-only.txt ] || cr_add=$(sed 's/#.*//' .claude/add-only.txt | tr -d '\r' | tr '\n' ' ')
  checked=$(printf '%s\n' "$round" | no_list_shared "$cr_add"); running=$(printf '%s\n' "$running" | no_list_shared "$cr_add")
}

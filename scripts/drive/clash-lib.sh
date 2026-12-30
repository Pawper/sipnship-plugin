#!/bin/sh
# Whether a unit's work meets a change that has not landed (specs/010-work, "The drive", #5393), asked by the plan and
# by the approval in the same words (fit-lib.sh). Pure: text in, text out. Needs area-plan-lib.sh.

# change_clash LIST ADDONLY CHANGES UNITS
# LIST is the areas file's text, ADDONLY the paths changes only add to, CHANGES
# change_files' lines, UNITS "NUMS<TAB>AREAS<TAB>FILES[<TAB>LISTED]" lines
# (AREAS read from FILES when empty; LISTED "yes" when every issue of the unit
# names its files on its "Touches:" line). One "NUMS<TAB>PR<TAB>ISSUES<TAB>WHY"
# line for each unit that shares a file (a folder counts for what lies under it)
# with a change; a unit holding one of a change's own issues is that change's
# unit. An area counts only where files cannot say (#6728): a unit that does not
# name its files, a change whose files were not read, or a unit naming a whole
# package folder among them, which the file comparison leaves out.
change_clash() {
  [ -n "$3" ] && [ -n "$4" ] || return 0
  { printf '%s\n' "$3" | sed 's/^/C\t/'; printf '%s\n' "$4" | sed 's/^/U\t/'; } | tr -d '\r' \
    | CL_LIST=$1 CL_ADD=$2 awk -F'\t' "$AREA_AWK"'
    function clean(p) { sub(/^\.\//, "", p); sub(/\/$/, "", p); return p }
    function skip(p) { return p == "" || p ~ /^packages\/[^\/]+(\/(src|test|tests))?$/ || (p in add) }
    function sharefile(a, b,   x, y, i, j, nx, ny, p, q) {
      nx = split(a, x, ","); ny = split(b, y, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) {
        p = clean(x[i]); q = clean(y[j])
        if (skip(p) || skip(q)) continue
        if (p == q || index(p, q "/") == 1 || index(q, p "/") == 1) return (length(p) >= length(q) ? p : q)
      }
      return ""
    }
    function broad(files,   x, i, n) { n = split(files, x, ","); for (i = 1; i <= n; i++) if (clean(x[i]) ~ /^packages\/[^\/]+(\/(src|test|tests))?$/) return 1; return 0 }
    function meet(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, /, */); ny = split(b, y, /, */)
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] != "none" && x[i] == y[j]) return x[i]
      return ""
    }
    BEGIN { n = split(ENVIRON["CL_ADD"], a, /[ \t\r\n]+/); for (i = 1; i <= n; i++) if (a[i] != "") add[clean(a[i])] = 1 }
    $1 == "C" && $2 != "" { nc++; pr[nc] = $2; is[nc] = $3; ar[nc] = $4; fl[nc] = $5 }
    $1 == "U" && $2 != "" {
      areas = $3; if (areas == "") areas = unit_areas(ENVIRON["CL_LIST"], broad_free($4))
      m = split($2, ns, " ")
      byfile = ($5 == "yes" && $4 != "" && !broad($4))
      for (c = 1; c <= nc; c++) {
        own = 0; for (i = 1; i <= m; i++) if (index(" " is[c] " ", " " ns[i] " ")) own = 1
        if (own) continue
        why = ""
        if ((s = sharefile($4, fl[c])) != "") why = "shares " s
        else if (!(byfile && fl[c] != "") && (s = meet(areas, ar[c])) != "") why = "area " s
        if (why != "") { print $2 "\t" pr[c] "\t" is[c] "\t" why; break }
      }
    }'
}

# plan_change_holds LIST ADDONLY CHANGES UNITS
# UNITS are plan_units lines; PLAN_LISTED (environment, spaced) the issues that
# name their files. A "unit" line that clashes with a change becomes a
# "hold" line for each of its issues, naming the change; other lines pass.
plan_change_holds() {
  pc_clash=$(change_clash "$1" "$2" "$3" "$(printf '%s\n' "$4" | awk -F'\t' '$1 == "unit" {
    n = split($2, t, " "); l = (n > 0) ? "yes" : "no"; for (i = 1; i <= n; i++) if (index(" " ENVIRON["PLAN_LISTED"] " ", " " t[i] " ") == 0) l = "no"
    print $2 "\t\t" $5 "\t" l }')")
  if [ -z "$pc_clash" ]; then printf '%s\n' "$4"; return 0; fi
  printf '%s\n' "$4" | PC_CLASH=$pc_clash awk -F'\t' '
    BEGIN { n = split(ENVIRON["PC_CLASH"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); pr[f[1]] = f[2]; is[f[1]] = f[3]; why[f[1]] = f[4] } }
    $1 == "unit" && ($2 in pr) {
      m = split($2, ns, " "); q = split($3, ts, " \\| ")
      for (k = 1; k <= m; k++) printf "hold\t%s\t%s\tAfter: a change that has not landed yet [pull request #%s, %s] (after: %s)\n", ns[k], (q == m ? ts[k] : $3), pr[$2], why[$2], is[$2]
      next
    }
    { print }'
}

# widest_hold ROUND TITLES INPROG [NARROWED] (#6784): the in-progress issue the most others wait behind by area (a
# hold naming an area, or an area not known), and how many, so what a wide line costs is seen. ROUND is the plan's
# lines, TITLES "NUMBER<TAB>TITLE", INPROG issue numbers, NARROWED wide_running's lines: for those the files of the
# open pull request have taken over, and that is said, whether or not anything still waits. One line, or nothing.
widest_hold() {
  { printf '%s\n' "$2" | sed 's/^/T\t/'; printf '%s\n' "${4:-}" | sed 's/^/N\t/'; printf '%s\n' "$1" | sed 's/^/R\t/'; } | tr -d '\r' \
    | WH_IN="$(printf '%s' "$3" | tr '\n' ' ')" awk -F'\t' '
    BEGIN { n = split(ENVIRON["WH_IN"], a, /[ \t]+/); for (i = 1; i <= n; i++) if (a[i] != "") live[a[i]] = 1 }
    function name(k) { return ((k in tt) && tt[k] != "") ? "\"" tt[k] "\" (#" k ")" : "#" k }
    $1 == "T" && $2 != "" { tt[$2] = $3; next }
    $1 == "N" && $2 != "" { if ($4 == "folder") next; m = split($2, x, ","); for (i = 1; i <= m; i++) narrowed[x[i]] = 1; next }
    $1 == "R" && $2 ~ /^hold [0-9]+$/ {
      why = $4
      if (why !~ /\[(pull request #[0-9-]+, )?area[ :]/ && why !~ /^Its area is not known/) next
      if (!match(why, /\(after: [0-9]+/)) next
      by = substr(why, RSTART + 8, RLENGTH - 8)
      if ((by in live) && !((by, $2) in seen)) { seen[by, $2] = 1; c[by]++ }
    }
    END {
      top = ""; for (k in c) if (top == "" || c[k] > c[top] || (c[k] == c[top] && k + 0 < top + 0)) top = k
      if (top == "") {
        for (k in narrowed) if ((k in live) && (top == "" || k + 0 < top + 0)) top = k
        if (top != "") printf "%s is compared by the files of its open pull request now\n", name(top)
        exit
      }
      printf "%s holds the most others by area: %d%s\n", name(top), c[top], ((top in narrowed) ? "; it is compared by the files of its open pull request now" : "")
    }'
}

# holds_said UNITS: how many issues wait for other work, by what they share with it, so a small round explains itself
# (#6728): "held for other work: 2 by a shared file, 5 by area". Nothing when none is held for either.
holds_said() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "hold" { if ($4 ~ /\[(pull request #[0-9-]+, )?shares[ :]/) f++; else if ($4 ~ /\[(pull request #[0-9-]+, )?area[ :]/) a++ }
    END { if (f + a) printf "held for other work: %d by a shared file, %d by area\n", f, a }'
}

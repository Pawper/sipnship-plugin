#!/bin/sh
# What holds other work back (specs/010-work, "The drive", #6967): a change that edits code and an agent that is building,
# never a design held for the builder's read, and never a whole folder named on an issue's first line. Sourced by plan.sh.
# Needs area-plan-lib.sh (AREA_AWK), held-running-lib.sh, fit-lib.sh (change_file_line). Only holding_rows calls gh.

# held_only_building PULL_LINKS PULL_PARTS STARTED
# The issues (one a line) whose only open change is held for the builder's read: held_only_issues over the changes that
# close them and over those that say "Part of" them, as a design change does. An issue named by "Part of" alone is left
# out while a unit of the running round has no change open for it yet (STARTED, started_units' lines): an agent is
# building it.
held_only_building() {
  hb_closed=" $(held_only_issues "$1" | tr '\n' ' ') "
  hb_at=" $(printf '%s\n' "$3" | awk -F'\t' '$1 == "" { printf "%s ", $2 }') "
  held_only_issues "$1
$2" | while IFS= read -r hb_n; do
    case "$hb_closed" in *" $hb_n "*) echo "$hb_n"; continue ;; esac
    case "$hb_at" in *" $hb_n "*) ;; *) echo "$hb_n" ;; esac
  done
}

# holding_rows RUNNING LISTED PULLS
# RUNNING are the plan's "TITLE<TAB>FILES<TAB>NUMBER" lines of the issues at work, LISTED the issues whose first line
# lists their files, PULLS the pull lines ("NUMBER<TAB>held<TAB>ISSUES"). A listed row naming a whole folder keeps the
# files it names and gains the files of its open changes that are not held; the folder itself holds nothing.
holding_rows() {
  printf '%s\n' "$1" | while IFS= read -r hr_line; do
    [ -n "$hr_line" ] || continue
    hr_n=$(printf '%s' "$hr_line" | cut -f3); hr_files=$(printf '%s' "$hr_line" | cut -f2)
    case " $2 " in *" $hr_n "*) ;; *) printf '%s\n' "$hr_line"; continue ;; esac
    hr_named=$(named_files "$hr_files")
    [ "$hr_named" != "$hr_files" ] || { printf '%s\n' "$hr_line"; continue; }
    for hr_pr in $(printf '%s\n' "$3" | awk -F'\t' -v n="$hr_n" '$2 != "yes" && index("," $3 ",", "," n ",") { print $1 }' | sort -u); do
      hr_more=$(change_file_line "$hr_pr" | cut -f2)
      [ -z "$hr_more" ] || hr_named="${hr_named:+$hr_named,}$hr_more"
    done
    printf '%s\t%s\t%s\n' "$(printf '%s' "$hr_line" | cut -f1)" "$hr_named" "$hr_n"
  done
}

# named_files FILES: the comma-separated FILES without the whole folders among them.
named_files() {
  NF_FILES=$1 awk "$AREA_AWK"'BEGIN { s = named_only(ENVIRON["NF_FILES"]); if (s != "") print s }'
}

# folder_note GUESSES RUNNING LISTED TITLES
# GUESSES are the plan's "NUMBER<TAB>TITLE<TAB>FILES" lines of the ready issues, RUNNING its rows of the issues at work,
# TITLES "NUMBER<TAB>TITLE". The issue naming a whole folder that would hold back the most others (their files lie under
# it and they share no file it names), as one line for the round's note; nothing when none would hold any.
folder_note() {
  { printf '%s\n' "$4" | sed 's/^/T\t/'; printf '%s\n' "$1" | sed 's/^/G\t/'; printf '%s\n' "$2" | sed 's/^/R\t/'; } | tr -d '\r' \
    | FN_LISTED=" $3 " awk -F'\t' "$AREA_AWK"'
    function listed(n) { return index(ENVIRON["FN_LISTED"], " " n " ") > 0 }
    function under(folders, files,   x, y, i, j, nx, ny, p) {
      nx = split(folders, x, ","); ny = split(files, y, ",")
      for (i = 1; i <= nx; i++) { p = x[i]; if (p == "" || !whole_folder(p)) continue; sub(/\/$/, "", p)
        for (j = 1; j <= ny; j++) if (y[j] == p || index(y[j], p "/") == 1) return 1 }
      return 0
    }
    function samefile(a, b,   x, y, i, j, nx, ny) {
      nx = split(named_only(a), x, ","); ny = split(b, y, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] == y[j]) return 1
      return 0
    }
    $1 == "T" && $2 != "" { tt[$2] = $3 }
    $1 == "G" && $2 != "" { n++; num[n] = $2; fl[n] = $4; tt[$2] = $3; all[$2] = $4 }
    $1 == "R" && $4 != "" { all[$4] = $3 }
    END {
      top = ""; most = 0
      for (w in all) {
        if (!listed(w)) continue
        c = 0
        for (i = 1; i <= n; i++) if (num[i] != w && under(all[w], fl[i]) && !samefile(all[w], fl[i])) c++
        if (c > most || (c == most && c > 0 && w + 0 < top + 0)) { top = w; most = c }
      }
      if (most == 0) exit
      t = tt[top]; if (length(t) > 60) t = substr(t, 1, 57) "..."
      printf "%s(#%s) names a whole folder, so it would hold back %d other%s; name the files\n", (t == "" ? "" : "\"" t "\" "), top, most, (most == 1 ? "" : "s")
    }'
}

# many_held ROUND TITLES: the issue more than PLAN_FEW (3) others of the round wait for, and how many; else nothing.
many_held() {
  { printf '%s\n' "$2" | sed 's/^/T\t/'; printf '%s\n' "$1" | sed 's/^/R\t/'; } | tr -d '\r' \
    | awk -F'\t' -v few="${PLAN_FEW:-3}" '
    $1 == "T" && $2 != "" { tt[$2] = $3; next }
    $1 == "R" && $2 ~ /^hold [0-9]+$/ && match($4, /\(after: #?[0-9]+/) {
      by = substr($4, RSTART, RLENGTH); gsub(/[^0-9]/, "", by)
      if (!((by, $2) in seen)) { seen[by, $2] = 1; c[by]++ }
    }
    END {
      top = ""; for (k in c) if (top == "" || c[k] > c[top] || (c[k] == c[top] && k + 0 < top + 0)) top = k
      if (top == "" || c[top] <= few) exit
      t = tt[top]; if (length(t) > 60) t = substr(t, 1, 57) "..."
      printf "%s(#%s) is holding back %d issues\n", (t == "" ? "" : "\"" t "\" "), top, c[top]
    }'
}

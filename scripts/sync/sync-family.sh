# Shipped files come in families: some only work together, and one of them
# kept beside a newer generation of the others is broken. A project whose
# builder had changed the merge queue kept that one script while the sync
# refreshed its helpers; the kept script then exited without a word, and
# the only reason anyone knew was that an agent ran it by hand afterwards.
#
# So: when the builder has changed one file of a family, the whole family
# is kept at the builder's generation, the report says so, and the rest of
# the sync goes on as usual. What was kept is then proved by running its
# own smoke check, before anything is committed, and the report says what
# the builder's copy lacks against the plugin's and the one way to take the
# plugin's copy with their change carried over.
#
# Sourced by sync-templates.sh after sync-lib.sh and known-lib.sh, whose
# filled_text and known_match family_take uses.

# family_table
# The families, "NAME<TAB>MEMBERS". A member that ends in "/" stands for
# every shipped file under that folder. Listed here and nowhere else: a
# family is the plugin's knowledge about its own files, not a project's.
#   queue   the merge queue, its step libraries and its pure rules: the
#           queue loads its helpers from its own folder, and the folder's
#           shape changed between releases.
#   design  the generator and the libraries it loads.
#   status  the status page builder, its check and their shared library.
#   quickchecks  the push guard's quick checks and the time handling it loads beside itself: one kept without the other dies before it decides.
family_table() {
  cat <<'FT_EOF'
queue	scripts/ci/merge-queue.sh scripts/ci/batch-lib.sh scripts/ci/queue/ scripts/ci/run-lib.sh scripts/ci/rules-lib.sh
design	scripts/design/design-lib.sh scripts/design/generate.mjs scripts/design/copy-extract.mjs
status	status/build.sh status/check.sh status/lib.sh
quickchecks	scripts/ci/checks-local.sh scripts/ci/checks-local-lib.sh
FT_EOF
}

# family_smokes
# The smoke check each family's main file answers, "PATH<TAB>COMMAND":
# a read-only command the script already has, which prints one line and
# ends. Only a command that changes nothing belongs here.
family_smokes() {
  cat <<'FS_EOF'
scripts/ci/merge-queue.sh	sh scripts/ci/merge-queue.sh --status
scripts/design/generate.mjs	node scripts/design/generate.mjs --check
status/check.sh	sh status/check.sh
FS_EOF
}

# family_lookup TABLE KEY
# The tab-separated value KEY has in TABLE, or nothing. The shell's own
# lookup, not a process.
family_lookup() {
  # The padded text is what both the test and the strip read, or a key on
  # the table's first line would never be found: there is no newline
  # before it inside the text itself.
  fl_t="
$1
"
  case "$fl_t" in
    *"
$2	"*)
      fl_r=${fl_t#*"
$2	"}
      printf '%s\n' "${fl_r%%"
"*}" ;;
  esac
  return 0
}

# family_smoke PATH
# The smoke command for PATH, or nothing.
family_smoke() { family_lookup "$(family_smokes)" "$1"; }

# family_name TABLE PATH
# The family PATH belongs to, or nothing. A member listed with a trailing
# slash matches every path under it, so a file added to the queue folder in
# a later release is in the family without being listed again.
family_name() {
  printf '%s\n' "$1" | awk -F'\t' -v p="$2" '
    NF >= 2 {
      n = split($2, m, " ")
      for (i = 1; i <= n; i++) {
        if (m[i] == "") continue
        if (m[i] ~ /\/$/) { if (index(p, m[i]) == 1) { print $1; exit } }
        else if (m[i] == p) { print $1; exit }
      }
    }'
}

# family_members TABLE NAME PATHS
# The paths of PATHS (space separated, the plugin-owned ones) that belong
# to the family NAME, space separated, in the order PATHS gives them.
family_members() {
  printf '%s\n' "$1" | awk -F'\t' -v want="$2" -v paths="$3" '
    $1 == want && NF >= 2 {
      n = split($2, m, " "); c = split(paths, a, " "); s = ""
      for (j = 1; j <= c; j++) {
        if (a[j] == "") continue
        for (i = 1; i <= n; i++) {
          if (m[i] == "") continue
          if ((m[i] ~ /\/$/ && index(a[j], m[i]) == 1) || m[i] == a[j]) { s = s (s == "" ? "" : " ") a[j]; break }
        }
      }
      print s; exit
    }'
}

# family_kept TABLE EDITED PATHS
# One line "NAME<TAB>MEMBERS" for each family the builder has changed a
# file of: every one of its files that this project has or would get, which
# the sync keeps at the builder's generation. Nothing when no family was
# touched.
family_kept() {
  fk_t=$1
  fk_names=""
  for fk_p in $2; do
    fk_n=$(family_name "$fk_t" "$fk_p")
    [ -n "$fk_n" ] || continue
    case " $fk_names " in *" $fk_n "*) continue ;; esac
    fk_names="$fk_names $fk_n"
  done
  for fk_n in $fk_names; do
    printf '%s\t%s\n' "$fk_n" "$(family_members "$fk_t" "$fk_n" "$3")"
  done
}

# family_all KEPT
# Every path KEPT names, space separated: the files the sync must not
# write, whatever else it does.
family_all() {
  printf '%s\n' "$1" | awk -F'\t' 'NF >= 2 { print $2 }' | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//'
}

# family_drop LIST KEPT
# LIST (space separated paths) without any path KEPT names.
family_drop() {
  FD_K="$(family_all "$2")" awk -v list="$1" 'BEGIN {
    n = split(ENVIRON["FD_K"], k, " ")
    for (i = 1; i <= n; i++) if (k[i] != "") drop[k[i]] = 1
    m = split(list, a, " "); s = ""
    for (i = 1; i <= m; i++) if (a[i] != "" && !(a[i] in drop)) s = s (s == "" ? "" : " ") a[i]
    print s
  }'
}

# family_lacks PLUGIN_TEXT PROJECT_TEXT
# What the project's copy lacks against the plugin's, in plain words: how
# many lines of the plugin's it does not have, and which of the plugin's
# options it does not answer to (the one a project asked for by name was
# the queue's batch mode).
family_lacks() {
  FL_A="$1" FL_B="$2" awk 'BEGIN {
    n = split(ENVIRON["FL_B"], b, "\n")
    for (i = 1; i <= n; i++) {
      l = b[i]; sub(/\r$/, "", l); if (l != "") have[l] = 1
      while (match(l, /--[a-z][a-z0-9-]*/)) { hopt[substr(l, RSTART, RLENGTH)] = 1; l = substr(l, RSTART + RLENGTH) }
    }
    n = split(ENVIRON["FL_A"], a, "\n"); miss = 0; opts = ""; nopt = 0
    for (i = 1; i <= n; i++) {
      l = a[i]; sub(/\r$/, "", l)
      if (l != "" && !(l in have)) miss++
      while (match(l, /--[a-z][a-z0-9-]*/)) {
        o = substr(l, RSTART, RLENGTH)
        if (!(o in hopt) && !(o in said)) { said[o] = 1; if (++nopt <= 4) opts = opts (opts == "" ? "" : ", ") o }
        l = substr(l, RSTART + RLENGTH)
      }
    }
    if (miss == 0 && nopt == 0) { print "nothing: the two read the same"; exit }
    s = miss " line" (miss == 1 ? "" : "s") " of it"
    if (nopt > 0) s = s ", among them the option" (nopt == 1 ? " " : "s ") opts (nopt > 4 ? " and more" : "")
    print s
  }'
}

# family_said KEPT EDITED TEMPLATES_DIR SELF
# The report for every family kept whole: which family and why, then, for
# each file the builder changed, what their copy lacks and the one way to
# take the plugin's copy with their change carried over.
family_said() {
  printf '%s\n' "$1" | while IFS="	" read -r fs_n fs_m; do
    [ -n "$fs_n" ] || continue
    printf "  family:   the %s files only work together, and one of them is yours now, so all %s are kept at your generation and the rest of the sync goes on. One of them kept beside newer helpers would be broken.\n" "$fs_n" "$(printf '%s' "$fs_m" | wc -w | tr -d ' ')"
    for fs_p in $fs_m; do
      case " $2 " in *" $fs_p "*) ;; *) continue ;; esac
      [ -f "$3/$fs_p" ] && [ -f "$fs_p" ] || continue
      printf "  yours:    %s is the one you changed. Against the plugin's copy yours lacks %s. To take the plugin's copy with your change carried over: %s --take-plugin-copy %s\n" \
        "$fs_p" "$(family_lacks "$(cat "$3/$fs_p")" "$(cat "$fs_p")")" "$4" "$fs_p"
    done
  done
}

# family_bounded SECONDS COMMAND
# Run a smoke command with a time bound where the machine has one, so a
# script that waits on something never holds the sync.
family_bounded() {
  if command -v timeout >/dev/null 2>&1; then timeout -k 5 "$1" sh -c "$2"; else sh -c "$2"; fi
}

# family_prove MEMBERS
# Run the smoke check of each kept file that has one, from the project's
# root, and say plainly what it printed. Returns 1 when one of them failed,
# so the sync can say what it kept no longer works before anything is
# committed. A script that only exits, with nothing printed, is a failure
# too: the kept queue did exactly that.
family_prove() {
  fp_bad=no
  for fp_p in $1; do
    fp_c=$(family_smoke "$fp_p")
    [ -n "$fp_c" ] || continue
    [ -f "$fp_p" ] || continue
    if fp_o=$(family_bounded 60 "$fp_c" 2>&1); then
      if [ -z "$(printf '%s' "$fp_o" | tr -d '[:space:]')" ]; then
        fp_bad=yes
        printf '  BROKEN:   %s was kept at your version and says nothing when it runs: "%s" ended with no output at all. Nothing is committed. Take the plugin version of this family, or fix the kept files.\n' "$fp_p" "$fp_c"
      else
        printf '  proved:   %s was kept at your version and still works: "%s" said: %s\n' "$fp_p" "$fp_c" "$(printf '%s' "$fp_o" | head -n 1)"
      fi
    else
      fp_bad=yes
      printf '  BROKEN:   %s was kept at your version and no longer works: "%s" failed. It said: %s. Nothing is committed. Take the plugin version of this family, or fix the kept files.\n' "$fp_p" "$fp_c" "$(printf '%s' "$fp_o" | head -n 3 | tr '\n' ' ')"
    fi
  done
  [ "$fp_bad" = no ]
}

# family_take PATH TEMPLATES_DIR KNOWN RUNS_ON RUN_SHELL
# Take the plugin's copy of one file with the builder's change carried
# over: a three-way merge whose common starting point is the committed
# version of their file that was a released one, which is exactly what the
# sync already reads to call a file edited. Writes the file and says what
# happened; commits nothing. Returns 1 when there is no starting point to
# merge from, and says so instead of guessing.
family_take() {
  ft_p=$1; ft_tpl=$2
  [ -f "$ft_p" ] || { echo "  take:     $ft_p is not in this project." >&2; return 1; }
  [ -f "$ft_tpl/$ft_p" ] || { echo "  take:     the plugin does not ship $ft_p." >&2; return 1; }
  ft_d=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX") || return 1
  case "$ft_p" in
    .github/workflows/*.yml) filled_text "$(cat "$ft_tpl/$ft_p")" "$4" "$5" > "$ft_d/theirs" ;;
    *) cat "$ft_tpl/$ft_p" > "$ft_d/theirs" ;;
  esac
  cat "$ft_p" > "$ft_d/ours"
  : > "$ft_d/base"
  for ft_rev in $(git log --max-count=200 --format=%H -- "$ft_p" 2>/dev/null); do
    ft_t=$(git show "$ft_rev:$ft_p" 2>/dev/null) || continue
    if [ "$(known_match "$3" "$ft_p" "$ft_t" "$4" "$5")" = yes ]; then printf '%s\n' "$ft_t" > "$ft_d/base"; break; fi
  done
  if [ ! -s "$ft_d/base" ]; then
    printf "  take:     %s never matched a released version in this project's history, so there is no common starting point to merge from. Copy %s over it and put your change back by hand.\n" "$ft_p" "$ft_tpl/$ft_p"
    rm -rf "$ft_d"
    return 1
  fi
  if git merge-file -p "$ft_d/ours" "$ft_d/base" "$ft_d/theirs" > "$ft_d/merged" 2>/dev/null; then
    cat "$ft_d/merged" > "$ft_p"
    printf "  took:     %s is the plugin's copy now, with your change carried over. Nothing was committed; read the diff, then run the sync again.\n" "$ft_p"
  else
    cat "$ft_d/merged" > "$ft_p"
    printf "  took:     %s is the plugin's copy with your change carried over where the two agreed. Where they did not, both versions are in the file between its markers for you to settle. Nothing was committed.\n" "$ft_p"
  fi
  rm -rf "$ft_d"
  return 0
}

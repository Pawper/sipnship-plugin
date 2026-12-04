#!/bin/sh
# The order a look plans ready issues in, when it may run short of time (#3876). Sourced by plan.sh.
#
# A look given a bound stops planning ready issues at its soft deadline and leaves the rest for the next look. Taken
# in the board's order (the most recently updated first) the same quiet issues were cut on every look, whatever
# their priority, and could wait for ever. Here the issues asked for first in the next round lead, then the fixes
# for a failure on main (rank-lib.sh's order), then the rest by number, starting at a place the clock turns: a look
# keeps nothing between runs (its checkout is cleaned and the next look may run on another machine's folder), so
# the place comes from the ten-minute period it runs in, stepped by the golden ratio, which spreads the starting
# places of any run of looks evenly round the list, so over a few looks every ready issue is planned whatever
# reached how far. What the loop makes is put back in the board's order afterwards, so a look that plans
# everything proposes what it always did.

# plan_period: the ten-minute period of the clock (PLAN_PERIOD when set, for a test).
plan_period() {
  case "${PLAN_PERIOD:-}" in ''|*[!0-9]*) echo $(( $(date +%s) / 600 )) ;; *) echo "$PLAN_PERIOD" ;; esac
}

# plan_ready_order FACTS FIRST MAINFIX PERIOD
# FACTS' issue lines, the ready ones first in that order (FIRST and MAINFIX are space separated numbers), the rest by
# number starting at the place PERIOD gives, then every other issue line in FACTS' order. One process.
plan_ready_order() {
  printf '%s\n' "$1" | tr -d '\r' | PRO_FIRST=" $2 " PRO_FIX=" $3 " PRO_PERIOD=${4:-0} awk -F'\t' "$(labels_awk)"'
    $1 != "issue" { next }
    { label_facts($4) }
    st != "ready" || standing || red { other[++no] = $0; next }
    index(ENVIRON["PRO_FIRST"], " " $2 " ") { first[++nf] = $0; next }
    index(ENVIRON["PRO_FIX"], " " $2 " ") { fix[++nx] = $0; next }
    { k = ++nt; tail[k] = $0; tn[k] = $2 + 0 }
    END {
      for (i = 2; i <= nt; i++) { l = tail[i]; v = tn[i]; for (j = i - 1; j >= 1 && tn[j] > v; j--) { tail[j + 1] = tail[j]; tn[j + 1] = tn[j] } tail[j + 1] = l; tn[j + 1] = v }
      p = ENVIRON["PRO_PERIOD"] * 0.6180339887498949; p = p - int(p); s = (nt ? int(p * nt) : 0) + 1
      for (i = 1; i <= nf; i++) print first[i]
      for (i = 1; i <= nx; i++) print fix[i]
      for (i = 0; i < nt; i++) print tail[((s - 1 + i) % nt) + 1]
      for (i = 1; i <= no; i++) print other[i]
    }'
}

# plan_by_facts FACTS TEXT COLUMN [SEP]: TEXT's lines in the order FACTS gives the issue numbered in COLUMN (fields split
# by SEP, a tab when none is given), a line whose number FACTS lacks last, lines of one issue kept in their order.
plan_by_facts() {
  [ -n "$2" ] || return 0
  printf '%s\n' "$2" | PBF_FACTS=$1 awk -F"${4:-	}" -v col="$3" '
    BEGIN { n = split(ENVIRON["PBF_FACTS"], f, "\n"); for (i = 1; i <= n; i++) { split(f[i], c, "\t"); if (c[1] == "issue" && !(c[2] in pos)) pos[c[2]] = i } }
    $0 == "" { next }
    { k = ++m; line[k] = $0; p[k] = (($col) in pos) ? pos[$col] : 1e9 }
    END {
      for (i = 2; i <= m; i++) { l = line[i]; v = p[i]; for (j = i - 1; j >= 1 && p[j] > v; j--) { line[j + 1] = line[j]; p[j + 1] = p[j] } line[j + 1] = l; p[j + 1] = v }
      for (i = 1; i <= m; i++) print line[i]
    }'
}

# plan_restore_order FACTS REASONS_BEFORE: what the ready loop made, put back in FACTS' order: guesses, running, the
# reasons it added after REASONS_BEFORE, the asked and answered notes, and the answer-led and read lists.
plan_restore_order() {
  guesses=$(plan_by_facts "$1" "$guesses" 1); [ -z "$guesses" ] || guesses="$guesses
"
  running=$(plan_by_facts "$1" "$running" 3); [ -z "$running" ] || running="$running
"
  case "$reasons" in "$2"*) pro_added=${reasons#"$2"} ;; *) pro_added="" ;; esac
  [ -z "$pro_added" ] || reasons=$(printf '%s\n%s\n' "$2" "$(plan_by_facts "$1" "$pro_added" 2)" | sed '/^$/d')
  asked_notes=$(plan_by_facts "$1" "$asked_notes" 2 ' '); [ -z "$asked_notes" ] || asked_notes="$asked_notes
"
  answer_led_notes=$(plan_by_facts "$1" "$answer_led_notes" 2 ' '); [ -z "$answer_led_notes" ] || answer_led_notes="$answer_led_notes
"
  [ -z "$answer_led" ] || answer_led=" $(plan_by_facts "$1" "$(printf '%s\n' $answer_led)" 1 | tr '\n' ' ' | sed 's/ $//')"
  return 0
}

# plan_unread_sized: the round's "sized" line when the work in flight could not be read (the drive issue's notes or the
# list of open pull requests): nothing is started, and the line that reaches the person says why, never a count of
# units the limit held back (#3876).
plan_unread_sized() {
  printf 'the notes of the work in flight could not be read, so nothing starts this time\n'
}

# plan_unread_words CUT: the words the round's "sized" line adds for the ready issues not looked at this time.
plan_unread_words() {
  case "${1:-0}" in ''|0|*[!0-9]*) return 0 ;; esac
  if [ "$1" -eq 1 ]; then printf '; 1 ready issue was not looked at this time'; else printf '; %s ready issues were not looked at this time' "$1"; fi
}

# plan_drive_read_word DRIVE_LINE COMMENTS: "yes" when the drive issue and its comments were read (or there is no drive
# issue), "no" when the lookup failed or a page of comments could not be read. Not read is never read as no comments: the
# started units, the asked issues and the round's start all come from them (#3876).
plan_drive_read_word() {
  case "$1" in lookup-failed*) echo no; return 0 ;; esac
  case "
$2
" in *"
$DRIVE_UNREAD_MARK
"*) echo no ;; *) echo yes ;; esac
}

# plan_may_settle DRIVE_READ: "yes" when the look may set In progress issues right (back to Ready, or waiting on the
# builder): the drive issue was read, the look has not reached its late mark and no read was left unmade. Otherwise
# nothing is freed and nothing is set right, since a claim or a round that could not be read is not no claim (#3876).
plan_may_settle() {
  [ "${1:-yes}" = yes ] || { echo no; return 0; }
  [ "$(issue_reads_late)" = no ] || { echo no; return 0; }
  [ "$(plan_late_now "$(plan_elapsed)")" = no ] || { echo no; return 0; }
  echo yes
}

# plan_settle_note: the plain line a look that set nothing right says.
plan_settle_note() {
  printf 'note: this look could not read everything it needs to tell whether an issue in progress is still worked on, so it left every issue in progress as it was\n'
}

# plan_keep_looked ROUND CUT DRIVE_READ GUESSES: ROUND with no start proposed for an issue the look did not plan. When
# ready issues were cut (CUT above 0) a dispatch line stays only when every issue it names was planned (GUESSES' first
# column), since the checks for a held design, a held draft, a part already built and shared files ran for those alone;
# when the drive issue could not be read no start is proposed at all, and a note says why.
plan_keep_looked() {
  pkl=$1
  if [ "${3:-yes}" != yes ]; then
    pkl=$(printf '%s\n' "$pkl" | awk '!/^dispatch [0-9]/')
    pkl=$(add_release "$pkl" "note: $(plan_unread_sized)")
  elif [ "${2:-0}" -gt 0 ] 2>/dev/null; then
    pkl=$(printf '%s\n' "$pkl" | PKL_G=$4 awk 'BEGIN { n = split(ENVIRON["PKL_G"], g, "\n"); for (i = 1; i <= n; i++) { split(g[i], f, "\t"); if (f[1] != "") seen[f[1]] = 1 } }
      /^dispatch [0-9]/ { s = $0; sub(/\t.*/, "", s); k = split(substr(s, 10), w, " "); for (i = 1; i <= k; i++) if (!(w[i] in seen)) next }
      { print }')
  fi
  printf '%s\n' "$pkl"
}

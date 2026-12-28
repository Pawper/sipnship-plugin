#!/bin/sh
# The plan's mark-waiting goals, held to the ask rule before they are proposed.
# Sourced by plan.sh after round-lib.sh (mark_waiting_ok) and the project's
# scripts/ci/ask-lib.sh (ask_verdict, ask_fix, the one reader of an ask) and
# held-ask-lib.sh (ask_newest_first, when each note was said).

# mark_waiting_goals EXTRA VERDICTS [PULLS]
# EXTRA is digest_goals' lines; VERDICTS is "NUMBER<TAB>WORD<TAB>SIGNATURE<TAB>HELDPR"
# per issue (ask_verdicts_for): the word ask_verdict gave its latest ask, its
# ask_signature, and the pull request its newest ask names as held (the
# marker held_ask leaves, empty when it names none). PULLS, when given, is
# every open pull request as plan.sh reads it for stale-lib.sh's stale_lines
# ("NUMBER<TAB>HELD(yes|no)<TAB>CLOSES"). A "mark-waiting N" line stays only
# for an ask in the shape (mark_waiting_ok) whose signature also matches no
# other issue's (duplicate_ask_issues), and, when it names a held pull
# request, only while PULLS still shows that pull request held: a fix with
# tests, a change to the project's own scripts, a release and a regenerated
# file are never held (specs/022-asks, #3109), and once the pull request's
# own hold comes off, the ask that named it asks nothing real any more. One
# change that wrote the same ask text once and posted it on more than one
# issue names what to look at for neither, so both become "ask-fix N" lines
# too, whatever their own shape read as. Any other non-matching shape, or a
# held-pull-request ask whose pull request is not held, becomes an "ask-fix
# N" line saying what to fix, so the state-label hook is never the first to
# refuse it. Other goals pass through.
mark_waiting_goals() {
  mw_dups=" $(duplicate_ask_issues "$2") "
  printf '%s\n' "$1" | tr -d '\r' | while IFS= read -r mw_l; do
    case "$mw_l" in
      "mark-waiting "*)
        mw_n=$(printf '%s' "$mw_l" | sed 's/^mark-waiting \([0-9]*\).*/\1/')
        mw_t=$(printf '%s' "$mw_l" | cut -f2 | sed 's/ (a question to the owner is open)$//')
        mw_v=$(printf '%s\n' "$2" | awk -F'\t' -v n="$mw_n" '$1 == n { print $2; exit }')
        mw_pr=$(printf '%s\n' "$2" | awk -F'\t' -v n="$mw_n" '$1 == n { print $4; exit }')
        case "$mw_dups" in *" $mw_n "*) mw_dup=yes ;; *) mw_dup=no ;; esac
        mw_held=yes
        if [ -n "$mw_pr" ]; then
          mw_held=$(printf '%s\n' "${3:-}" | awk -F'\t' -v p="$mw_pr" '$1 == p { print ($2 == "yes") ? "yes" : "no"; exit }')
          [ -n "$mw_held" ] || mw_held=no
        fi
        if [ "$mw_dup" = no ] && [ "$mw_held" = yes ] && [ "$(mark_waiting_ok "$mw_v")" = yes ]; then printf '%s\n' "$mw_l"; continue; fi
        if [ "$mw_dup" = yes ]; then
          mw_f="the same words were written once as the ask and posted on more than one issue, so none of them says what to look at for issue #$mw_n on its own. Write this issue its own question, naming only its own work, with its own choices and one recommendation; the other issue keeps its own"
        elif [ "$mw_held" = no ]; then
          mw_f="its ask says a change is held for your read, but pull request #$mw_pr is not held: a fix with tests, a change to the project's own scripts, a release and a regenerated file are never held, and the drive never asks whether work already asked for should go in. Close the issue with one comment saying what was built; wait on the builder only for a new or amended design, a change to prices, policy or what is asked of users, or a step only they can do"
        else
          mw_f=$(ask_fix "$mw_v")
          [ -n "$mw_f" ] || mw_f='no ask in the shape (a question, numbered choices, one "Recommended.") is on it yet; the agent that wrote the question puts it in the shape'
        fi
        printf 'ask-fix %s\t%s (not marked waiting: %s)\n' "$mw_n" "$mw_t" "$mw_f" ;;
      '') ;;
      *) printf '%s\n' "$mw_l" ;;
    esac
  done
}

# duplicate_ask_issues VERDICTS
# VERDICTS is "NUMBER<TAB>WORD<TAB>SIGNATURE" per issue (ask_verdicts_for).
# The issue numbers, space separated, whose newest ask's signature
# (ask_signature) is not empty ("none") and matches another issue's: the
# same text, written once, was posted as the ask on both. Nothing when every
# signature stands alone.
duplicate_ask_issues() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $3 != "" && $3 != "none" { n++; num[n] = $1; sig[n] = $3; cnt[$3]++ }
    END { for (i = 1; i <= n; i++) if (cnt[sig[i]] > 1) printf "%s ", num[i] }'
}

# ask_answered KINDS: "yes" when the question is no longer open: the
# builder's newest answer, or a note that the issue went back to Ready, comes
# after the newest ask. KINDS is one letter a comment, oldest first, separated
# by spaces: q (an ask: it has a "Recommended." choice), a (a "Builder answer:"
# line, the fixed form answers.sh reads), r (a "back to Ready" note: the
# issue was set right with no question on it), - (anything else). An ask that
# follows either is a new question, so it is open again.
ask_answered() {
  printf '%s\n' "$1" | awk '{ for (i = 1; i <= NF; i++) { if ($i == "q") q = i; if ($i == "a" || $i == "r") a = i } } END { print (a > q) ? "yes" : "no" }'
}

# answered_for EXTRA: the numbers (one a line) of the mark-waiting issues in
# EXTRA whose newest ask has a builder's answer after it; REST, one call per
# such issue. An issue the ask was answered on is Ready on purpose, whatever
# a summary of its comments says.
answered_for() {
  for an_n in $(printf '%s\n' "$1" | sed -n 's/^mark-waiting \([0-9]*\).*/\1/p'); do
    # Every page, so an ask and its answer on a long thread are both seen; a note that returns the issue to Ready, or says the drive read the answer, ends the ask too (#1798).
    # A thread that could not be read is named too, so its mark-waiting goal is dropped for this look: not read is not unanswered (#3876).
    an_k=$(gh api --paginate "repos/{owner}/{repo}/issues/$an_n/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | if test("(^|\n)[ \t>*_]*Builder answer:[ *_]* #[0-9]+ choice [0-9]") then "a" elif test("Recommended\\.") then "q" elif test("(^|\n)[^\n]*(nothing (is|was) (being )?asked|[Ww]ithdr[ae]w|[Bb]ack to Ready|[Rr]eturned to Ready|left by mistake|(do|does|did) not stand)") then "r" elif test("(^|\n)[ \t]*(Read your answer|I read your answer|Read the answer)") then "r" else "-" end' 2>/dev/null) || { printf '%s\n' "$an_n"; continue; }
    an_k=$(printf '%s' "$an_k" | tr -d '\r' | tr '\n' ' ')
    if [ "$(ask_answered "$an_k")" = yes ]; then printf '%s\n' "$an_n"; fi
  done
  return 0
}

# closing_note TEXT: "yes" when TEXT is an agent's closing note of what it left
# undone ("Left: ...", "Not built: ...", "Not changed, because ...") and asks
# nothing: no line ends in "?" and no numbered choice follows. Such a note is not
# a question to the owner, whatever a reader made of it (#1712).
closing_note() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /^[ \t]*[0-9][0-9]?[.)][ \t]+[^ \t]/ { choice = 1 }
    /\?[ \t*_`]*$/ { asks = 1 }
    /^[ \t]*(\*\*)?(Left|Not built|Not changed|Not done)([ ,:*]|$)/ { left = 1 }
    END { print (left && !asks && !choice) ? "yes" : "no" }'
}

# closing_notes_for EXTRA: the numbers (one a line) of the mark-waiting issues in
# EXTRA whose newest comment is a closing note; REST, one call per such issue.
closing_notes_for() {
  for cn_n in $(printf '%s\n' "$1" | sed -n 's/^mark-waiting \([0-9]*\).*/\1/p'); do
    cn_b=$(gh api "repos/{owner}/{repo}/issues/$cn_n/comments?per_page=100" --jq '.[-1].body // ""' 2>/dev/null) || { printf '%s\n' "$cn_n"; continue; }  # not read: no goal on it this look (#3876)
    cn_b=$(printf '%s' "$cn_b" | tr -d '\r')
    if [ "$(closing_note "$cn_b")" = yes ]; then printf '%s\n' "$cn_n"; fi
  done
  return 0
}

# held_answered_say PULL ISSUE: the plan's line for a held pull request whose
# ask on ISSUE has been answered. An answer that lets a held change land
# lifts the hold in the service when it is written (specs/022-asks), and the
# drive never changes the label itself; so a hold still there means the
# answer did not let it land, and it stays the builder's to release.
held_answered_say() {
  printf 'held: #%s is held for the builder, and the question on #%s has been answered. An answer that lets it land lifts the hold by itself; this one did not, so it stays held until the builder lets it land. The drive does not change the hold.\n' "$1" "$2"
}

# held_answered_lines PULLS: one held_answered_say line for each held pull
# request (PULLS are NUMBER<TAB>HELD<TAB>CLOSES, as stale_lines reads them)
# that closes an issue whose newest ask has been answered; REST, one call per
# such issue. A pull request is named once.
held_answered_lines() {
  # Their last updates in one read, so the plan's gh keeps a thread nobody touched since the last look (issue-reads-lib.sh, #3876).
  ! command -v issue_reads_know >/dev/null 2>&1 || issue_reads_know $(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$2 == "yes" { gsub(/,/, " ", $3); print $3 }')
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$(printf '\t')" read -r ha_pr ha_held ha_closes ha_rest; do
    [ "$ha_held" = yes ] || continue
    for ha_n in $(printf '%s' "$ha_closes" | tr ',' ' '); do
      ha_k=$(gh api --paginate "repos/{owner}/{repo}/issues/$ha_n/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | if test("(^|\n)[ \t]*Builder answer: #[0-9]+ choice [0-9]") then "a" elif test("Recommended\\.") then "q" else "-" end' 2>/dev/null | tr -d '\r' | tr '\n' ' ')
      if [ "$(ask_answered "$ha_k")" = yes ]; then held_answered_say "$ha_pr" "$ha_n"; break; fi
    done
  done
  return 0
}

# drop_waiting_goals EXTRA NUMBERS: EXTRA without the mark-waiting lines for
# the issues in NUMBERS (one a line, or space separated).
drop_waiting_goals() {
  printf '%s\n' "$1" | awk -v drop=" $(printf '%s' "$2" | tr '\n' ' ') " '
    /^mark-waiting [0-9]+/ { n = $2; sub(/\t.*/, "", n); if (index(drop, " " n " ")) next }
    { print }'
}

# held_closing_issues PULLS: the issue numbers (one a line) that a pull request held for the
# builder's read closes (PULLS are NUMBER<TAB>HELD<TAB>CLOSES, as stale_lines reads them). What
# waits on such an issue is the builder's read of that pull request, which the plan says on a
# hold line, so the issue carries no open question: no mark-waiting, no ask-fix (#1798).
held_closing_issues() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$2 == "yes" { n = split($3, a, ","); for (i = 1; i <= n; i++) if (a[i] != "") print a[i] }'
}

# unit_issues UNITS: the issue numbers of the started round's units (as
# started_units prints them), one a line; their agents are on them, so no
# stale ask of an earlier tick moves them to the owner.
unit_issues() {
  printf '%s\n' "$1" | awk -F'\t' 'NF >= 2 { n = split($2, a, " "); for (i = 1; i <= n; i++) print a[i] }'
}

# ask_verdicts_for EXTRA: "NUMBER<TAB>WORD<TAB>SIGNATURE<TAB>HELDPR" for each
# mark-waiting issue in EXTRA, from its comments (newest first, parted as
# ask_verdict reads them); REST, one call per such issue, and none when there
# are none. SIGNATURE (ask_signature, from the same comments: no second call)
# is what duplicate_ask_issues compares across issues. HELDPR is the pull
# request number named by the newest held-ask mark on the issue (held_ask_mark,
# scripts/ci/ask-lib.sh: "<!-- sipnship-held-ask #N -->"), empty when none of
# its comments carries one; mark_waiting_goals reads it to check, against the
# pull requests the plan already read, that the pull request is still held
# before it lets the ask stand (#3109).
ask_verdicts_for() {
  for av_n in $(printf '%s\n' "$1" | sed -n 's/^mark-waiting \([0-9]*\).*/\1/p'); do
    av_c=$(gh api "repos/{owner}/{repo}/issues/$av_n/comments?per_page=100" --jq "$ASK_COMMENTS_JQ" 2>/dev/null | tr -d '\r' | ask_newest_first)
    av_pr=$(printf '%s\n' "$av_c" | grep -oE '<!-- sipnship-held-ask #[0-9]+ -->' | head -n 1 | grep -oE '[0-9]+')
    printf '%s\t%s\t%s\t%s\n' "$av_n" "$(printf '%s\n' "$av_c" | ask_check)" "$(printf '%s\n' "$av_c" | ask_signature)" "$av_pr"
  done
}

# unasked_goals FACTS AUDIT
# An issue waiting on the owner with no ask in force (AUDIT is ask-audit.sh,
# read as the dashboard reads it: no ask or Instructions comment since the State
# was set or in the ten minutes before) is the drive's to set right, never the
# builder's: one "unasked N<TAB>TITLE (...)" goal each. REST, a few calls per
# waiting issue; nothing when none waits.
unasked_goals() {
  ug_tab=$(printf '\t')
  ug_rows=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" { print $2 "\t" $4 "\t" $3 }' | while IFS="$ug_tab" read -r ug_n ug_l ug_t; do
    if command -v labels_facts >/dev/null 2>&1; then labels_facts "$ug_l"; else lf_state=$(state_of_labels "$ug_l"); fi; [ "$lf_state" = waiting-on-owner ] && printf '%s\t%s\n' "$ug_n" "$ug_t"; done)
  [ -n "$ug_rows" ] && [ -f "$2" ] || return 0
  # A verdict is kept with the issue's last update (and the audit's own text) in ASK_VERDICTS_FILE, so an issue nobody has
  # touched since the last look is not read again: two calls an issue, a minute a look on a board of a dozen waiting (#3876).
  # The plan names the file; with none named nothing is kept.
  ug_cf=${ASK_VERDICTS_FILE:-/dev/null/none}; ug_now=${ir_now:-0}; [ "$ug_now" -gt 0 ] 2>/dev/null || ug_now=$(date +%s); ug_key=$(cat "$2" "$(dirname "$2")/ask-lib.sh" "$(dirname "$2")/held-ask-lib.sh" 2>/dev/null | cksum | tr -d ' \t')
  ug_known=$(UG_FACTS=$1 UG_KEY=$ug_key UG_NOW=$ug_now awk -F'\t' 'BEGIN { n = split(ENVIRON["UG_FACTS"], f, "\n"); for (i = 1; i <= n; i++) { split(f[i], c, "\t"); if (c[1] == "issue") up[c[2]] = c[5] } }
    FNR == 1 && $0 != "# " ENVIRON["UG_KEY"] { exit } ($1 in up) && up[$1] != "" && up[$1] == $2 && $4 ~ /^[0-9]+$/ && ENVIRON["UG_NOW"] - $4 <= (ENVIRON["IR_KEEP_SECONDS"] ? ENVIRON["IR_KEEP_SECONDS"] : 1800) { print $1 "\t" $3 "\t" $4 }' "$ug_cf" 2>/dev/null)
  ug_ask=$(printf '%s\n' "$ug_rows" | cut -f1 | awk -v k=" $(printf '%s\n' "$ug_known" | cut -f1 | tr '\n' ' ') " 'NF && !index(k, " " $1 " ")' | tr '\n' ' ')
  ug_said=""; [ -z "${ug_ask% }" ] || ug_said=$(sh "$2" --verdicts $ug_ask)
  { echo "# $ug_key"; printf '%s\n%s\n' "$ug_known" "$ug_said" | UG_FACTS=$1 UG_NOW=$ug_now awk -F'\t' 'BEGIN { n = split(ENVIRON["UG_FACTS"], f, "\n"); for (i = 1; i <= n; i++) { split(f[i], c, "\t"); if (c[1] == "issue") up[c[2]] = c[5] } } NF >= 2 && up[$1] != "" { print $1 "\t" up[$1] "\t" $2 "\t" (NF >= 3 ? $3 : ENVIRON["UG_NOW"]) }'; } 2>/dev/null > "$ug_cf.$$" && mv -f "$ug_cf.$$" "$ug_cf" 2>/dev/null
  # In the waiting issues' own order, as the audit printed them when it read them all.
  ug_none=$(printf '%s\n%s\n' "$ug_known" "$ug_said" | awk -F'\t' -v order="$(printf '%s\n' "$ug_rows" | cut -f1 | tr '\n' ' ')" '$2 == "none" { none[$1] = 1 } END { n = split(order, o, " "); for (i = 1; i <= n; i++) if (o[i] in none) print o[i] }')
  for ug_n in $ug_none; do
    printf 'unasked %s\t%s (waits on you, but no question is on it for you)\n' "$ug_n" "$(printf '%s\n' "$ug_rows" | awk -F'\t' -v n="$ug_n" '$1 == n { print $2; exit }')"
  done
  return 0
}

# drop_standing_goals EXTRA FACTS: EXTRA without any goal line (ask-owner, mark-waiting, ask-fix,
# unasked, dispatch) naming the drive or audit issue. Those two issues are the drive's own place to
# talk, never work, so no line proposes them, whatever State an answer left on them (#1845).
drop_standing_goals() {
  ds_nums=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' '$1 == "issue" { n = split($4, a, ","); for (i = 1; i <= n; i++) { l = tolower(a[i]); gsub(/^[ \t]+|[ \t]+$/, "", l); if (l == "drive" || l == "audit") print $2 } }' | tr '\n' ' ')
  printf '%s\n' "$1" | awk -v drop=" $ds_nums " '
    /^(ask-owner|mark-waiting|ask-fix|unasked|dispatch) [0-9]+/ { n = $2; sub(/\t.*/, "", n); if (index(drop, " " n " ")) next }
    { print }'
}

# quiet_ask_fixes EXTRA FACTS FILE
# An `ask-fix N` the drive already looked at and could do nothing about (FILE, one
# "N<TAB>UPDATED_AT" per line, written by ask-fix-seen.sh) is not a numbered goal on every
# tick: while the issue is as it was then (FACTS' updated time for N is the one in FILE) its
# line becomes a hold saying what it waits on. Another change to the issue proposes it again.
quiet_ask_fixes() {
  { [ ! -f "$3" ] || tr -d '\r' < "$3" | sed 's/^/S\t/'; printf '%s\n' "$2" | tr -d '\r' | sed 's/^/F\t/'; printf '%s\n' "$1" | sed 's/^/E\t/'; } | awk -F'\t' '
    $1 == "S" { seen[$2] = $3 }
    $1 == "F" && $2 == "issue" { upd[$3] = $6 }
    $1 == "E" && $2 ~ /^ask-fix [0-9]+$/ && (substr($2, 9) in seen) && seen[substr($2, 9)] == upd[substr($2, 9)] {
      t = $3; sub(/ \(not marked waiting:.*$/, "", t)
      printf "hold %s\t%s\tIts open question is not in the ask shape, and the drive could not put it there; it waits for your answer or for the issue to change\n", substr($2, 9), t; next }
    $1 == "E" && $2 != "" { print substr($0, 3) }'
}

# quiet_declined_goals GOALS FACTS FILE
# A goal the drive declined after a reader looked at the issue (FILE, one
# "KIND<TAB>N<TAB>UPDATED_AT" per line, written by goal-seen.sh) is not printed again
# while the issue is as it was then: its line (KIND is mark-waiting, ask-fix or ask-owner)
# becomes a hold saying so. Another change to the issue, which moves its updated time,
# proposes it again.
quiet_declined_goals() {
  { [ ! -f "$3" ] || tr -d '\r' < "$3" | sed 's/^/S\t/'; printf '%s\n' "$2" | tr -d '\r' | sed 's/^/F\t/'; printf '%s\n' "$1" | sed 's/^/E\t/'; } | awk -F'\t' '
    $1 == "S" { seen[$2 " " $3] = $4 }
    $1 == "F" && $2 == "issue" { upd[$3] = $6 }
    $1 == "E" && $2 ~ /^(mark-waiting|ask-fix|ask-owner) [0-9]+$/ {
      split($2, g, " ")
      if ((g[1] " " g[2]) in seen && seen[g[1] " " g[2]] == upd[g[2]]) {
        t = $3; sub(/ \(not marked waiting:.*$/, "", t)
        printf "hold %s\t%s\tThe drive read this issue and declined %s for it; it is proposed again when the issue changes\n", g[2], t, g[1]; next }
    }
    $1 == "E" { print substr($0, 3) }'
}

# add_owner_goals ROUND EXTRA FACTS FILE
# What the digest adds to ROUND: an issue the proposal puts to the owner is not offered to an agent
# (owner_waiting_holds), an ask-fix already tried is quiet (quiet_ask_fixes), and the proposal is
# ready for approval only when a goal besides holds was added.
add_owner_goals() {
  ao_round=$(owner_waiting_holds "$1" "$2")
  ao_extra=$(quiet_ask_fixes "$2" "$3" "$4")
  # One hold line for an issue: a quiet ask-fix's own wins over the general one.
  if [ -n "$(printf '%s\n' "$ao_extra" | sed '/^$/d' | grep -v '^hold ')" ]; then
    printf '%s\n%s\n' "$ao_extra" "$ao_round" | awk '/^hold / { split($0, a, /[ \t]/); if (seen[a[2]]++) next } /^stop: (nothing to propose|everything left waits|work is in flight)/ { print "stop: proposal ready for approval"; next } { print }'
  else printf '%s\n%s\n' "$ao_extra" "$ao_round" | awk 'NF == 0 { next } /^hold / { split($0, a, /[ \t]/); if (seen[a[2]]++) next } { print }'; fi
}

# owner_waiting_holds ROUND EXTRA
# An issue the proposal itself puts to the owner (EXTRA's "ask-fix N" or
# "mark-waiting N": a question or a step only the owner can do) is not offered
# to an agent in the same proposal. Its number leaves ROUND's dispatch lines
# (a dispatch left with no issue goes), and a hold line says why, in the
# builder's words: "hold N<TAB>TITLE<TAB>WHY". Other lines pass through.
owner_waiting_holds() {
  ow_nums=$(printf '%s\n' "$2" | sed -nE 's/^(ask-fix|mark-waiting) ([0-9]+).*/\2/p' | tr '\n' ' ')
  [ -n "$ow_nums" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | awk -F'\t' -v owner=" $ow_nums" '
    function flush(   i) { for (i = 1; i <= h; i++) print holds[i]; h = 0 }
    /^dispatch / {
      head = $1; rest = ""; for (i = 2; i <= NF; i++) rest = rest "\t" $i
      m = split(substr(head, 10), w, / +/); keep = ""; kept = 0
      for (k = 1; k <= m; k++) {
        if (w[k] == "") continue
        if (index(owner, " " w[k] " ")) holds[++h] = "hold " w[k] "\t" (m == 1 ? $2 : "") "\tWaits on your answer; not offered to an agent while it is open"
        else { keep = keep (keep == "" ? "" : " ") w[k]; kept++ }
      }
      if (kept > 0) print "dispatch " keep rest
      next
    }
    /^stop:/ { flush(); print; next }
    { print }
    END { flush() }'
}

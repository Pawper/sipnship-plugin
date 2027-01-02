#!/bin/sh
# The plan's ready and in-progress issues, placed by one program over the whole board (#3955). Sourced by plan.sh
# after bundle-lib.sh, guess-lib.sh, reads-held-lib.sh, area-plan-lib.sh, left-lib.sh, asked-lib.sh, labels-lib.sh
# (labels_awk) and held-running-lib.sh, whose awk functions it runs, and with landing-wait-lib.sh, sourced here.
#
# Why one program: placing an issue in the shell started a few small tools each (its files, whether it is held for a
# read, its areas, its design), about two thousand starts on a board of 74 ready issues, and on a busy Windows
# machine a look ran out of time before it had placed them. Here a board of any size is two passes of one program:
# the first lists whose comments are worth reading, the shell reads them, the second places every issue.

# PLAN_READY_MAIN: the program. Its inputs are files named in the environment (a board is too long for a variable a
# program is started with) and the plan's own word lists. With PR_MODE=list it prints "NUMBER<TAB>must" for every
# ready issue that will be placed, in FACTS' order. Otherwise it prints, tab separated after a one letter kind:
#   G  number, title, files   a ready issue to plan into units
#   U  title, files, number   an issue at work, which nothing may share a file with
#   H  a hold line            a ready issue not to be started, and why
#   A  an asked-for note      N  an answered note      L  a number the builder just answered
#   R  a number whose change will be held for the builder's read
#   P  a number whose first line lists its files
#   F  number, stamp          the release note and the issue text a wait for a new failure was held on, or "" (#6954)
#   C  number, wait           a count of landings a release waits for, kept as F is (#7386)
# No apostrophe may appear in it.
. "${here:-$root/scripts/drive}/landing-wait-lib.sh"
PLAN_READY_MAIN='
  function slurp(path,   l, s, first) {
    if (path == "") return ""
    first = 1
    while ((getline l < path) > 0) { sub(/\r$/, "", l); s = s (first ? "" : "\n") l; first = 0 }
    close(path)
    return s
  }
  function among(list, num) { return index(" " list " ", " " num " ") > 0 }
  function hold(num, title, why) { print "H\thold\t" num "\t" title "\t" why }
  # The newest notes of an issue say an agent built nothing, with no piece named to build next and no fault of the start
  # (#3791, #5212): what the newest said, else "", with nbk the rounds in a row and nbat the newest note s time when the
  # read gave one. A single round whose note names a next piece is for the caller to plan; two are held whatever they
  # name (#6502). A fault of the start is no round. The drive s own notes of a claim, a release or a state set right stand between them and are passed
  # over; any other note (a person s word, a question) ends the run.
  function built_nothing(notes,   L, n, i, t, k, last, lt) {
    n = split(notes, L, "\n"); k = 0; last = ""; nbat = ""; nskip = 0; nbfull = ""
    for (i = n; i >= 1; i--) {
      t = L[i]; gsub(/\r/, "", t); if (t ~ /^[ \t]*$/) continue
      if (t ~ /^[ \t]*(<!-- sipnship-status|Claim:|Claim released:|Claim given back|Settled:|Set back to ready|Freed:|Released:)/) { if (k == 0) nskip++; continue }
      if (t ~ /^[ \t]*Left:/) { lt = t; sub(/\\n.*/, "", lt); sub(/^[ \t]*Left:[ \t]*/, "", lt); sub(/[|].*$/, "", lt); if (left_design_only(lt)) continue }  # it adds no work (#6593)
      if (t !~ /^[ \t]*(Nothing was built here:|Not built in )/) break
      if (tolower(t) ~ /(could not|cannot|can.t|unable to) run (any )?(shell )?commands|no agent could start|cannot write to the worktrees folder|permission denied|(refused|denied)[a-z0-9 ,\/-]{0,60}command|commands? [a-z ]{0,20}(was|were) (refused|denied)|(folder|directory) (is |was )?(not |un)writable|not writable by|(could not|cannot|can.t|unable to) (make|create|write|write to|write in) (a |its |the |my )?(working |worktree )+(folder|directory)|rate limit/) { if (k == 0) return ""; continue }
      if (k == 0) {
        if (match(t, /<built-at [0-9T:-]+Z>/)) nbat = substr(t, RSTART + 10, RLENGTH - 11)
        nbfull = t; last = t; sub(/\\n.*/, "", last); sub(/^[ \t]*/, "", last); gsub(/\t/, " ", last)
      }
      k++
    }
    nbk = k
    return last
  }
  # Seconds since 1970 of a UTC time as GitHub writes it (2026-12-22T09:00:00Z), or 0.
  function utc_seconds(s,   y, m, d, era, yoe, doy) {
    if (s !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) return 0
    y = substr(s, 1, 4) + 0; m = substr(s, 6, 2) + 0; d = substr(s, 9, 2) + 0; if (m <= 2) y--
    era = int(y / 400); yoe = y - era * 400; doy = int((153 * (m > 2 ? m - 3 : m + 9) + 2) / 5) + d - 1
    return (era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy - 719468) * 86400 + substr(s, 12, 2) * 3600 + substr(s, 15, 2) * 60 + substr(s, 18, 2)
  }
  # 1 when a note says the issue has nothing left to do until a new failure happens (#6413).
  function waits_for_failure(t) {
    return tolower(t) ~ /(waits?|waiting|held|needs?) ((for|until|on) )?(a |the |another )?(new|next|another|repeat|second) (failure|fail)/
  }
  # 1 when a release note says so at its start, which holds whatever its Left words say (#6502).
  function opens_waiting(t,   s) {
    s = tolower(t); sub(/\\n.*/, "", s); sub(/^[ \t]*(nothing was built here|not built in [^:]*):[ \t]*/, "", s)
    sub(/^nothing( was)? built[:.,;]?[ \t]*/, "", s)
    return s ~ /^(it |this (issue )?)?(waits?|waiting|held|needs?) / && waits_for_failure(substr(s, 1, 60))
  }
  # 1 when the issue (its updated time, UPD) or one of its FILES on main has changed since the note at AT. Five minutes
  # are allowed for the writes that end the agent s own turn.
  function changed_since(at, upd, files,   t, a, i, j, n, f) {
    t = utc_seconds(at); if (!t) return 0
    if (utc_seconds(upd) > t + 300) return 1
    n = split(files, a, ",")
    for (i = 1; i <= n; i++) {
      f = a[i]; gsub(/^[ \t]+|[ \t]+$/, "", f); sub(/[*].*$/, "", f); if (f == "") continue
      for (j in moved) if (moved[j] + 0 > t && (j == f || (f ~ /\/$/ && index(j, f) == 1))) return 1
    }
    return 0
  }
  # A short number for text S: enough to tell that it was edited.
  function text_stamp(s,   i, n, h) {
    n = length(s); h = n; for (i = 1; i <= n; i++) h = (h * 31 + ord[substr(s, i, 1)]) % 1000003
    return n "." h
  }
  # 1 when a design W names by number has all landed: none of them is still an open issue or pull request (#6593).
  function design_landed(w,   a, n, i, named) {
    n = split(design_refs(tolower(w)), a, ",")
    for (i = 1; i <= n; i++) if (a[i] != "") { if ((a[i] in openissue) || (a[i] in openpull) || (a[i] in closer)) return 0; named = 1 }
    return named + 0
  }
  BEGIN {
    listing = (ENVIRON["PR_MODE"] == "list"); for (i = 1; i < 256; i++) ord[sprintf("%c", i)] = i  # for text_stamp
    facts = slurp(ENVIRON["PR_FACTS"]); reasons = "\n" slurp(ENVIRON["PR_REASONS"]) "\n"
    first = ENVIRON["PR_FIRST"]; gsub(/\n/, " ", first)
    if (!listing) {
      mocks = slurp(ENVIRON["PR_MOCKS"]); past = slurp(ENVIRON["PR_PAST"]); areas = slurp(ENVIRON["PR_AREAS"])
      held_load(slurp(ENVIRON["PR_ROWS"]), slurp(ENVIRON["PR_PRS"]), facts)
      # Each file main changed lately and when it last did: "@@ SECONDS" then the files of that commit.
      nm = split(slurp(ENVIRON["PR_MOVED"]), M, "\n"); when = 0
      for (i = 1; i <= nm; i++) { if (M[i] ~ /^@@ /) when = substr(M[i], 4) + 0; else if (M[i] != "" && when > moved[M[i]] + 0) moved[M[i]] = when }
      nw = split(slurp(ENVIRON["PR_WAITS"]), W, "\n")
      for (i = 1; i <= nw; i++) if (split(W[i], wf, "\t") == 2) kept[wf[1]] = wf[2]
      nw = split(slurp(ENVIRON["PR_FAILS"]), W, "\n")
      for (i = 1; i <= nw; i++) if (split(W[i], wf, "\t") == 2) failed[wf[1]] = wf[2]
      nw = split(slurp(ENVIRON["PR_LANDS"]), W, "\n")
      for (i = 1; i <= nw; i++) if (split(W[i], wf, "\t") == 2) landing[wf[1]] = wf[2]
    }
    nf = split(facts, F, "\n")
    for (x = 1; x <= nf; x++) {
      n = split(F[x], c, "\t"); if (c[1] != "issue") continue
      num = c[2]; title = c[3]; labels = c[4]; upd = c[5]; body = c[6]; paths = c[7]; touches = c[8]
      for (i = 9; i <= n; i++) touches = touches "\t" c[i]
      label_facts(labels)
      text = title " " body " " paths
      if (touches != "") { text = "Touches: " touches "\n" text; if (!listing && listed_files(text) != "") print "P\t" num }
      if (standing || red) continue  # the drive and audit issues take no slot (#1794); a red main is the fix-main goal alone (#1879)
      if (st == "in-progress" && !listing) {
        g = guess_files(text, mocks, past)
        # Held for the owner alone, or nobody on it at all: no agent is at work, so nothing waits behind it (#2055, #2267).
        if (among(ENVIRON["PR_HELD_ONLY"], num) || among(ENVIRON["PR_IDLE"], num)) g = ""
        if (g != "") print "U\t" title "\t" g "\t" num
        continue
      }
      if (st != "ready" || among(ENVIRON["PR_OWNER_ASKS"], num) || index(reasons, "\nhold\t" num "\t")) continue  # an owner-decision candidate is an ask, not a dispatch
      must = among(first, num)
      if (listing) { print num "\t" (must ? "yes" : "no"); continue }
      file = ENVIRON["PR_NOTES"] "/" num
      read = ((getline line < (file ".ok")) >= 0); close(file ".ok")
      notes = read ? slurp(file) : ""
      say = left_say(notes)
      if (left_nothing(left_words(say))) { hold(num, title, "Its last note says nothing is left to build, so nothing is started; close it, or write a note saying what is left"); continue }
      # An issue a part of which landed is planned from what is left (left-lib.sh); any other from its whole text.
      if (say != "") {
        g = left_areas_files(say, areas); if (g == "") g = guess_files(left_title(title, say), mocks, past)
        if (g == "") g = listed_files(text)  # the first line own list still places it when the left note names nothing (#6396)
        # A note whose paths no area holds (shortened, without the top folder) places nothing; the whole paths of the first line do, as the approval step reads them (#6550).
        if (g != "" && areas != "" && unit_areas(areas, g) == "") { lf = listed_files(text); if (lf != "" && unit_areas(areas, lf) != "") g = lf }
      } else {
        g = guess_files(text, mocks, past); if (g == "") g = title_area_files(title " " body, areas)
      }
      title = left_title(title, say)
      # An issue asked for whose notes could not be read is held, never proposed from its whole text with a note unseen (#3876).
      if (must && !read) { hold(num, title, "Its notes could not be read this look, so it waits for the next rather than start from its whole text"); continue }
      # A held design, or a read the issue or a note waits for, holds (#5179), kept for a look that reads no comments.
      noted = read ? read_waits(nothing_built(notes)) read_waits(status_note(notes)) land_waits(nothing_built(notes), text) land_waits(status_note(notes), text) : kept[num]
      # Each open issue a left or status note says the remainder waits on, kept the same way as "A" and its number (#6019, #6204, #6502).
      if (read) {
        nr = split(left_waits(notes) " " status_wait_ref(status_note(notes)), Q, " ")
        for (i = 1; i <= nr; i++) if (Q[i] != num && ((Q[i] in openissue) || (Q[i] in openpull)) &&!index("," noted, ",A" Q[i] ",")) noted = noted "A" Q[i] ","
      }
      if (read) print "W\t" num "\t" noted
      if (!among(ENVIRON["PR_SENT_BACK"], num)) {
        why = design_why(num, text); if (why == "") why = read_wait_why(num, read_waits(text) land_waits(text, "") noted)
        if (why != "") { hold(num, title, why); continue }
      }
      why = draft_why(num, say); if (why != "") { hold(num, title, why); continue }
      # What is left waits on another open issue, as a left note said and none since has ended (#3290, #6019, #6502).
      why = ""; nr = split(noted, Q, ",")
      for (i = 1; i <= nr && why == ""; i++) if (Q[i] ~ /^A/) why = left_wait_why(num, substr(Q[i], 2))
      if (why != "") { hold(num, title, why); continue }
      # Its newest ask has no answer, so no second agent is started to find nothing to build (#5016).
      if (read && ask_open(notes)) { hold(num, title, "Waits on your answer: its last question has no answer yet"); continue }
      # Built nothing and named no next piece: held until the issue or its files change (#3791, #5212); two in a row until
      # someone writes on it (#6502). A note that names a read it waits for is the read hold s, and ends when that lands.
      nb = read && !must && noted == "" ? built_nothing(notes) : ""
      # The issue own text, never its updated time, which the drive own notes and labels move (#6954, #7386).
      stamp = text_stamp(c[3] "\n" body "\n" paths "\n" touches); waiting_why = "It waits for the next failure: nothing is left to do until one happens, so no agent is started on it; it is proposed again when one is recorded here or the issue changes"
      if (!must) { why = landing_wait(num, read, notes, stamp, landing[num]); if (why != "") { hold(num, title, why); continue } if (cond_met) nb = "" }
      if (!read && !must && (num in failed)) { split(failed[num], fw, "|"); if (fw[2] == stamp) { hold(num, title, waiting_why); continue } }
      # What is left is only design calls: held until the issue or its files change, or the design it names lands (#6593).
      if (nb != "" && (left_design_only(left_words(say)) || note_design_only(nbfull))) {
        lw = left_words(say); if (lw == "") { lw = nb; sub(/^Nothing was built here:[ \t]*/, "", lw) }
        if (!design_landed(lw) && !changed_since(nbat, nskip ? "" : upd, g)) {
          if (length(lw) > 160) lw = substr(lw, 1, 157) "..."
          hold(num, title, "It waits on a design call: all that is left needs one first (" lw "); it is proposed again once the issue or its files change, or the design lands"); continue
        }
        nb = ""
      }
      if (nb != "" && nbk < 2 && say != "" && !waits_for_failure(say) && !opens_waiting(nbfull) && !(waits_for_failure(nb) && nbfull !~ /\\nLeft:/)) nb = ""  # a newest release that says it waits for a new failure and names no piece of its own holds, whatever an older note left (#6823)
      # A note that says the issue waits for a new failure is held until the issue itself changes, which a new failure does when it is
      # recorded on it; what main did meanwhile does not start another agent on it (#6413).
      if (nb != "" && waits_for_failure(nbfull)) {
        note = text_stamp(nbat " " nbfull); split(failed[num], fw, "|")
        if (fw[1] != note || fw[2] == stamp) { print "F\t" num "\t" note "|" stamp; hold(num, title, waiting_why); continue }
        print "F\t" num "\t" failed[num]; nb = ""  # the text was edited since it was held
      } else if (read && (num in failed)) print "F\t" num "\t"
      if (nb != "" && !changed_since(nbat, nbk >= 2 && nskip ? "" : upd, nbk >= 2 ? "" : g)) {
        if (nbk < 2) sub(/^Nothing was built here:[ \t]*/, "", nb)
        if (length(nb) > 160) nb = substr(nb, 1, 157) "..."
        hold(num, title, nbk >= 2 ? "Two rounds in a row built nothing on it" (say == "" ? " and named no next piece" : "") " (the last said: " nb "); it is proposed again once someone writes on it" : "An agent found nothing to build on it (it said: " nb "); it is proposed again once the issue or its files change"); continue
      }
      if (among(ENVIRON["PR_ASKED"], num)) print "A\tasked: " num " " asked_line(say)
      else if (read && answer_leads(notes)) { print "L\t" num; print "N\tanswered: " num " You answered this one, so it is first in the next round." }
      print "G\t" num "\t" title "\t" g
      # A change that will be held for the read is its own unit, never bundled with work that needs no read.
      if (reads_held(title " " body " " paths, g)) print "R\t" num
    }
  }
'

# plan_ready_program FILE: the whole program, in FILE, since it is too long for a command line.
plan_ready_program() {
  printf '%s\n' "$(labels_awk)" "$BUNDLE_AWK" "$GUESS_AWK" "$READS_AWK" "$AREA_AWK" "$LEFT_AWK" "$ASKED_AWK" "$HELD_AWK" "$LANDING_AWK" "$PLAN_READY_MAIN" > "$1"
}

# plan_ready_read DIR NUMBER MUST: NUMBER's comments, oldest first, one a line, into DIR/NUMBER, with DIR/NUMBER.ok
# beside it once the read was answered. At most PLAN_LEFT_READS (12) a plan, within the plan's time budget for them
# (plan_left_until) and before its soft deadline (plan_soft), so a slow GitHub never holds the plan on the issues'
# comments (#1926); an issue not read is planned from its whole text. An issue asked for first (MUST yes) is always
# read, whatever the budget: what is left of it decides what starts (#3876).
plan_ready_read() {
  if command -v plan_tick >/dev/null 2>&1; then plan_tick; else plan_el=${SECONDS:-0}; fi
  if [ "$3" != yes ]; then
    [ "$left_reads" -lt "${PLAN_LEFT_READS:-12}" ] && [ "$plan_el" -lt "${plan_left_until:-999999}" ] || return 0
    [ -z "${plan_soft:-}" ] || [ "$plan_el" -lt "$plan_soft" ] || return 0
  fi
  left_reads=$((left_reads + 1))
  gh api "repos/{owner}/{repo}/issues/$2/comments?per_page=100" --jq '.[] | (.body | gsub("\r"; "") | gsub("\n"; "\\n")) + (if (.body | startswith("Nothing was built here:")) then "\\n<built-at " + .created_at + ">" else "" end)' > "$1/$2" 2>/dev/null && : > "$1/$2.ok"
  return 0
}

# plan_read_waits_keep PLACED FILE [TAG]: FILE's "issue<TAB>value" lines brought up to date from PLACED's TAG lines (W,
# the waits noted, #5179; F, the failure waited for, #6954): an issue whose notes were read this look has what they say
# now, another keeps what it had.
plan_read_waits_keep() {
  prw_new=$(awk -F'\t' -v t="${3:-W}" '$1 == t' "$1")
  [ -n "$prw_new" ] || return 0
  prw_old=""; [ ! -f "$2" ] || prw_old=$(cat "$2")
  mkdir -p "$(dirname "$2")" 2>/dev/null
  printf '%s\n' "$prw_new" "$prw_old" | awk -F'\t' -v t="${3:-W}" '$1 == t && NF == 3 { seen[$2] = 1; if ($3 != "") print $2 "\t" $3; next } NF == 2 && !($1 in seen)' > "$2" 2>/dev/null || true
}

# plan_ready_failed RC ERRFILE PLACEDFILE: a placing program that failed (a nonzero code, or words on its error stream
# with nothing placed) is said, with the awk that ran it, on the plan's error stream and as one line of the proposal,
# never read as "0 ready units" (a Linux whose awk is mawk, #6281).
plan_ready_failed() {
  prf_err=$(tr -d '\r' < "$2" 2>/dev/null | head -n 3 | tr '\n' ' ')
  { [ "$1" -ne 0 ] || { [ -n "$prf_err" ] && [ ! -s "$3" ]; }; } || return 0
  prf_awk=$(awk --version 2>&1 | head -n 1); [ -n "$prf_awk" ] || prf_awk=$(awk -W version 2>&1 | head -n 1); [ -n "$prf_awk" ] || prf_awk="an awk that names no version"
  plan_say "the program that places the ready issues failed (code $1, awk: $prf_awk): $prf_err"
  echo "stop: the ready issues could not be placed this look (awk failed: ${prf_err:-no message}); nothing is proposed from them, and it is not that there is nothing ready."
}

# plan_ready FACTS: places every ready and in-progress issue of FACTS. Reads the plan's own reasons, plan_first,
# plan_owner_asks, sent_back, asked, held_only, idle, mocks_text, areas_text, past, pr_list, plan_period and
# plan_soft; adds to reasons the holds it found, and sets guesses, running, plan_listed, read_issues, asked_notes,
# answer_led and answer_led_notes. FACTS keeps its order in everything made.
plan_ready() {
  pr_dir=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX") || return 1
  guesses=""; running=""; plan_listed=""; read_issues=""; asked_notes=""; answer_led=""; answer_led_notes=""; left_reads=${left_reads:-0}
  held_rows_of "${pr_list:-}"
  plan_ready_program "$pr_dir/program.awk"
  printf '%s\n' "$1" | tr -d '\r' > "$pr_dir/facts"
  printf '%s\n' "$reasons" > "$pr_dir/reasons"
  # Comments are read in the turn order (plan-order-lib.sh) when the look has a bound, so over a few looks each
  # ready issue's turn comes, else in the board's order.
  if [ -n "${plan_soft:-}" ]; then plan_ready_order "$1" "$plan_first" "${MAINFIX_ISSUES:-}" "$(plan_period)" > "$pr_dir/turns"; else cp "$pr_dir/facts" "$pr_dir/turns"; fi
  PR_MODE=list PR_FACTS="$pr_dir/turns" PR_REASONS="$pr_dir/reasons" PR_FIRST=$plan_first PR_OWNER_ASKS=$plan_owner_asks awk -f "$pr_dir/program.awk" > "$pr_dir/list"
  pr_tab=$(printf '\t')
  while IFS="$pr_tab" read -r pr_num pr_must <&3; do
    plan_ready_read "$pr_dir" "$pr_num" "$pr_must"
  done 3< "$pr_dir/list"
  ! command -v held_over_ready >/dev/null 2>&1 || held_over_ready "$pr_dir"  # a question about a change that has landed or closed holds nothing (held-over-lib.sh, #6102)
  : > "$pr_dir/moved"  # what main changed lately, read only when a note says an agent built nothing
  ! grep -qs '<built-at ' "$pr_dir"/[0-9]* || gitb log -n 500 --name-only --format='@@ %ct' origin/main > "$pr_dir/moved" 2>/dev/null || :
  landing_times_read "$pr_dir"
  printf '%s\n' "$mocks_text" > "$pr_dir/mocks"; printf '%s\n' "$past" > "$pr_dir/past"; printf '%s\n' "$areas_text" > "$pr_dir/areas"
  printf '%s' "$hr_rows" > "$pr_dir/rows"; printf '%s\n' "${pr_list:-}" > "$pr_dir/prs"
  PR_FACTS="$pr_dir/facts" PR_REASONS="$pr_dir/reasons" PR_MOCKS="$pr_dir/mocks" PR_PAST="$pr_dir/past" PR_AREAS="$pr_dir/areas" \
  PR_ROWS="$pr_dir/rows" PR_MOVED="$pr_dir/moved" PR_PRS="$pr_dir/prs" PR_NOTES=$pr_dir PR_FIRST=$plan_first PR_OWNER_ASKS=$plan_owner_asks PR_SENT_BACK=$sent_back \
  PR_WAITS=.scratch/drive/read-waits.tsv PR_FAILS=.scratch/drive/failure-waits.tsv PR_LANDS=.scratch/drive/landing-waits.tsv PR_LANDED="$pr_dir/landed" PR_LANDING_WORDS=$LANDING_WORDS PR_TODAY=$(date +%Y-%m-%d) PR_ASKED=$asked PR_HELD_ONLY=$held_only PR_IDLE=$idle awk -f "$pr_dir/program.awk" > "$pr_dir/placed" 2> "$pr_dir/placed.err"; pr_rc=$?
  plan_ready_failed "$pr_rc" "$pr_dir/placed.err" "$pr_dir/placed"
  plan_read_waits_keep "$pr_dir/placed" .scratch/drive/read-waits.tsv; plan_read_waits_keep "$pr_dir/placed" .scratch/drive/failure-waits.tsv F; plan_read_waits_keep "$pr_dir/placed" .scratch/drive/landing-waits.tsv C
  pr_holds=""
  while IFS= read -r pr_line; do
    pr_rest=${pr_line#??}
    case "$pr_line" in
      G*) guesses="${guesses}${pr_rest}
" ;;
      U*) running="${running}${pr_rest}
" ;;
      H*) pr_holds="${pr_holds}${pr_rest}
" ;;
      A*) asked_notes="${asked_notes}${pr_rest}
" ;;
      N*) answer_led_notes="${answer_led_notes}${pr_rest}
" ;;
      L*) answer_led="${answer_led} ${pr_rest}" ;;
      R*) read_issues="${read_issues} ${pr_rest}" ;;
      P*) plan_listed="${plan_listed} ${pr_rest}" ;;
    esac
  done < "$pr_dir/placed"
  [ -z "$pr_holds" ] || reasons=$(printf '%s\n%s' "$reasons" "$pr_holds" | sed '/^$/d')
  rm -rf "$pr_dir"
}

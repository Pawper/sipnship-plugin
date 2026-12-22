#!/bin/sh
# The plan's ready and in-progress issues, placed by one program over the whole board (#3955). Sourced by plan.sh
# after bundle-lib.sh, guess-lib.sh, reads-held-lib.sh, area-plan-lib.sh, left-lib.sh, asked-lib.sh, labels-lib.sh
# (labels_awk) and held-running-lib.sh, whose awk functions it runs.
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
# No apostrophe may appear in it.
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
  # The newest notes of an issue are two or more rounds in a row that built nothing, with no piece named to build next
  # and no fault of the start (#3791): what the newest said, else "". The drive s own notes of a claim, a release or a
  # state set right stand between them and are passed over; any other note (a person s word, a question) ends the run.
  function built_nothing_twice(notes,   L, n, i, t, k, last) {
    n = split(notes, L, "\n"); k = 0; last = ""
    for (i = n; i >= 1; i--) {
      t = L[i]; gsub(/\r/, "", t); if (t ~ /^[ \t]*$/) continue
      if (t ~ /^[ \t]*(<!-- sipnship-status|Claim:|Claim released:|Claim given back|Settled:|Set back to ready|Freed:|Released:)/) continue
      if (t !~ /^[ \t]*(Nothing was built here:|Not built in )/) break
      if (k == 0) {
        if (t ~ /\\nLeft:/ || tolower(t) ~ /(could not|cannot|can.t|unable to) run (any )?(shell )?commands|no agent could start|cannot write to the worktrees folder/) return ""
        last = t; sub(/\\n.*/, "", last); sub(/^[ \t]*/, "", last); gsub(/\t/, " ", last)
      }
      k++
    }
    return k >= 2 ? last : ""
  }
  BEGIN {
    listing = (ENVIRON["PR_MODE"] == "list")
    facts = slurp(ENVIRON["PR_FACTS"]); reasons = "\n" slurp(ENVIRON["PR_REASONS"]) "\n"
    first = ENVIRON["PR_FIRST"]; gsub(/\n/, " ", first)
    if (!listing) {
      mocks = slurp(ENVIRON["PR_MOCKS"]); past = slurp(ENVIRON["PR_PAST"]); areas = slurp(ENVIRON["PR_AREAS"])
      held_load(slurp(ENVIRON["PR_ROWS"]), slurp(ENVIRON["PR_PRS"]), facts)
      nw = split(slurp(ENVIRON["PR_WAITS"]), W, "\n")
      for (i = 1; i <= nw; i++) if (split(W[i], wf, "\t") == 2) kept[wf[1]] = wf[2]
    }
    nf = split(facts, F, "\n")
    for (x = 1; x <= nf; x++) {
      n = split(F[x], c, "\t"); if (c[1] != "issue") continue
      num = c[2]; title = c[3]; labels = c[4]; body = c[6]; paths = c[7]; touches = c[8]
      for (i = 9; i <= n; i++) touches = touches "\t" c[i]
      label_facts(labels)
      text = title " " body " " paths
      if (touches != "") { text = "Touches: " touches "\n" text; if (!listing) print "P\t" num }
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
      } else {
        g = guess_files(text, mocks, past); if (g == "") g = title_area_files(title " " body, areas)
      }
      title = left_title(title, say)
      # An issue asked for whose notes could not be read is held, never proposed from its whole text with a note unseen (#3876).
      if (must && !read) { hold(num, title, "Its notes could not be read this look, so it waits for the next rather than start from its whole text"); continue }
      # A held design holds the build, and so does a read the issue, or an agent that built nothing on it, says it waits
      # for (#5179). What the note said is kept, so a look that does not read the comments holds it just the same.
      noted = read ? read_waits(nothing_built(notes)) : kept[num]
      if (read) print "W\t" num "\t" noted
      if (!among(ENVIRON["PR_SENT_BACK"], num)) {
        why = design_why(num, text); if (why == "") why = read_wait_why(num, read_waits(text) noted)
        if (why != "") { hold(num, title, why); continue }
      }
      why = draft_why(num, say); if (why != "") { hold(num, title, why); continue }
      # What is left waits on another open issue that waits on the owner (#3290).
      ref = left_wait_ref(say)
      if (ref != "" && ref != num && waiting[ref] != "") { hold(num, title, "Waits on your answer on \"" waiting[ref] "\" (after: " ref ")"); continue }
      # Its newest ask has no answer, so no second agent is started to find nothing to build (#5016).
      if (read && ask_open(notes)) { hold(num, title, "Waits on your answer: its last question has no answer yet"); continue }
      # Two rounds in a row built nothing and named no next piece: the same round is not proposed a third time (#3791).
      nb = read && !must && say == "" ? built_nothing_twice(notes) : ""
      if (nb != "") { if (length(nb) > 160) nb = substr(nb, 1, 157) "..."; hold(num, title, "Two rounds in a row built nothing on it and named no next piece (the last said: " nb "); it is proposed again once someone writes on it"); continue }
      if (among(ENVIRON["PR_ASKED"], num)) print "A\tasked: " num " " asked_line(say)
      else if (read && answer_leads(notes)) { print "L\t" num; print "N\tanswered: " num " You answered this one, so it is first in the next round." }
      print "G\t" num "\t" title "\t" g
      # A change that will be held for the read is its own unit, never bundled with work that needs no read.
      if (reads_held(title " " body " " paths, g)) print "R\t" num
    }
  }
'

# plan_ready_program FILE: the whole program, written to FILE, since it is too long to pass on a command line.
plan_ready_program() {
  printf '%s\n' "$(labels_awk)" "$BUNDLE_AWK" "$GUESS_AWK" "$READS_AWK" "$AREA_AWK" "$LEFT_AWK" "$ASKED_AWK" "$HELD_AWK" "$PLAN_READY_MAIN" > "$1"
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
  gh api "repos/{owner}/{repo}/issues/$2/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | gsub("\n"; "\\n")' > "$1/$2" 2>/dev/null && : > "$1/$2.ok"
  return 0
}

# plan_read_waits_keep PLACED FILE: FILE's "issue<TAB>numbers," lines brought up to date from PLACED's W lines: an issue
# whose notes were read this look has what they say now, another keeps what it had (#5179).
plan_read_waits_keep() {
  prw_new=$(awk -F'\t' '$1 == "W"' "$1")
  [ -n "$prw_new" ] || return 0
  prw_old=""; [ ! -f "$2" ] || prw_old=$(cat "$2")
  mkdir -p "$(dirname "$2")" 2>/dev/null
  printf '%s\n' "$prw_new" "$prw_old" | awk -F'\t' '$1 == "W" { seen[$2] = 1; if ($3 != "") print $2 "\t" $3; next } NF == 2 && !($1 in seen)' > "$2" 2>/dev/null || true
}

# plan_ready FACTS: places every ready and in-progress issue of FACTS. Reads the plan's own reasons, plan_first,
# plan_owner_asks, sent_back, asked, held_only, idle, mocks_text, areas_text, past, pr_list, plan_period and
# plan_soft; adds to reasons the holds it found, and sets guesses, running, plan_listed, read_issues, asked_notes,
# answer_led and answer_led_notes. FACTS keeps its order in everything made.
plan_ready() {
  pr_dir=$(mktemp -d) || return 1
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
  printf '%s\n' "$mocks_text" > "$pr_dir/mocks"; printf '%s\n' "$past" > "$pr_dir/past"; printf '%s\n' "$areas_text" > "$pr_dir/areas"
  printf '%s' "$hr_rows" > "$pr_dir/rows"; printf '%s\n' "${pr_list:-}" > "$pr_dir/prs"
  PR_FACTS="$pr_dir/facts" PR_REASONS="$pr_dir/reasons" PR_MOCKS="$pr_dir/mocks" PR_PAST="$pr_dir/past" PR_AREAS="$pr_dir/areas" \
  PR_ROWS="$pr_dir/rows" PR_PRS="$pr_dir/prs" PR_NOTES=$pr_dir PR_FIRST=$plan_first PR_OWNER_ASKS=$plan_owner_asks PR_SENT_BACK=$sent_back \
  PR_WAITS=.scratch/drive/read-waits.tsv PR_ASKED=$asked PR_HELD_ONLY=$held_only PR_IDLE=$idle awk -f "$pr_dir/program.awk" > "$pr_dir/placed"
  plan_read_waits_keep "$pr_dir/placed" .scratch/drive/read-waits.tsv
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

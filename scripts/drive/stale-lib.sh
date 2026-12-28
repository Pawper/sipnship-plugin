#!/bin/sh
# The drive does not take In progress on faith. An issue is In progress only
# while an agent is on it; one that nobody works would otherwise stop the
# drive for hours, because it reads In progress as "a round is running". The
# plan judges each In progress issue, says so on a `stale` line, and sets it
# right before it judges whether the round has landed:
#   - the pull request that closes it is held for the owner: Waiting on you, with the hold's
#     ask (one question, numbered choices, exactly one ending "Recommended.");
#   - no open pull request and nothing touched in the last two hours (no
#     comment or label on the issue, no commit on a branch named for it):
#     back to Ready.
# Sourced by plan.sh. Functions only; stale_lines, stale_say, stale_facts and
# stale_snapshot are pure, stale_apply is the one that writes (REST).

# ISO_EPOCH_AWK: iso_epoch(TEXT) for an awk program, the epoch seconds of a UTC time as GitHub writes it, worked out
# in the program: a date process for each issue was seconds of a look (#5188). Any other shape is handed to date; ""
# when neither can read it. No apostrophe may appear in it.
ISO_EPOCH_AWK='
  function iso_epoch(s,   y, m, d, era, yoe, mp, days, cmd, t) {
    if (s ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)?Z$/) {
      y = substr(s, 1, 4) + 0; m = substr(s, 6, 2) + 0; d = substr(s, 9, 2) + 0
      if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400; mp = (m + 9) % 12
      days = era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + int((153 * mp + 2) / 5) + d - 1 - 719468
      return days * 86400 + substr(s, 12, 2) * 3600 + substr(s, 15, 2) * 60 + substr(s, 18, 2)
    }
    if (s == "" || s !~ /^[0-9A-Za-z:+. -]+$/) return ""
    cmd = "date -u -d \"" s "\" +%s 2>/dev/null"; t = ""; cmd | getline t; close(cmd); return t
  }
'

# stale_lines FACTS PULLS BRANCHES NOW [HOURS [UNITS [STARTED]]]
# FACTS are board-now's lines. PULLS are the open pull requests, one per line:
# NUMBER<TAB>HELD(yes|no)<TAB>CLOSES (issue numbers, comma separated)[<TAB>REFS
# (issues it only names, as "Part of #N")]. BRANCHES are "EPOCH<TAB>REF" for
# each branch's newest commit. UNITS are the started round's units, one
# "PR<TAB>ISSUES" line each (round-state-lib's started_units): the issues of
# one unit are one piece of work, so a commit on the unit's branch (named for its
# first issue), a comment on any of its issues, or its open pull request, named
# in a Part of line or as the unit's own "pr", counts for all of them, and they
# go back together or not at all. Prints one line per In progress issue that
# is not a running unit:
#   stale<TAB>ISSUE<TAB>ready|waiting<TAB>PULL<TAB>TITLE
# An issue is running while a pull request is open for it or it was touched within
# HOURS (2); with no time known for it, it is never set right on a guess. One
# program judges the whole board (#5188); the four lists reach it on its input, a
# line of byte 1 between them, since a board is too long for a starting variable.
stale_lines() {
  { printf '%s\n\001\n' "$1"; printf '%s\n\001\n' "$2"; printf '%s\n\001\n' "$3"; printf '%s\n' "${6:-}"; } | tr -d '\r' |
    awk -F'\t' -v now="$4" -v hours="${5:-2}" -v started="${7:-}" -v grace="${STALE_START_GRACE:-900}" "$ISO_EPOCH_AWK"'
    function state_of(labels,   n, a, i, l) {
      n = split(labels, a, ",")
      for (i = 1; i <= n; i++) {
        l = tolower(a[i]); gsub(/^[ \t]+|[ \t]+$/, "", l)
        if (l ~ /^state:/) { sub(/^state:[ \t]*/, "", l); gsub(/[ \t]+/, "-", l); return l }
      }
      return "none"
    }
    function has_num(list, sep, num,   k, a, i) { k = split(list, a, sep); for (i = 1; i <= k; i++) if (a[i] == num) return 1; return 0 }
    $0 == "\001" { part++; next }
    part == 0 { if ($1 == "issue") { nr++; row[nr] = $0; if (!($2 in state)) { state[$2] = state_of($4); up[$2] = $5; labelled[$2] = $4 } } next }
    part == 1 { if ($0 != "") pull[++np] = $0; next }
    part == 2 { if ($0 != "") branch[++nb] = $0; next }
    { if ($0 != "") unit[++nu] = $0 }
    END {
      for (r = 1; r <= nr; r++) {
        split(row[r], c, "\t"); num = c[2]; title = c[3]
        if (state_of(c[4]) != "in-progress") continue
        members = ""; unitpr = ""
        for (i = 1; i <= nu; i++) { split(unit[i], u, "\t"); if (has_num(u[2], " ", num)) { members = u[2]; break } }
        inunit = (members != ""); if (!inunit) members = num
        for (i = 1; i <= nu; i++) { split(unit[i], u, "\t"); if (u[1] != "" && has_num(u[2], " ", num)) { unitpr = u[1]; break } }
        has = 0; held = 0; pr = ""; touch = ""
        nm = split(members, mem, /[ \t]+/)
        for (x = 1; x <= nm; x++) {
          m = mem[x]; if (m == "") continue
          first = ""; firstheld = ""
          for (i = 1; i <= np; i++) {
            split(pull[i], p, "\t")
            if (!has_num(p[3], ",", m)) continue
            if (first == "") first = p[1]
            if (p[2] == "yes" && firstheld == "") firstheld = p[1]
          }
          if (first != "") {
            has = 1
            if (pr == "") pr = first
            if (firstheld != "") { held = 1; pr = firstheld }
          }
          t = (m in up) ? iso_epoch(up[m]) : ""
          if (t != "" && (touch == "" || t + 0 > touch + 0)) touch = t
          newest = 0
          for (i = 1; i <= nb; i++) { split(branch[i], b, "\t"); if (b[1] + 0 > newest && b[2] ~ ("(^|[^0-9])" m "([^0-9]|$)")) newest = b[1] + 0 }
          if (newest > 0 && (touch == "" || newest > touch + 0)) touch = newest
        }
        # The hold ask belongs on the issue the held pull request closes, never on another issue of its unit or one it only names.
        if (held) { found = 0; for (i = 1; i <= np; i++) { split(pull[i], p, "\t"); if (p[1] == pr && has_num(p[3], ",", num)) found = 1 } if (!found) held = 0 }
        # The unit own open pull request, whatever its body calls the issue.
        if (!has && unitpr != "") for (i = 1; i <= np; i++) { split(pull[i], p, "\t"); if (p[1] "" == unitpr "") { has = 1; pr = unitpr; break } }
        # An issue of a unit the round was published as started with is touched from that moment: its agent is on it.
        if (inunit && started != "" && (touch == "" || started + 0 > touch + 0)) touch = started
        if (inunit && started != "" && now - started < hours * 3600) held = 0
        # A unit whose own pull request is no longer open has landed (merged or closed): an issue it did not name is not worked on, however recently a closing note touched it, so it goes back to Ready now.
        if (inunit && !has && unitpr != "") { printf "stale\t%s\tready\t\t%s\tlanded\n", num, title; continue }
        # A unit with no pull request open for any of its issues, some of which have already left In progress (the queue put them back, or they closed), is a unit whose change merged and left this one out: nobody is on it, whatever touched it last. The round own publish and a closing note are not someone at work, so the wait is only the minutes a start takes.
        if (inunit && !has && started != "" && now - started >= grace + 0) {
          gone = 0
          for (x = 1; x <= nm; x++) { m = mem[x]; if (m == "") continue; if (!(m in labelled) || labelled[m] == "" || state[m] != "in-progress") gone = 1 }
          if (gone) { printf "stale\t%s\tready\t\t%s\tlanded\n", num, title; continue }
        }
        if (held) {
          # One held pull request, one ask: the issues after the first one it closes stay as they are.
          if (!(pr in asked)) { asked[pr] = 1; printf "stale\t%s\twaiting\t%s\t%s\n", num, pr, title }
        } else if (!has && touch != "" && now - touch >= hours * 3600) printf "stale\t%s\tready\t\t%s\n", num, title
      }
    }'
}

# stale_say STALE [HOURS]: the plan's `stale` lines, in plain words.
stale_say() {
  printf '%s\n' "$1" | awk -F'\t' -v h="${2:-2}" '
    $1 != "stale" { next }
    $3 == "approved" { printf "stale: #%s \"%s\" waited on you, but you approved it and its pull request #%s is no longer held; it is put right, so it can land.\n", $2, $5, $4; next }
    $3 == "waiting" { printf "stale: #%s \"%s\" was In progress, but its pull request #%s is held for you; it is moved to Waiting on you, with the question on it.\n", $2, $5, $4; next }
    $6 == "idle" { printf "stale: #%s \"%s\" was In progress with no claim, no branch and no pull request, so nobody is on it; it is back to Ready and planned as ready work.\n", $2, $5; next }
    $6 == "landed" { printf "stale: #%s \"%s\" was In progress, but its unit'"'"'s pull request has merged or closed and did not name it, so nobody is on it; it is back to Ready.\n", $2, $5; next }
    { printf "stale: #%s \"%s\" was In progress with no open pull request and nothing touched in %s hours, so nobody is on it; it is back to Ready.\n", $2, $5, h }'
}

# stale_ask PULL TITLE URL [CATEGORY]: the comment on the issue a held pull request closes: held_ask (the project's
# ask-lib.sh), which links what is held and offers Approve it or Ask for changes. CATEGORY is which of the three the
# hold is, when stale_apply could tell.
stale_ask() { held_ask "$@"; }

# stale_labels_json LABELS NEW_SLUG: the labels of an issue, one per line, with
# every state label dropped and NEW_SLUG's added in the form the project uses.
stale_labels_json() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v slug="$2" '
    function q(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return "\"" s "\"" }
    NF && tolower($0) ~ /^state: / { spaced = 1 }
    NF && tolower($0) !~ /^state:/ && !seen[$0]++ { out = out (out == "" ? "" : ",") q($0) }
    END {
      label = "state:" slug
      if (spaced) { label = slug; gsub(/-/, " ", label); label = "state: " label }
      out = out (out == "" ? "" : ",") q(label)
      print "{\"labels\":[" out "]}"
    }'
}

# stale_apply STALE FACTS: set each stale issue right over REST. A waiting one
# gets the ask first, then the label; one that already carries the ask about
# that pull request is left as it is, so the same ask is never posted twice.
# The ask's first sentence names which of the three it is held for, when
# that is known (stale_ask's CATEGORY, below). Prints a line for any it
# could not set.
# A look reads the board once, and a builder may answer while it runs, so before it
# moves an issue to Waiting on you it reads the pull request and the issue's comments
# again: it leaves the State alone when the hold is off, or when the newest question
# has an approval after it; a read that fails writes nothing this time. The labels
# it writes are those the issue has at that moment, not those of the first read.
stale_apply() {
  sa_tab=$(printf '\037')
  printf '%s\n' "$1" | tr '\t' '\037' | while IFS="$sa_tab" read -r sa_k sa_num sa_kind sa_pr sa_title; do
    [ "$sa_k" = stale ] || continue
    sa_from=in-progress; sa_slug=ready
    [ "$sa_kind" = waiting ] && sa_slug=waiting-on-owner
    [ "$sa_kind" != approved ] || sa_from=waiting-on-owner
    if [ "$sa_kind" = waiting ]; then
      sa_lines=$(stale_comments_now "$sa_num") || { echo "stale: could not read the comments of #$sa_num just now, so nothing is written for it this time; the next look tries again."; continue; }
      sa_cmts=$(printf '%s\n' "$sa_lines" | awk -v sep="$ASK_NEXT" '{ gsub(/\\n/, "\n"); a[NR] = $0 } END { for (i = NR; i >= 1; i--) printf "%s%s", a[i], (i > 1 ? "\n" sep "\n" : "") }')
      sa_pull=$(stale_pull_now "$sa_pr") || { echo "stale: could not read pull request #$sa_pr just now; #$sa_num is left In progress, and the next look tries again."; continue; }
      if [ "$(printf '%s' "$sa_pull" | cut -f3)" != open ] || [ "$(printf '%s' "$sa_pull" | cut -f4)" != yes ]; then
        echo "stale: pull request #$sa_pr is no longer held, so #$sa_num is left as it is."; continue
      fi
      if [ "$(stale_answered "$sa_lines" "$sa_pr" "$sa_num")" = yes ]; then
        echo "stale: the question on #$sa_num about #$sa_pr was approved, so #$sa_num is left as it is."; continue
      fi
      # Already asked (a look that posted it may have been cut before its State write): no second ask, the State still set (#3876).
      if printf '%s' "$sa_cmts" | grep -qF "$(held_ask_mark "$sa_pr")" && [ "$(stale_ask_old "$sa_num" "$sa_pr")" != yes ]; then
        echo "stale: #$sa_num already carries the question about #$sa_pr, so only its State is set."
        stale_put_state "$sa_num" "$sa_from" "$sa_slug"
        continue
      fi
      # Which of the three it is held for (specs/022-asks): a new or amended design
      # (reads_held, from the pull request's own title), else a stated reason comment
      # (held_reason_category); empty keeps held_ask's plain fallback sentence.
      sa_cat=""
      if command -v reads_held >/dev/null 2>&1 && [ "$(reads_held "$(printf '%s' "$sa_pull" | cut -f1)" '')" = yes ]; then
        sa_cat=design
      elif command -v held_reason_category >/dev/null 2>&1; then
        sa_cat=$(printf '%s\n' "$sa_cmts" | held_reason_category)
      fi
      sa_dir="${here:-}"; [ -f "$sa_dir/app-post-lib.sh" ] || sa_dir=$(dirname "${BASH_SOURCE:-$0}")
      . "$sa_dir/app-post-lib.sh"  # the app posts the question, not the builder's sign-in (#3320)
      app_post_note_text "$sa_num" "$(stale_ask "$sa_pr" "$(printf '%s' "$sa_pull" | cut -f1)" "$(printf '%s' "$sa_pull" | cut -f2)" "$sa_cat")" "the drive" \
        || { echo "stale: could not post the question on #$sa_num; it is left In progress."; continue; }
    fi
    stale_put_state "$sa_num" "$sa_from" "$sa_slug"
  done
}

# stale_facts FACTS STALE: the board facts with each stale issue's State label
# changed, so the rest of the plan reads the board as it now is.
stale_facts() {
  printf '%s\n' "$1" | awk -F'\t' -v OFS='\t' -v stale="$2" '
    BEGIN { n = split(stale, ls, "\n"); for (i = 1; i <= n; i++) { split(ls[i], f, "\t"); if (f[1] == "stale") { to[f[2]] = (f[3] == "waiting" ? "waiting-on-owner" : "ready"); if (f[3] == "approved") appr[f[2]] = 1 } } }
    $1 == "issue" && ($2 in to) {
      m = split($4, a, ","); out = ""
      for (j = 1; j <= m; j++) {
        l = a[j]
        if (tolower(l) ~ /^state: ?in[- ]progress$/ || (($2 in appr) && tolower(l) ~ /^state: ?waiting[- ]on[- ]owner$/)) { l = (l ~ /: /) ? "state: " to[$2] : "state:" to[$2]; if (l ~ /: /) gsub(/-/, " ", l) }
        out = out (out == "" ? "" : ",") l
      }
      $4 = out
    }
    { print }'
}

# stale_snapshot SNAPSHOT STALE: the plan's snapshot with each stale issue's state changed.
stale_snapshot() {
  printf '%s\n' "$1" | awk -F'\t' -v OFS='\t' -v stale="$2" '
    BEGIN { n = split(stale, ls, "\n"); for (i = 1; i <= n; i++) { split(ls[i], f, "\t"); if (f[1] == "stale") { to[f[2]] = (f[3] == "waiting" ? "waiting-on-owner" : "ready"); if (f[3] == "approved") appr[f[2]] = 1 } } }
    $1 == "issue" && ($2 in to) && ($4 == "in-progress" || (($2 in appr) && $4 == "waiting-on-owner")) { $4 = to[$2] }
    { print }'
}

# carried_holds FACTS PULLS: a Ready issue that an open pull request already
# closes is never started again (a second agent would do work the pull request
# carries), whether the pull request is held for the owner or a member of the
# queue's running batch. One hold line per such issue, in the shape of
# bundle-lib's hold_reasons: hold<TAB>NUMBER<TAB>TITLE<TAB>WHY. PULLS are
# NUMBER<TAB>HELD<TAB>CLOSES, as stale_lines reads them. SENT_BACK (third
# argument, space separated, sent_back_issues' output): a Ready issue whose held
# pull request the builder answered or sent back is the agent's turn, so it gets
# no hold line and is planned like any ready issue (#3460).
carried_holds() {
  ch_us=$(printf '\037')
  printf '%s\n' "$1" | tr -d '\r' | tr '\t' '\037' | while IFS="$ch_us" read -r ch_kind ch_num ch_title ch_labels ch_rest; do
    [ "$ch_kind" = issue ] || continue
    if command -v labels_facts >/dev/null 2>&1; then labels_facts "$ch_labels"; else lf_state=$(state_of_labels "$ch_labels"); fi; [ "$lf_state" = ready ] || continue  # no process an issue where labels-lib.sh is loaded (#3876)
    # A Closes or "Part of #N: ..." line ($4, pull_part_row) holds an issue; a bare Refs holds nothing (#2269, #6321).
    pull_closing "$2" "$ch_num"; [ "$pc_found" = yes ] || { pull_closing "${4:-}" "$ch_num"; [ "$pc_found" = yes ] || continue; }
    ch_pr=$pc_pr; ch_held=$pc_held
    case " ${3:-} " in *" $ch_num "*) [ "$ch_held" != yes ] || continue ;; esac
    if [ "$ch_held" = yes ]; then ch_why="Its pull request (#$ch_pr) is held for your read; no agent is started on it"
    else ch_why="Its pull request (#$ch_pr) is already open and carries it; no agent is started on it"; fi
    printf 'hold\t%s\t%s\t%s\n' "$ch_num" "$ch_title" "$ch_why"
  done
}

# pull_closing PULLS N [HELD]: the first of PULLS ("NUMBER<TAB>HELD<TAB>CLOSES" lines) whose Closes list holds issue N, held
# for the builder when HELD is given, left in pc_pr and pc_held with pc_found=yes; no process started (#3876).
pc_t=$(printf '\t')
pull_closing() {
  pc_found=no
  while IFS= read -r pc_l; do
    case "$pc_l" in *"$pc_t"*"$pc_t"*) ;; *) continue ;; esac
    pc_pr=${pc_l%%"$pc_t"*}; pc_r=${pc_l#*"$pc_t"}; pc_held=${pc_r%%"$pc_t"*}; pc_c=${pc_r#*"$pc_t"}; pc_c=${pc_c%%"$pc_t"*}
    [ -z "${3:-}" ] || [ "$pc_held" = yes ] || continue
    case ",$pc_c," in *",$2,"*) pc_found=yes; return 0 ;; esac
  done <<EOF_PULL_CLOSING
$1
EOF_PULL_CLOSING
  pc_pr=""; pc_held=""; return 0
}

# pull_link_row LIST_LINE: the open pull request the plan reads from REST as one
# line of fields separated by the unit separator (number, branch, head sha,
# labels, its "Queue: hold" line, the issue numbers it closes), as
# NUMBER<TAB>HELD<TAB>CLOSES. The separator is not whitespace to read, so a
# pull request with no hold line or no labels keeps its empty field instead of
# having its Closes numbers shifted into it (the drive once called the issues
# of two open pull requests stale for that).
pull_link_row() {
  pl_us=$(printf '\037')
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$pl_us" read -r pl_num pl_ref pl_sha pl_labels pl_hold pl_closes pl_refs; do
    [ -n "$pl_num" ] || continue
    # No field for issues it only refers to (Refs, Part of): the drive reads Closes alone (#2269).
    held_by "$pl_labels" "$pl_hold" >/dev/null; printf '%s\t%s\t%s\n' "$pl_num" "$hb" "$pl_closes"
  done
}

# sent_back_issues FACTS PULLS: the Ready issues (space separated) that a pull
# request held for the builder's read closes and whose newest comment is the
# builder's answer (answer_leads, left-lib.sh): they asked for changes or sent
# their answers, so the change is the agent's turn again, never a paused Ready
# row. REST, one comments read per such issue, at most PLAN_SENT_BACK_READS (20).
sent_back_issues() {
  sb_us=$(printf '\037'); sb_n=0
  for sb_num in $(printf '%s\n' "$1" | tr -d '\r' | tr '\t' "$sb_us" | while IFS="$sb_us" read -r sb_kind sb_i sb_title sb_labels sb_rest; do
    [ "$sb_kind" = issue ] || continue
    if command -v labels_facts >/dev/null 2>&1; then labels_facts "$sb_labels"; else lf_state=$(state_of_labels "$sb_labels"); fi; [ "$lf_state" = ready ] || continue
    pull_closing "$2" "$sb_i" held; [ "$pc_found" != yes ] || printf '%s\n' "$sb_i"
  done); do
    [ "$sb_n" -lt "${PLAN_SENT_BACK_READS:-20}" ] || break
    sb_n=$((sb_n + 1))
    sb_c=$(gh api "repos/{owner}/{repo}/issues/$sb_num/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | gsub("\n"; "\n")' 2>/dev/null)
    if [ "$(answer_leads "$sb_c")" = yes ]; then printf '%s ' "$sb_num"; fi
  done
  return 0
}

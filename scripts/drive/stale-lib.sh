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

# stale_judge HAS_PULL HELD LAST_TOUCH NOW [HOURS]
# running, ready or waiting. LAST_TOUCH and NOW are epoch seconds; with no
# LAST_TOUCH the issue is left running (it is never set right on a guess).
stale_judge() {
  if [ "$2" = yes ]; then echo waiting; return 0; fi
  if [ "$1" = yes ]; then echo running; return 0; fi
  if [ -z "$3" ] || [ $(( $4 - $3 )) -lt $(( ${5:-2} * 3600 )) ]; then echo running; return 0; fi
  echo ready
}

# stale_epoch ISO: seconds since the epoch for a UTC timestamp, or nothing.
stale_epoch() {
  [ -n "$1" ] || return 0
  date -u -d "$1" +%s 2>/dev/null || date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null || true
}

# stale_lines FACTS PULLS BRANCHES NOW [HOURS [UNITS]]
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
stale_lines() {
  # Tab is whitespace to read, which collapses an empty field and shifts the
  # rest left; the unit separator is not, so an empty field stays empty.
  sl_tab=$(printf '\037')
  sl_asked=""
  printf '%s\n' "$1" | tr -d '\r' | tr '\t' '\037' | while IFS="$sl_tab" read -r sl_kind sl_num sl_title sl_labels sl_updated sl_rest; do
    [ "$sl_kind" = issue ] || continue
    if command -v labels_facts >/dev/null 2>&1; then labels_facts "$sl_labels"; sl_st=$lf_state; else sl_st=$(state_of_labels "$sl_labels"); fi  # no process started for an issue that is not In progress (#1794)
    [ "$sl_st" = in-progress ] || continue
    sl_members=$(printf '%s\n' "${6:-}" | awk -F'\t' -v n="$sl_num" '{ k = split($2, a, " "); for (i = 1; i <= k; i++) if (a[i] == n) { print $2; exit } }')
    sl_inunit=yes; [ -n "$sl_members" ] || { sl_members=$sl_num; sl_inunit=no; }
    sl_unitpr=$(printf '%s\n' "${6:-}" | awk -F'\t' -v n="$sl_num" '$1 != "" { k = split($2, a, " "); for (i = 1; i <= k; i++) if (a[i] == n) { print $1; exit } }')
    sl_has=no; sl_held=no; sl_pr=""; sl_touch=""
    for sl_m in $sl_members; do
      sl_pull=$(printf '%s\n' "$2" | awk -F'\t' -v n="$sl_m" '{ k = split($3, a, ","); for (i = 1; i <= k; i++) if (a[i] == n) { print $1 "\t" $2; next } }')
      if [ -n "$sl_pull" ]; then
        sl_has=yes
        [ -n "$sl_pr" ] || sl_pr=$(printf '%s\n' "$sl_pull" | head -n 1 | cut -f1)
        if printf '%s\n' "$sl_pull" | cut -f2 | grep -qx yes; then sl_held=yes; sl_pr=$(printf '%s\n' "$sl_pull" | awk -F'\t' '$2 == "yes" { print $1; exit }'); fi
      fi
      sl_up=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v n="$sl_m" '$1 == "issue" && $2 == n { print $5; exit }')
      sl_t=$(stale_epoch "$sl_up")
      if [ -n "$sl_t" ] && { [ -z "$sl_touch" ] || [ "$sl_t" -gt "$sl_touch" ]; }; then sl_touch=$sl_t; fi
      sl_b=$(printf '%s\n' "$3" | awk -F'\t' -v n="$sl_m" '$1 + 0 > m && $2 ~ ("(^|[^0-9])" n "([^0-9]|$)") { m = $1 + 0 } END { if (m > 0) print m }')
      if [ -n "$sl_b" ] && { [ -z "$sl_touch" ] || [ "$sl_b" -gt "$sl_touch" ]; }; then sl_touch=$sl_b; fi
    done
    # The hold's ask belongs on the issue the held pull request closes, never on another issue of its unit or one it only names.
    if [ "$sl_held" = yes ] && ! printf '%s\n' "$2" | awk -F'\t' -v p="$sl_pr" -v n="$sl_num" '$1 == p { k = split($3, a, ","); for (i = 1; i <= k; i++) if (a[i] == n) f = 1 } END { exit !f }'; then sl_held=no; fi
    # The unit's own open pull request, whatever its body calls the issue.
    if [ "$sl_has" = no ] && [ -n "$sl_unitpr" ] && printf '%s\n' "$2" | cut -f1 | grep -qx "$sl_unitpr"; then sl_has=yes; sl_pr=$sl_unitpr; fi
    # An issue of a unit the round was published as started with is touched from that moment: its agent is on it.
    if [ "$sl_inunit" = yes ] && [ -n "${7:-}" ] && { [ -z "$sl_touch" ] || [ "$7" -gt "$sl_touch" ]; }; then sl_touch=$7; fi
    if [ "$sl_inunit" = yes ] && [ -n "${7:-}" ] && [ $(( $4 - $7 )) -lt $(( ${5:-2} * 3600 )) ]; then sl_held=no; fi
    # A unit whose own pull request is no longer open has landed (merged or closed): an issue it did not name is not worked on, however recently a closing note touched it, so it goes back to Ready now.
    if [ "$sl_inunit" = yes ] && [ "$sl_has" = no ] && [ -n "$sl_unitpr" ]; then
      printf 'stale\t%s\tready\t\t%s\tlanded\n' "$sl_num" "$sl_title"; continue
    fi
    # A unit with no pull request open for any of its issues, some of which have already left In progress (the queue put them back, or they closed), is a unit whose change merged and left this one out: nobody is on it, whatever touched it last. The round's own publish and a closing note are not someone at work, so the wait is only the minutes a start takes.
    if [ "$sl_inunit" = yes ] && [ "$sl_has" = no ] && [ -n "${7:-}" ] && [ $(( $4 - $7 )) -ge "${STALE_START_GRACE:-900}" ]; then
      sl_gone=no
      for sl_m in $sl_members; do
        sl_ms=$(printf '%s
' "$1" | tr -d '\r' | awk -F'	' -v n="$sl_m" '$1 == "issue" && $2 == n { print $4; exit }')
        if [ -z "$sl_ms" ] || [ "$(state_of_labels "$sl_ms")" != in-progress ]; then sl_gone=yes; fi
      done
      if [ "$sl_gone" = yes ]; then printf 'stale	%s	ready		%s	landed
' "$sl_num" "$sl_title"; continue; fi
    fi
    case "$(stale_judge "$sl_has" "$sl_held" "$sl_touch" "$4" "${5:-2}")" in
      ready) printf 'stale\t%s\tready\t\t%s\n' "$sl_num" "$sl_title" ;;
      waiting)
        # One held pull request, one ask: the issues after the first one it closes stay as they are.
        case " $sl_asked " in
          *" $sl_pr "*) ;;
          *) sl_asked="$sl_asked $sl_pr"; printf 'stale\t%s\twaiting\t%s\t%s\n' "$sl_num" "$sl_pr" "$sl_title" ;;
        esac ;;
    esac
  done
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

# stale_ask PULL TITLE URL [CATEGORY]: the comment that goes on the issue a
# pull request held for the owner closes: held_ask, from the project's
# ask-lib.sh, which names what is held as a link and offers Approve it or
# Ask for changes. CATEGORY, passed through to held_ask, is which of the
# three the hold is, when stale_apply could tell.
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
      if printf '%s' "$sa_cmts" | grep -qF "$(held_ask_mark "$sa_pr")"; then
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
    # Only a Closes line holds an issue; a pull request that says Part of or Refs holds nothing (#2269).
    pull_closing "$2" "$ch_num"; [ "$pc_found" = yes ] || continue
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

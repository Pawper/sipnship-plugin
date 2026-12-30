#!/bin/sh
# Lines of a proposal that contradict a hold already on it. Sourced by plan.sh. Pure.

# plan_hold_read_or KEPT COMMAND FACTS (#6189): a hold that decides whether an issue may start at all is not dropped by a
# look short of time: COMMAND FACTS while there is time, else KEPT FACTS, what an earlier look read, with no call.
plan_hold_read_or() {
  if [ "$(plan_time_short "$(plan_elapsed)" "$(plan_soft_deadline)")" = yes ]; then "$1" "$3"; else "$2" "$3"; fi
}

# not_before_holds FACTS DATES TODAY (#5310): the hold line for each Ready issue of FACTS (board-now.sh's lines) that
# says it is not to start before a day still ahead. DATES are "NUMBER<TAB>YYYY-MM-DD<TAB>AS WRITTEN[<TAB>note]" lines,
# "note" where an agent gave the date as it released (#6189); the latest day of an issue counts. TODAY is the owner's
# local day, YYYY-MM-DD. On the day itself the issue is planned like any other. Pure.
not_before_holds() {
  printf '%s\n' "$1" | tr -d '\r' | NB_DATES=$2 awk -F'\t' -v today="$3" '
    BEGIN { n = split(ENVIRON["NB_DATES"], a, "\n")
      for (i = 1; i <= n; i++) {
        split("", f); split(a[i], f, "\t"); sub(/\r$/, "", f[3]); sub(/\r$/, "", f[4])
        if (f[2] ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ && f[2] "" > today "" && f[2] "" > day[f[1]] "") {
          day[f[1]] = f[2]; said[f[1]] = f[3]; from[f[1]] = (f[4] == "note") ? "the agent that was started on it said" : "the issue says" } } }
    $1 == "issue" && ($2 in said) && ("," $4 ",") ~ /,(state: ?)?ready,/ { printf "hold\t%s\t%s\tNot to start before %s, as %s\n", $2, $3, said[$2], from[$2] }'
}

# not_before_kept_holds FACTS: not_before_holds from the dates an earlier look read (PLAN_DATES_KEPT), with no call.
not_before_kept_holds() {
  [ -n "${PLAN_DATES_KEPT:-}" ] && [ -f "$PLAN_DATES_KEPT" ] || return 0
  not_before_holds "$1" "$(cat "$PLAN_DATES_KEPT")" "$(date +%Y-%m-%d)"
}

# not_before_note_dates FACTS: DATES lines from the reason an agent gave as it released a Ready issue it could not start
# (#6189): its newest "Nothing was built here:" note, where the first line says "not before", "not to start before" or
# "cannot start before" a date. One search names the open issues with such a note, then one read for each Ready one.
# Only the repository's own people and the app are read. Exit 1 when a read failed.
not_before_note_dates() {
  nn_found=$(gh api "search/issues?q=repo:{owner}/{repo}+is:issue+is:open+in:comments+%22Nothing+was+built+here%22+%22before%22+-label:drive&per_page=50" --jq '.items[].number' 2>/dev/null) || return 1
  nn_ready=" $(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { printf "%s ", $2 }')"
  for nn_n in $(printf '%s' "$nn_found" | tr -d '\r'); do
    case "$nn_ready" in *" $nn_n "*) ;; *) continue ;; esac
    gh api --paginate "repos/{owner}/{repo}/issues/$nn_n/comments?per_page=100" --jq '[.[] | select((.body | startswith("Nothing was built here: ")) and ((.author_association // "" | test("^(OWNER|MEMBER|COLLABORATOR)$")) or .user.login == "sipnship[bot]"))] | last | select(. != null) | .body | split("\n")[0] | capture("([Nn]ot( to start)?|[Cc]an(not|.t) (be )?start(ed)?) before:?[ \t]+(?<w>([A-Za-z]+,?[ \t]+)?)(?<d>[0-9]{4}-[0-9]{2}-[0-9]{2})") | ["'"$nn_n"'", .d, (.w + .d), "note"] | @tsv' 2>/dev/null || return 1
  done
}

# not_before_ready_holds FACTS: not_before_holds from the open issues' own text, read over REST, since the board's
# facts keep only its first 300 characters, and from the reasons agents gave at release. In the text, a line that starts
# "Not before", then an optional weekday, then the date (2026-12-28) is what counts. A board with no Ready issue reads
# nothing. What was read is kept (PLAN_DATES_KEPT); a read that fails holds from what was kept.
not_before_ready_holds() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { f = 1 } END { exit !f }' || return 0
  nb_ok=yes
  nb_dates=$(gh api --paginate "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq '.[] | select(.pull_request == null) | .number as $n | ((.body // "") | gsub("\r"; "") | capture("(^|\n)[ \t>*_-]*[Nn]ot before:?[ \t]+(?<w>([A-Za-z]+,?[ \t]+)?)(?<d>[0-9]{4}-[0-9]{2}-[0-9]{2})")) | [($n | tostring), .d, (.w + .d)] | @tsv' 2>/dev/null) || nb_ok=no
  nb_notes=$(not_before_note_dates "$1") || nb_ok=no
  nb_dates=$(printf '%s\n%s\n' "$nb_dates" "$nb_notes" | sed '/^$/d')
  if [ -n "${PLAN_DATES_KEPT:-}" ]; then
    if [ "$nb_ok" = yes ]; then
      mkdir -p "$(dirname "$PLAN_DATES_KEPT")" 2>/dev/null; printf '%s\n' "$nb_dates" > "$PLAN_DATES_KEPT" 2>/dev/null
    else
      nb_dates=$(printf '%s\n%s\n' "$nb_dates" "$(cat "$PLAN_DATES_KEPT" 2>/dev/null)" | sed '/^$/d')
    fi
  fi
  [ -n "$nb_dates" ] || return 0
  not_before_holds "$1" "$nb_dates" "$(date +%Y-%m-%d)"
}

# loosening_ready_holds FACTS (#6887): the hold line for each Ready issue whose title or opening words ask to loosen what
# an unattended agent run may do (its permissions, allowed commands or safety checks). Auto Drive never approves such work
# for an agent that runs alone: it waits for a session the builder is in. Pure, read from the facts alone.
loosening_ready_holds() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v OFS='\t' '
    $1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ {
      t = tolower($3 " " $6); gsub(/\036/, " ", t)
      if (t ~ /(loosen|widen|relax|broaden|expand|weaken|lift|bypass|disable|remove|skip|turn off|drop)[a-z]* [^.;]{0,60}(permission|allowlist|allow list|safety check|safety rule|guard|sandbox|refusal|deny rule)/ || t ~ /(loosen|widen|relax|broaden)[a-z]* what (an |the |unattended )*(unattended )?agent[a-z ]* (may|can) do/)
        print "hold", $2, $3, "Loosens what an agent may do on its own, so it waits for a session you are in"
    }'
}

# leftover_holds FACTS ROWS (#5865): the hold line for each Ready issue of FACTS an open change names as its leftover: it
# can be built only once that change is in. ROWS are "ISSUE<TAB>PULL<TAB>CLOSES" lines, CLOSES comma separated. Pure.
leftover_holds() {
  printf '%s\n' "$1" | tr -d '\r' | LO_ROWS=$2 awk -F'\t' '
    BEGIN { n = split(ENVIRON["LO_ROWS"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); sub(/\r$/, "", f[3]); if (f[1] != "") { pr[f[1]] = f[2]; cl[f[1]] = f[3] } } }
    $1 == "issue" && ($2 in pr) && ("," $4 ",") ~ /,(state: ?)?ready,/ {
      if (cl[$2] != "") printf "hold\t%s\t%s\tWaits for the change it is left over from to land (pull request #%s) (after: %s)\n", $2, $3, pr[$2], cl[$2]
      else printf "hold\t%s\t%s\tIt is what pull request #%s leaves over, so it starts once that lands\n", $2, $3, pr[$2]
    }'
}

# leftover_ready_holds FACTS: leftover_holds from the "Leftover: #N" lines of the open pull requests, the same list the
# look already read, so inside a look it costs no call. A board with no Ready issue reads nothing.
leftover_ready_holds() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { f = 1 } END { exit !f }' || return 0
  lo_rows=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | .number as $p | (.body // "") as $b | ([$b | scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(",")) as $c | $b | scan("(?i)(?:^|\n)[ \t]*leftover: *#([0-9]+)") | "leftover\t\(.[0])\t\($p)\t\($c)"' 2>/dev/null | tr -d '\r' | sed -n 's/^leftover\t//p')
  [ -z "$lo_rows" ] || leftover_holds "$1" "$lo_rows"
}

# sighting_holds FACTS MARKS (#5323): the hold line for each Ready issue of FACTS whose last sighting line says it only waits to be
# seen happening live. MARKS are "NUMBER<TAB>wait|clear<TAB>TEXT" lines in time order: "wait" for a line "Waiting to be seen live: WHAT",
# "clear" for a later "Seen live", "Failed live" or "No longer waiting to be seen live". The last mark of an issue decides.
# "done" (a "Left: nothing" note) and "more" (any other "Left:" note) are a second pair, so an issue whose newest note says
# nothing is left is held too, however many issues are ready (#5332). Pure.
sighting_holds() {
  printf '%s\n' "$1" | tr -d '\r' | SG_MARKS=$2 awk -F'\t' '
    BEGIN { n = split(ENVIRON["SG_MARKS"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); sub(/\r$/, "", f[3]); if (f[2] == "wait") { on[f[1]] = 1; said[f[1]] = f[3] } else if (f[2] == "clear") delete on[f[1]]; else if (f[2] == "done") over[f[1]] = 1; else if (f[2] == "more") delete over[f[1]] } }
    $1 == "issue" && ($2 in over) && ("," $4 ",") ~ /,(state: ?)?ready,/ { printf "hold\t%s\t%s\tIts last note says nothing is left to build, so nothing is started; close it, or write a note saying what is left\n", $2, $3; next }
    $1 == "issue" && ($2 in on) && ("," $4 ",") ~ /,(state: ?)?ready,/ { w = said[$2]; printf "hold\t%s\t%s\tBuilt; only waits to be seen live%s, so nothing is started on it\n", $2, $3, (w == "" ? "" : " (" w ")") }'
}

# sighting_comment_marks SINCE: "NUMBER<TAB>MARK<TAB>TEXT" lines, oldest first, from the comments since SINCE
# (needs sg_jq). The newest comments are read first, for at most PLAN_SIGHTING_SECONDS (30) of the plan's time
# (#5635): sixty days of a busy project's comments are hundreds of pages, and one read of all of them held the plan
# until its own bound. What was read when the time ran out is kept (a stopped read says 124), so the newest marks
# decide. With PLAN_SIGHTING_CACHE naming a file, what was read is kept there with the time its read began, and the
# next look reads only the comments written or edited since (#5702: that one read was half the time of placing the
# ready issues, on every look). A comment read again replaces what was kept of it; a read cut short moves the time on
# only when nothing was kept before. Fails when nothing was read and nothing is kept.
sighting_comment_marks() {
  sm_cache=${PLAN_SIGHTING_CACHE:-}; sm_mark=""; sm_kept=""
  if [ -n "$sm_cache" ] && [ -f "$sm_cache" ]; then
    sm_mark=$(awk -F'\t' 'NR == 1 && $1 == "@" { print $2 }' "$sm_cache")
    # A time older than the window, or none, starts afresh.
    if [ -n "$sm_mark" ] && [ "$(printf '%s\n%s\n' "$1" "$sm_mark" | sort | head -n 1)" = "$1" ]; then
      sm_kept=$(awk -F'\t' -v s="$1" 'NR > 1 && $1 >= s' "$sm_cache")
    else sm_mark=""; fi
  fi
  # The time kept is an hour before this read began: a look may be handed an answer read up to 45 minutes before
  # (look-kept-lib.sh), so nothing written meanwhile is ever passed over.
  sm_from=$(( $(date +%s) - 3600 ))
  sm_began=$(date -u -d "@$sm_from" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$sm_from" +%Y-%m-%dT%H:%M:%SZ)
  # Each line: updated time, the comment, the issue, the mark, its words. Every comment says "seen" first, so one
  # read again drops what was kept of it.
  sm_read=$( ( PLAN_GH_SECONDS=${PLAN_SIGHTING_SECONDS:-30}; gh api --paginate "repos/{owner}/{repo}/issues/comments?since=${sm_mark:-$1}&sort=updated&direction=desc&per_page=100" --jq ".[] | .updated_at as \$u | (.id | tostring) as \$i | (.issue_url | sub(\".*/\"; \"\")) as \$n | ([\"seen\", \"\"], ($sg_jq)) | [\$u, \$i, \$n] + . | @tsv" 2>/dev/null ) ); sm_rc=$?
  if [ "$sm_rc" != 0 ] && [ "$sm_rc" != 124 ]; then [ -n "$sm_mark" ] || return 1; sm_read=""; fi
  sm_all=$( { printf '%s\n' "$sm_read" | tr -d '\r'; echo "@kept"; printf '%s\n' "$sm_kept"; } | awk -F'\t' '
    $0 == "@kept" { kept = 1; next }
    NF < 4 { next }
    !kept { again[$2] = 1; if ($4 != "seen") print; next }
    !($2 in again)' | sort -s -t "$(printf '\t')" -k1,1 -k2,2n)  # by time, then the comment's number, which only grows
  if [ -n "$sm_cache" ]; then
    [ "$sm_rc" = 0 ] || { [ "$sm_rc" = 124 ] && [ -z "$sm_mark" ]; } || sm_began=$sm_mark
    mkdir -p "$(dirname "$sm_cache")" 2>/dev/null
    { printf '@\t%s\n' "$sm_began"; printf '%s\n' "$sm_all" | sed '/^$/d'; } > "$sm_cache" 2>/dev/null || true
  fi
  printf '%s\n' "$sm_all" | cut -f3-
}

# sighting_kept_holds FACTS (#6814): sighting_holds from the bodies and comment marks an earlier look kept (PLAN_SIGHTING_BODY_KEPT
# and PLAN_SIGHTING_CACHE), with no call, for a look short of time or a read that failed. Nothing kept holds nothing.
sighting_kept_holds() {
  sk_marks=$( { [ -z "${PLAN_SIGHTING_BODY_KEPT:-}" ] || cat "$PLAN_SIGHTING_BODY_KEPT" 2>/dev/null; [ -z "${PLAN_SIGHTING_CACHE:-}" ] || awk -F'\t' '$1 != "@"' "$PLAN_SIGHTING_CACHE" 2>/dev/null | sort -s -t "$(printf '\t')" -k1,1 -k2,2n | cut -f3-; } | tr -d '\r' | sed '/^$/d')
  [ -n "$sk_marks" ] || return 0
  sighting_holds "$1" "$sk_marks"
}

# sighting_ready_holds FACTS: sighting_holds from the open issues' bodies and their comments of the last 60 days, read over REST.
# A read that fails, or a board with no Ready issue, holds nothing.
sighting_ready_holds() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { f = 1 } END { exit !f }' || return 0
  sg_jq='(.body // "") | gsub("\r"; "") | split("\n")[] | gsub("^[ \t>*_-]+"; "") | if test("^[Ww]aiting to be seen live:?") then ["wait", (sub("^[Ww]aiting to be seen live:?[ \t]*"; "") | .[0:80])] elif test("^([Ss]een live|[Ff]ailed live|[Nn]o longer waiting to be seen live)") then ["clear", ""] elif test("^Left:[ \t]*nothing( left( to build)?| to build)?[. ]*([|]|$)"; "i") then ["done", ""] elif test("^Left:[ \t]*[^| \t]") then ["more", ""] else empty end'
  sg_body=$(gh api --paginate "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq ".[] | select(.pull_request == null) | .number as \$n | $sg_jq | [(\$n | tostring)] + . | @tsv" 2>/dev/null) || { sighting_kept_holds "$1"; return 0; }
  if [ -n "${PLAN_SIGHTING_BODY_KEPT:-}" ]; then mkdir -p "$(dirname "$PLAN_SIGHTING_BODY_KEPT")" 2>/dev/null; printf '%s\n' "$sg_body" > "$PLAN_SIGHTING_BODY_KEPT" 2>/dev/null; fi  # kept for a look short of time (#6814)
  sg_since=$(date -u -d '60 days ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-60d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || sg_since=""
  sg_comments=""
  if [ -n "$sg_since" ]; then sg_comments=$(sighting_comment_marks "$sg_since") || return 0; fi
  sg_marks=$(printf '%s\n%s\n' "$sg_body" "$sg_comments" | sed '/^$/d')
  [ -n "$sg_marks" ] || return 0
  sighting_holds "$1" "$sg_marks"
}

# drop_asks_for_after_holds ROUND
# An issue that names what it comes after, where that still waits, is a "hold N ... (after: M)"
# line and is never also an "ask-owner N": its words that look like a decision belong to the issue
# it follows, and a question put to the builder about it would carry no decision (#1875).
drop_asks_for_after_holds() {
  printf '%s\n' "$1" | awk -F'\t' '
    { line[++n] = $0 }
    /^hold [0-9]+/ && /\(after: [0-9]+\)/ { h = $1; sub(/^hold /, "", h); sub(/ .*/, "", h); held[h] = 1 }
    END {
      for (i = 1; i <= n; i++) {
        if (line[i] ~ /^ask-owner [0-9]+/) { a = line[i]; sub(/^ask-owner /, "", a); sub(/[ \t].*/, "", a); if (a in held) continue }
        print line[i]
      }
    }'
}

# hold_for_publish_view AREAS UNITS COMMENTS SNAPSHOT RUN_UNITS TITLES
# The plan frees a running unit that evidence says nobody is on (RUN_UNITS leaves it out), but
# publish-round.sh reads "running" from the round's comments and the In progress labels alone, and
# refuses a unit in the area of any unit it counts. So that the round still publishes, a unit publish
# counts and the plan did not is read once more as running, and a ready unit in its area becomes a
# hold behind it rather than a proposal publish refuses (#2710). SNAPSHOT is the plan's snapshot
# lines; every issue it shows In progress counts, as the label does for publish.
hold_for_publish_view() {
  hp_inprog=$(printf '%s\n' "$4" | awk -F'\t' '$1 == "issue" && $4 == "in-progress" { print $2 }')
  hp_extra=$(printf '%s\n' "$(running_units "$3" "$hp_inprog")" | awk -v have="$(printf '%s\n' "$5" | tr '\n' '~')" '
    BEGIN { n = split(have, a, "~"); for (i = 1; i <= n; i++) if (a[i] != "") seen[a[i]] = 1 }
    NF && !($0 in seen)')
  if [ -z "$hp_extra" ]; then printf '%s\n' "$2"; else area_units "$1" "$2" "$hp_extra" "$6"; fi
}

# done_holds FACTS DONE AT FALLBACK (#5272): a dispatch the approval would drop as already done (DONE is
# .scratch/drive/done.tsv, one exact goal line each, done-lib.sh) is never proposed again while its issue is as it was.
# AT is "NUMBER<TAB>WHEN" lines, the UTC time goal-done.sh recorded each issue of a dispatch done; FALLBACK is the time
# for an issue with none (the record's own file time). For each Ready issue a done dispatch line names, one line:
#   hold<TAB>N<TAB>TITLE<TAB>WHY    the issue has not changed since: held, so it takes no place in the round
#   forget<TAB>LINE                 an issue it names has changed since (its updated time is later): the record goes
# An issue that is not Ready (closed, at work) is left to its own lines. Pure.
done_holds() {
  { printf '%s\n' "$2" | tr -d '\r' | sed 's/^/D\t/'; printf '%s\n' "$3" | tr -d '\r' | sed 's/^/A\t/'; printf '%s\n' "$1" | tr -d '\r' | sed 's/^/F\t/'; } | awk -F'\t' -v fallback="$4" '
    $1 == "A" && $2 ~ /^[0-9]+$/ { if ($3 > at[$2]) at[$2] = $3; next }
    $1 == "F" && $2 == "issue" { if (("," $5 ",") ~ /,(state: ?)?ready,/) { ready[$3] = 1; title[$3] = $4; upd[$3] = $6 }; next }
    $1 == "D" && $2 ~ /^dispatch [0-9]/ { line[++n] = substr($0, 3) }
    END {
      for (i = 1; i <= n; i++) {
        s = line[i]; sub(/^dispatch /, "", s); sub(/\t.*/, "", s); k = split(s, nums, " ")
        changed = 0; named = ""
        for (j = 1; j <= k; j++) {
          m = nums[j]; if (m !~ /^[0-9]+$/) break  # the numbers lead; a title follows them
          if (!(m in ready)) continue
          w = (m in at) ? at[m] : fallback
          if (w != "" && upd[m] > w) changed = 1
          named = named " " m
        }
        if (named == "") continue
        if (changed) { print "forget\t" line[i]; continue }
        k = split(substr(named, 2), held, " ")
        for (j = 1; j <= k; j++) if (!(held[j] in said)) { said[held[j]] = 1; printf "hold\t%s\t%s\tAn agent was already sent for it and found nothing to start; it is proposed again when the issue changes\n", held[j], title[held[j]] }
      }
    }'
}

# done_ready_holds FACTS: done_holds from .scratch/drive/done.tsv and done-at.tsv, its hold lines printed. A record whose
# issue has changed since is taken out of done.tsv, so the approval no longer drops the dispatch the plan now proposes;
# a dry run (PLAN_PUBLISH=no) changes no file.
done_ready_holds() {
  [ -s .scratch/drive/done.tsv ] || return 0
  dr_fallback=$(date -u -r .scratch/drive/done.tsv +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || dr_fallback=""
  dr_out=$(done_holds "$1" "$(cat .scratch/drive/done.tsv)" "$(cat .scratch/drive/done-at.tsv 2>/dev/null)" "$dr_fallback")
  printf '%s\n' "$dr_out" | awk -F'\t' '$1 == "hold"'
  dr_forget=$(printf '%s\n' "$dr_out" | awk -F'\t' '$1 == "forget" { print substr($0, 8) }')
  if [ -n "$dr_forget" ] && [ "${PLAN_PUBLISH:-yes}" != no ]; then
    tr -d '\r' < .scratch/drive/done.tsv | DR_GONE=$dr_forget awk 'BEGIN { n = split(ENVIRON["DR_GONE"], a, "\n"); for (i = 1; i <= n; i++) drop[a[i]] = 1 } !($0 in drop)' > .scratch/drive/done.tsv.new && mv .scratch/drive/done.tsv.new .scratch/drive/done.tsv
  fi
  return 0
}

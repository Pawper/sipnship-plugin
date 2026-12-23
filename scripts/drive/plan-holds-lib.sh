#!/bin/sh
# Lines of a proposal that contradict a hold already on it. Sourced by plan.sh. Pure.

# not_before_holds FACTS DATES TODAY (#5310): the hold line for each Ready issue of FACTS (board-now.sh's lines) that
# says it is not to start before a day still ahead. DATES are "NUMBER<TAB>YYYY-MM-DD<TAB>AS WRITTEN" lines; TODAY is
# the owner's local day, YYYY-MM-DD. On the day itself the issue is planned like any other. Pure.
not_before_holds() {
  printf '%s\n' "$1" | tr -d '\r' | NB_DATES=$2 awk -F'\t' -v today="$3" '
    BEGIN { n = split(ENVIRON["NB_DATES"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); sub(/\r$/, "", f[3]); if (f[2] ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ && f[2] "" > today "") { day[f[1]] = f[2]; said[f[1]] = f[3] } } }
    $1 == "issue" && ($2 in day) && ("," $4 ",") ~ /,(state: ?)?ready,/ { printf "hold\t%s\t%s\tNot to start before %s, as the issue says\n", $2, $3, said[$2] }'
}

# not_before_ready_holds FACTS: not_before_holds from the open issues' own text, read over REST, since the board's
# facts keep only its first 300 characters. A line of the text that starts "Not before", then an optional weekday, then
# the date (2026-12-28) is what counts. A board with no Ready issue reads nothing, and a read that fails holds nothing.
not_before_ready_holds() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { f = 1 } END { exit !f }' || return 0
  nb_dates=$(gh api --paginate "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq '.[] | select(.pull_request == null) | .number as $n | ((.body // "") | gsub("\r"; "") | capture("(^|\n)[ \t>*_-]*[Nn]ot before:?[ \t]+(?<w>([A-Za-z]+,?[ \t]+)?)(?<d>[0-9]{4}-[0-9]{2}-[0-9]{2})")) | [($n | tostring), .d, (.w + .d)] | @tsv' 2>/dev/null) || return 0
  [ -n "$nb_dates" ] || return 0
  not_before_holds "$1" "$nb_dates" "$(date +%Y-%m-%d)"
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

# sighting_ready_holds FACTS: sighting_holds from the open issues' bodies and their comments of the last 60 days, read over REST.
# A read that fails, or a board with no Ready issue, holds nothing.
sighting_ready_holds() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { f = 1 } END { exit !f }' || return 0
  sg_jq='(.body // "") | gsub("\r"; "") | split("\n")[] | gsub("^[ \t>*_-]+"; "") | if test("^[Ww]aiting to be seen live:?") then ["wait", (sub("^[Ww]aiting to be seen live:?[ \t]*"; "") | .[0:80])] elif test("^([Ss]een live|[Ff]ailed live|[Nn]o longer waiting to be seen live)") then ["clear", ""] elif test("^Left:[ \t]*nothing( left( to build)?| to build)?[. ]*([|]|$)"; "i") then ["done", ""] elif test("^Left:[ \t]*[^| \t]") then ["more", ""] else empty end'
  sg_body=$(gh api --paginate "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq ".[] | select(.pull_request == null) | .number as \$n | $sg_jq | [(\$n | tostring)] + . | @tsv" 2>/dev/null) || return 0
  sg_since=$(date -u -d '60 days ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-60d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || sg_since=""
  sg_comments=""
  if [ -n "$sg_since" ]; then
    # The newest comments first, for at most PLAN_SIGHTING_SECONDS (30) of the plan's time (#5635): sixty days of a busy
    # project's comments are hundreds of pages, and one read of all of them held the plan until its own bound. What was
    # read when the time ran out is kept (a stopped read says 124), put back in time order, so the newest marks decide.
    sg_comments=$( ( PLAN_GH_SECONDS=${PLAN_SIGHTING_SECONDS:-30}; gh api --paginate "repos/{owner}/{repo}/issues/comments?since=$sg_since&sort=updated&direction=desc&per_page=100" --jq ".[] | .updated_at as \$u | (.issue_url | sub(\".*/\"; \"\")) as \$n | $sg_jq | [\$u, \$n] + . | @tsv" 2>/dev/null ) ); sg_rc=$?
    [ "$sg_rc" = 0 ] || [ "$sg_rc" = 124 ] || return 0
    sg_comments=$(printf '%s\n' "$sg_comments" | sort -s -t "$(printf '\t')" -k1,1 | cut -f2-)
  fi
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

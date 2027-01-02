#!/bin/sh
# The plan's use of the leftovers helpers (#5160): paused changes sent back with findings as units, and the notes a start
# the builder asked for, or a mended change, is owed. Sourced by plan.sh after asked-lib.sh, fix-side-lib.sh and
# app-post-lib.sh.

# plan_findings_read HERE PR_LIST: fix-owed.sh's read of the paused changes ("fix-findings N: WORDS", "mended N"), run
# only when the plan's pull request list (number, branch, head, labels, ...) holds a paused one.
plan_findings_read() {
  printf '%s\n' "$2" | awk -F'\037' 'tolower("," $4 ",") ~ /,queue:paused,/ { y = 1 } END { exit !y }' || return 0
  sh "${PLAN_FIX_OWED:-$1/fix-owed.sh}" --findings 2>/dev/null | tr -d '\r'
}

# plan_closed_by PR_LIST PR: the first issue the pull request closes, or nothing.
plan_closed_by() {
  printf '%s\n' "$1" | awk -F'\037' -v n="$2" '$1 == n { split($6, c, ","); print c[1]; exit }'
}

# plan_findings_units SAID PR_LIST FACTS: one findings_unit for each "fix-findings" line of SAID, under the issue its
# change closes, with the change's own files.
plan_findings_units() {
  printf '%s\n' "$1" | while IFS= read -r pf_line; do
    case "$pf_line" in "fix-findings "[0-9]*": "*) ;; *) continue ;; esac
    pf_pr=${pf_line#fix-findings }; pf_pr=${pf_pr%%:*}
    pf_issue=$(plan_closed_by "$2" "$pf_pr"); [ -n "$pf_issue" ] || continue
    pf_title=$(printf '%s\n' "$3" | awk -F'\t' -v n="$pf_issue" '$1 == "issue" && $2 == n { print $3; exit }')
    [ -n "$pf_title" ] || continue
    pf_files=$(gh api "repos/{owner}/{repo}/pulls/$pf_pr/files?per_page=100" --jq '.[].filename' 2>/dev/null | tr -d '\r' | tr '\n' ',' | sed 's/,$//')
    findings_unit "fix-findings $pf_issue: ${pf_line#*: }" "$pf_title (sent back with findings)" "$pf_files"
  done
}

# plan_without_holds LINES NUMBERS: LINES less the hold lines of NUMBERS, in either of the plan's shapes
# ("hold<TAB>N<TAB>..." and "hold N<TAB>...").
plan_without_holds() {
  printf '%s\n' "$1" | awk -F'\t' -v f=" $2 " '
    $1 == "hold" && index(f, " " $2 " ") { next }
    $1 ~ /^hold [0-9]+$/ && index(f, " " substr($1, 6) " ") { next }
    { print }'
}

# plan_freed COMMENTS FACTS REASONS: "N<TAB>TITLE<TAB>AFTER" for each issue the builder asked to start that the last
# published round held as "Waits for "AFTER" to land", now that nothing it named is open and no hold names it.
plan_freed() {
  printf '%s\n' "$1" | tr -d '\r' | PF_FACTS=$2 PF_REASONS=$3 awk -F'\t' '
    function unescape(t,   o, c) { o = ""; while (t != "") { c = substr(t, 1, 1); if (c == "\\" && length(t) > 1) { o = o substr(t, 2, 1); t = substr(t, 3) } else { o = o c; t = substr(t, 2) } } return o }
    $3 ~ /^Queue request: start-(now|next) #[1-9][0-9]* by / { n = $3; sub(/^[^#]*#/, "", n); sub(/ .*/, "", n); asked[n] = 1 }
    $3 ~ /^Queue answer: start-next #[0-9]+: cancelled/ { n = $3; sub(/^[^#]*#/, "", n); sub(/:.*/, "", n); delete asked[n] }
    index($0, "sipnship-proposal {\"status\":") { last = $0 }
    END {
      n = split(ENVIRON["PF_FACTS"], L, "\n")
      for (i = 1; i <= n; i++) { split(L[i], f, "\t"); if (f[1] == "issue") { open[f[2]] = 1; title[f[2]] = f[3]; if (("," f[4] ",") ~ /,(state: ?)?ready,/) ready[f[2]] = 1 } }
      n = split(ENVIRON["PF_REASONS"], L, "\n")
      for (i = 1; i <= n; i++) { split(L[i], f, "\t"); if (f[1] == "hold") held[f[2]] = 1 }
      k = split(last, part, /\{"issues":\[/)
      for (p = 2; p <= k; p++) {
        s = part[p]; iss = s; sub(/\].*/, "", iss)
        if (!match(s, /"why":"([^"\\]|\\.)*"/)) continue
        why = unescape(substr(s, RSTART + 7, RLENGTH - 8))
        if (!match(why, /^Waits for ".*" to land/)) continue
        after = substr(why, 12, RLENGTH - 20)
        if (!match(s, /"waitsOn":\[[0-9][0-9,]*\]/)) continue
        m = split(substr(s, RSTART + 11, RLENGTH - 12), w, ","); live = 0
        for (i = 1; i <= m; i++) if (w[i] in open) live = 1
        if (live) continue
        m = split(iss, is, ",")
        for (i = 1; i <= m; i++) if ((is[i] in asked) && (is[i] in ready) && !(is[i] in held)) print is[i] "\t" title[is[i]] "\t" after
      }
    }'
}

# plan_unstartable COMMENTS FACTS: "N<TAB>WHY" for each issue a "Start this next" still waits on (no later answer) that is
# open but set aside, parked or waiting, so no round can place it. WHY is plain words, with no number.
plan_unstartable() {
  printf '%s\n' "$1" | tr -d '\r' | PU_FACTS=$2 awk -F'\t' '
    $3 ~ /^Queue answer: start-next #[0-9]+: / { n = $3; sub(/^[^#]*#/, "", n); sub(/:.*/, "", n); delete asked[n]; next }
    $3 ~ /^Queue request: start-next #[1-9][0-9]* by [A-Za-z0-9][A-Za-z0-9-]*(: .*)?$/ {
      split($3, w, " "); n = w[4]; who = w[6]; sub(/^#/, "", n); sub(/:$/, "", who)
      if ($2 != who && $2 !~ /\[bot\]$/) next
      if (!(n in asked)) order[++c] = n; asked[n] = 1
    }
    END {
      m = split(ENVIRON["PU_FACTS"], L, "\n")
      for (i = 1; i <= m; i++) { split(L[i], f, "\t"); if (f[1] == "issue") { open[f[2]] = 1; lab[f[2]] = tolower(f[4]) } }
      for (i = 1; i <= c; i++) {
        n = order[i]; if (!(n in asked) || !(n in open)) continue
        l = "," lab[n] ","; gsub(/state: /, "state:", l); gsub(/ /, "-", l); why = ""
        if (l ~ /,state:blocked,/) why = "it is set aside, and nothing on it says what it needs first"
        else if (l ~ /,state:parked,/) why = "it is parked, so it is not in any round"
        else if (l ~ /,state:waiting-on-(owner|you),/) why = "it is waiting on you for an answer"
        else if (l ~ /,state:waiting-on-service,/) why = "it is waiting on an outside service"
        if (why != "") print n "\t" why
      }
    }'
}

# plan_leftovers_post AUTO COMMENTS FACTS REASONS SAID: posts what is owed, each once, and prints one line for each.
# AUTO is auto_drive_state's word and issue ("off 5"); SAID plan_findings_read's lines.
plan_leftovers_post() {
  case "$1" in on\ *|off\ *) pl_drive=${1#* } ;; *) return 0 ;; esac
  # A Start now held behind a change that must land is answered, naming the change the plan holds it behind.
  for pl_n in $(asked_now "$2"); do
    pl_why=$(not_started_why "$pl_n" "$4"); [ -n "$pl_why" ] || continue
    pl_answer="Queue answer: start-now #$pl_n: not-started: $pl_why"
    ! app_post_log_text "$pl_drive" "$pl_answer" || printf 'answered: %s\n' "$pl_answer"
  done
  pl_tab=$(printf '\t')
  # A start asked for on an issue that is set aside, parked or waiting is answered in words, so the builder hears why it did not start.
  plan_unstartable "$2" "$3" | while IFS="$pl_tab" read -r pl_n pl_why; do
    pl_answer="Queue answer: start-next #$pl_n: not-started: $pl_why"
    ! app_post_log_text "$pl_drive" "$pl_answer" || printf 'answered: %s\n' "$pl_answer"
  done
  plan_freed "$2" "$3" "$4" | while IFS="$pl_tab" read -r pl_n pl_title pl_after; do
    pl_note=$(freed_note "$2" "$pl_n" "$pl_title" "$pl_after" "${1%% *}"); [ -n "$pl_note" ] || continue
    ! app_post_note_text "$pl_drive" "$pl_note" "the drive" || printf '%s\n' "$pl_note" | sed -n '1s/^/freed: /p'
  done
  printf '%s\n' "$5" | while IFS=' ' read -r pl_kind pl_pr; do
    [ "$pl_kind" = mended ] || continue
    pl_who=$(gh api "repos/{owner}/{repo}/issues/$pl_pr/events?per_page=100" --jq '.[] | select(.event == "labeled" and (.label.name | ascii_downcase) == "queue:paused") | .actor.login' 2>/dev/null | tr -d '\r' | tail -n 1)
    case "$pl_who" in ''|*'[bot]') continue ;; esac
    pl_said=$(gh api "repos/{owner}/{repo}/issues/$pl_pr/comments?$(comments_page $pl_pr)" --jq 'reverse | .[] | .body | gsub("[\r\n]+"; " ")' 2>/dev/null) || continue  # not read is never "not told yet"
    pl_note=$(pauser_note "$pl_who" "$pl_pr" "$pl_said"); [ -n "$pl_note" ] || continue
    ! app_post_note_text "$pl_pr" "$pl_note" "the drive" || printf 'told: the change %s was mended, so whoever paused it was told\n' "$pl_pr"
  done
}

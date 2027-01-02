#!/bin/sh
# What a round's note must say so that no proposed unit goes quietly missing (#7147). Sourced by plan.sh, approval.sh
# and publish-round.sh. COMMENTS and BODIES are the drive issue's comments as each caller holds them, each note's hidden
# marker on a line of its own or with the whole note on one line.

# open_pr_heads: each open pull request as its number, a tab, then its branch.
open_pr_heads() {
  gh api --cache 60s "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | "\(.number)\t\(.head.ref)"' 2>/dev/null | tr -d '\r'
}

# marker_units TEXT STATUS: the units of the latest STATUS (started or proposed) marker in TEXT, one
# "ISSUES<TAB>PR" line each, ISSUES comma separated, PR empty when the unit names none.
marker_units() {
  printf '%s\n' "$1" | tr -d '\r' | grep -F "sipnship-proposal {\"status\":\"$2\"" | tail -n 1 | sed 's/.*sipnship-proposal {"status"://; s/"held":.*//' | awk '{
    k = split($0, part, /\{"issues":/)
    for (p = 2; p <= k; p++) {
      u = part[p]; if (!match(u, /^\[[0-9, ]*\]/)) continue
      is = substr(u, 2, RLENGTH - 2); gsub(/ /, "", is)
      pr = ""; if (match(u, /"pr":[0-9]+/)) pr = substr(u, RSTART + 5, RLENGTH - 5)
      print is "\t" pr
    }
  }'
}

# units_in_review COMMENTS DIR
# COMMENTS with the latest started marker giving a pull request to each unit that names none, has an open one on a
# branch named for one of its issues (issue-N or issue-N-*), and has no agent holding a claim on it: a change waiting to
# land, never an agent at work. A pull request that says only "Part of" its issue is found this way. DIR is this folder.
units_in_review() {
  ur_bare=$(marker_units "$1" started | awk -F'\t' '$2 == "" { print $1 }')
  [ -n "$ur_bare" ] || { printf '%s\n' "$1"; return 0; }
  ur_heads=$(open_pr_heads); ur_found=""
  for ur_unit in $ur_bare; do
    ur_pr=$(printf '%s\n' "$ur_heads" | UR_NUMS=",$ur_unit," awk -F'\t' '$2 ~ /^issue-[0-9]+(-|$)/ { n = $2; sub(/^issue-/, "", n); sub(/-.*/, "", n); if (index(ENVIRON["UR_NUMS"], "," n ",")) { print $1; exit } }')
    [ -n "$ur_pr" ] || continue
    for ur_n in $(printf '%s' "$ur_unit" | tr ',' ' '); do
      [ -z "$(sh "$2/claim.sh" "$ur_n" holder 2>/dev/null | head -n 1)" ] || { ur_pr=""; break; }
    done
    [ -z "$ur_pr" ] || ur_found="$ur_found$ur_unit:$ur_pr "
  done
  [ -n "$ur_found" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | UR_FOUND=$ur_found awk '
    { line[NR] = $0 } index($0, "sipnship-proposal {\"status\":\"started\"") { last = NR }
    END {
      n = split(ENVIRON["UR_FOUND"], a, " ")
      for (i = 1; i <= n; i++) {
        split(a[i], f, ":"); want = "{\"issues\":[" f[1] "]"
        at = index(line[last], want)
        if (at) line[last] = substr(line[last], 1, at + length(want) - 1) ",\"pr\":" f[2] substr(line[last], at + length(want))
      }
      for (i = 1; i <= NR; i++) print line[i]
    }'
}

# held_kept APPROVED: the approval's "held:" lines, kept for the round's note to read in the same checkout.
held_kept() {
  [ -d .scratch/drive ] || return 0
  printf '%s\n' "$1" | grep '^held: ' > .scratch/drive/approval-held.txt || :
}

# start_why ISSUE DIR: in plain words, why the start step left ISSUE out: what the approval said of it, or that another
# starter holds it; empty when neither is known.
start_why() {
  sy=$(grep -E "#$1([^0-9]|\$)" .scratch/drive/approval-held.txt 2>/dev/null | head -n 1 \
    | sed -E "s/^held: //; s/^dispatch #[0-9]+(, #[0-9]+)* //; s/^issue #$1 is not started: //" | tr '|\r' '/ ')
  [ -n "$sy" ] || [ -z "$(sh "$2/claim.sh" "$1" holder 2>/dev/null | head -n 1)" ] || sy="another starter holds its claim"
  [ -n "$sy" ] || sy=$( . "$2/short-looks-lib.sh" && unstarted_why_read )
  printf '%s' "$sy"
}

# unstarted_holds ROUND BODIES DIR
# ROUND with a hold line for each issue the latest proposed round named as a unit and this started round neither starts
# nor holds, saying why. Only the first start of a proposal: one already answered by a started note is left alone.
unstarted_holds() {
  printf '%s\n' "$1"
  uh_last=$(printf '%s\n' "$2" | grep -oE 'sipnship-proposal \{"status":"(proposed|started)"' | tail -n 1)
  case "$uh_last" in *'"proposed"') ;; *) return 0 ;; esac
  uh_named=" $(printf '%s\n' "$1" | tr -d '\r' | grep -E '^[[:blank:]]*(unit|hold|apart):' | sed 's/^[^:]*://; s/|.*//' | tr ',#\n' '   ') "
  for uh_n in $(marker_units "$2" proposed | cut -f1 | tr ',' ' '); do
    case "$uh_named" in *" $uh_n "*) continue ;; esac
    uh_why=$(start_why "$uh_n" "$3")
    printf 'hold: %s | why: Not started: %s\n' "$uh_n" "${uh_why:-the start step did not send an agent and recorded no reason; the next look tries again}"
  done
}

# still_true WHY: a reason read from an earlier look, as it stands now. One naming a change holds only while that change is
# open (#7309): a landed one is said to have landed, and a batch's member reads closed and not merged, so its head being
# in the default branch is what tells the two apart. A change that cannot be read gives no reason.
still_true() {
  st_n=$(printf '%s' "$1" | sed -n 's/.*pull request #\([0-9][0-9]*\).*/\1/p')
  [ -n "$st_n" ] || { printf '%s' "$1"; return 0; }
  st_pr=$(gh api "repos/{owner}/{repo}/pulls/$st_n" --jq '[.state, (.merged | tostring), .head.sha, .base.ref] | @tsv' </dev/null 2>/dev/null | tr -d '\r')
  IFS="	" read -r st_state st_merged st_head st_base <<ST_PR
$st_pr
ST_PR
  case "$st_state" in
    open) printf '%s' "$1"; return 0 ;;
    closed) ;;
    *) return 0 ;;
  esac
  st_how=""
  if [ "$st_merged" = true ]; then st_how="has since landed"
  else
    case "$(gh api "repos/{owner}/{repo}/compare/$st_base...$st_head" --jq .status </dev/null 2>/dev/null | tr -d '\r')" in
      behind|identical) st_how="has since landed" ;;
      ahead|diverged) st_how="was closed without landing" ;;
    esac
  fi
  [ -z "$st_how" ] || printf 'An earlier look held it behind change #%s, which %s' "$st_n" "$st_how"
}

# unstarted_note LIST STATUS ROUND BODIES JSON DIR
# The note's LIST as it is, or, for a proposed round: a first line for each unit proposed three looks running or more and never started, with the
# reason, then the hidden count the next look reads. A look counts once, by its time (LOOKED), and a start clears it.
unstarted_note() {
  un_list=$1; [ "$2" = proposed ] || { printf '%s\n' "$un_list"; return 0; }
  un_looked_now=$(printf '%s' "$5" | sed 's/.*"looked":"//; s/".*//'); un_dir=$6; set -- "$3" "$4"
  un_prev=$(printf '%s\n' "$2" | grep -nF 'sipnship-unstarted ' | tail -n 1)
  un_at=${un_prev%%:*}; un_prev=$(printf '%s' "$un_prev" | sed 's/.*sipnship-unstarted //; s/ *-->.*//')
  un_looked=${un_prev%% *}; un_since=""
  [ -z "$un_at" ] || un_since=$(printf '%s\n' "$2" | tail -n +"$((un_at + 1))" | grep -F 'sipnship-proposal {"status":"started"')
  un_started=" $(printf '%s\n' "$un_since" | while IFS= read -r un_l; do [ -z "$un_l" ] || marker_units "$un_l" started | cut -f1; done | tr ',\n' '  ') "
  un_count=""
  for un_n in $(printf '%s\n' "$1" | tr -d '\r' | grep -E '^[[:blank:]]*unit:' | grep -vE '\|[[:blank:]]*pr:' | sed 's/^[^:]*://; s/|.*//' | tr ',#' '  '); do
    un_k=0
    case "$un_started" in *" $un_n "*) ;; *) for un_p in $un_prev; do [ "${un_p%%=*}" != "$un_n" ] || un_k=${un_p#*=}; done ;; esac
    [ "$un_k" != 0 ] && [ "$un_looked" = "looked=$un_looked_now" ] || un_k=$((un_k + 1))
    un_count="$un_count $un_n=$un_k"
    [ "$un_k" -ge 3 ] || continue
    un_why=$(start_why "$un_n" "$un_dir"); un_old=""
    [ -n "$un_why" ] || { un_old=yes; un_why=$(printf '%s\n' "$2" | grep -F 'sipnship-proposal {"status":"started"' | grep -oE "\{\"issues\":\[$un_n\],\"waitsOn\":\[[0-9,]*\],\"areas\":\[[^]]*\],\"why\":\"Not started: ([^\"\\\\]|\\\\.)*" | tail -n 1 | sed 's/.*"why":"Not started: //; s/\\\(.\)/\1/g'); }
    [ -n "$un_why" ] || un_why=$(printf '%s\n' "$2" | grep -F "never started: #$un_n. " | sed "s/.*never started: #$un_n\. //; s/ - Proposed .*//; s/ <!--.*//; s/ - #.*//" | grep -v '^No start has recorded why' | tail -n 1)
    [ -z "$un_old" ] || un_why=$(still_true "$un_why")
    case "$un_why" in *"recorded no reason"*) un_why="" ;; esac  # the words for having none are never carried on as one
    printf -- '- Proposed %s looks running and never started: #%s. %s\n' "$un_k" "$un_n" "${un_why:-No start has recorded why}"
  done
  [ -z "$un_count" ] || printf '<!-- sipnship-unstarted looked=%s%s -->\n' "$un_looked_now" "$un_count"
  printf '%s\n' "$un_list"
}

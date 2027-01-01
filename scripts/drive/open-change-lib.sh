#!/bin/sh
# Work an open change already covers is not owed an agent. Sourced by plan.sh, fix-owed.sh, fix-main-owed.sh and
# approval.sh. Three readings: a red main an open change closes (#5600), a red change whose note says it waits on another
# open change (#5587), and a goal the same look already did (#5515, and a dispatch for an issue a change closes, #5565).
# REST only.

# open_changes: one line an open pull request, "NUMBER<TAB>SHA<TAB>CLOSES<TAB>BRANCH<TAB>HELD<TAB>TITLE<TAB>PARTS" (CLOSES comma
# separated, "-" for none; HELD yes when a label or a "Queue: hold" line holds it). Nothing when the list cannot be read.
open_changes() {
  gh api --cache 60s "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [(.number | tostring), .head.sha, (((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(",")) | if . == "" then "-" else . end), .head.ref, (if ([.labels[].name | ascii_downcase | select(. == "queue:hold" or . == "queue:paused")] | length) > 0 or ((.body // "") | test("(?mi)^Queue: hold")) then "yes" else "no" end), .title, (((.body // "") | [scan("(?i)(?:^|\n)[ \t]*part of #([0-9]+):[ \t]*[^ \t\r\n]") | .[0]] | join(",")) | if . == "" then "-" else . end)] | @tsv' 2>/dev/null | tr -d '\r' | awk -F'\t' 'NF >= 6 && $1 ~ /^[0-9]+$/'
}

# pull_part_row PR_LIST: pull_link_row's lines, with the issues a change says "Part of #N: <what is still to build>" of in
# place of its Closes (the eighth field of pr_list). The claim holds these as it holds a Closes line (claim-lib.sh, #6088).
pull_part_row() {
  pl_us=$(printf '\037')
  printf '%s\n' "$1" | tr -d '\r' | while IFS="$pl_us" read -r pl_num pl_ref pl_sha pl_labels pl_hold pl_closes pl_refs pl_parts; do
    [ -n "$pl_num" ] && [ -n "$pl_parts" ] || continue
    held_by "$pl_labels" "$pl_hold" >/dev/null; printf '%s\t%s\t%s\n' "$pl_num" "$hb" "$pl_parts"
  done
}

# change_closing CHANGES ISSUE: the first open change that closes the issue, or says "Part of #N: <what is left>" of it (the
# claim turns both away, #6321), as its open_changes line, or nothing.
change_closing() {
  printf '%s\n' "$1" | awk -F'\t' -v n="$2" 'index("," $3 ",", "," n ",") || index("," $7 ",", "," n ",") { print; exit }'
}

# A fix for a red main (#5606). One brought up ahead of another change carries that change's work, and the queue refuses it
# until the other lands, which it cannot while main is red: so none is brought up, and a clean copy of one that was is the fix.

# red_main_issues: the open red-main issues' numbers, one a line. Fails when they cannot be read.
red_main_issues() {
  rmi=$(gh api "repos/{owner}/{repo}/issues?labels=ci-red&state=open&per_page=100" --jq '.[].number' </dev/null 2>/dev/null) || return 1
  printf '%s\n' "$rmi" | tr -d '\r' | cut -f1
}

# closes_red ISSUES REDS: yes when one of ISSUES (spaces or commas) is in REDS (one a line). Pure.
closes_red() {
  for cr_i in $(printf '%s' "$1" | tr ',' ' '); do
    ! printf '%s\n' "$2" | grep -qx "$cr_i" || { echo yes; return 0; }
  done
  echo no
}

# change_carries NUMBER HEAD: yes when the change was brought up ahead of another (the drive's own note on it), its head
# still holds that commit, and the other has not landed: what the queue refuses it for (queue/ahead-blocks.sh). REST only.
change_carries() {
  cc_notes=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | .body | split("\n")[0]' </dev/null 2>/dev/null | tr -d '\r')
  for cc_p in $(printf '%s\n' "$cc_notes" | sed -n 's/^Fix agent asked: bringing this up to date ahead of #\([0-9][0-9]*\) (\([0-9a-f][0-9a-f]*\)).*/\1:\2/p' | sort -u); do
    cc_l=${cc_p%:*}; cc_s=${cc_p#*:}
    case "$(gh api "repos/{owner}/{repo}/compare/$cc_s...$2?per_page=1" --jq .status </dev/null 2>/dev/null | tr -d '\r')" in ahead|identical) ;; *) continue ;; esac
    cc_at=$(gh api "repos/{owner}/{repo}/pulls/$cc_l" --jq '[(.merged | tostring), .base.ref] | @tsv' </dev/null 2>/dev/null | tr -d '\r')
    [ "$(printf '%s' "$cc_at" | cut -f1)" != true ] || continue
    case "$(gh api "repos/{owner}/{repo}/compare/$cc_s...$(printf '%s' "$cc_at" | cut -f2)?per_page=1" --jq .status </dev/null 2>/dev/null | tr -d '\r')" in ahead|identical) continue ;; esac
    echo yes; return 0
  done
  echo no
}

# red_fix_pick LINES: LINES are "NUMBER<TAB>HEAD..." for the open changes closing a red main. The one to land: the first
# that carries no unlanded work, else the first. Nothing is read when there is only one.
red_fix_pick() {
  case "$1" in
    '') return 0 ;;
    *"
"*) ;;
    *) printf '%s\n' "$1"; return 0 ;;
  esac
  printf '%s\n' "$1" | {
    rfp_first=""
    while IFS= read -r rfp_l; do
      rfp_first=${rfp_first:-$rfp_l}
      [ "$(change_carries "$(printf '%s' "$rfp_l" | cut -f1)" "$(printf '%s' "$rfp_l" | cut -f2)")" = yes ] || { printf '%s\n' "$rfp_l"; exit 0; }
    done
    printf '%s\n' "$rfp_first"
  }
}

# red_fix_change CHANGES ISSUE: change_closing for a red-main issue: the change that is its fix.
red_fix_change() {
  red_fix_pick "$(printf '%s\n' "$1" | awk -F'\t' -v n="$2" 'index("," $3 ",", "," n ",")')"
}

# main_fix_words KIND TITLE NUMBER: what the drive says instead of owing a red main a second fix.
main_fix_words() {
  case "$1" in
    waiting) printf 'note: the fix for the red main is already open, “%s” (change #%s), and is waiting for its checks, so no agent is sent\n' "$2" "$3" ;;
    held) printf 'note: the fix for the red main is already open, “%s” (change #%s); its checks failed and it is held, so no agent is sent until it is released\n' "$2" "$3" ;;
    red) printf 'note: the fix for the red main is already open, “%s” (change #%s), and its checks failed, so the fix is owed on that change, not a second one\n' "$2" "$3" ;;
  esac
}

# waits_named NOTES: NOTES are a change's comments, one a line, oldest first. The number the newest note says the change
# waits on ("waits on #12", "waiting for the fix in change #12", "the fix is in #12", "Waits on: #12"), or nothing. The
# drive's own "Fix agent asked" notes are not read, and "no longer waits" ends the wait.
waits_named() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    { l = tolower($0) }
    l ~ /^fix agent asked/ { next }
    l ~ /(no longer|not) (waits|waiting|blocked)/ { said = ""; next }
    {
      if (match(l, /(waits|waiting|blocked)( (on|for|by)|:)( (on|for))?:? [^#.;]*#[0-9]+/) || match(l, /fix( for (it|this|that))? is( already)?( open)? (in|as) [^#.;]*#[0-9]+/)) {
        s = substr(l, RSTART, RLENGTH); sub(/.*#/, "", s); said = s
      }
    }
    END { if (said != "") print said }'
}

# red_waits CHANGE PUSHED [NOTES]: for a red change, what its own note says it waits on: "open<TAB>N<TAB>TITLE" while that change
# is open, "landed<TAB>N<TAB>TITLE" when it ended after the red change's newest commit (PUSHED, epoch seconds), so the red
# one wants main merged in and its checks run again, or nothing (no note, not a change, or pushed to since it ended: its
# failure is its own). NOTES, when given, are its comments already read, one a line, oldest first. GitHub can show a landed change as closed rather than merged, so its end is read, not its merge.
red_waits() {
  if [ $# -ge 3 ]; then rw_notes=$3; else rw_notes=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | .body | gsub("[\r\n]+"; " ")' 2>/dev/null) || return 0; fi
  rw_n=$(waits_named "$rw_notes")
  [ -n "$rw_n" ] && [ "$rw_n" != "$1" ] || return 0
  rw_at=$(gh api "repos/{owner}/{repo}/pulls/$rw_n" --jq '[.state, ((.closed_at // "") | if . == "" then "0" else (fromdateiso8601 | tostring) end), .title] | @tsv' 2>/dev/null | tr -d '\r')
  case "$rw_at" in
    open"	"*) printf 'open\t%s\t%s\n' "$rw_n" "$(printf '%s' "$rw_at" | cut -f3)" ;;
    closed"	"*)
      rw_end=$(printf '%s' "$rw_at" | cut -f2)
      case "${2:-}" in ''|*[!0-9]*) return 0 ;; esac
      [ "$rw_end" -le "$2" ] 2>/dev/null || printf 'landed\t%s\t%s\n' "$rw_n" "$(printf '%s' "$rw_at" | cut -f3)" ;;
  esac
}

# waits_why TITLE NUMBER: the plain words a waiting red change carries in the round.
waits_why() { printf 'it waits on the fix in “%s” (change #%s), so no agent is sent until that one lands\n' "$1" "$2"; }

# plan_red_waits SNAPSHOT: the snapshot's red changes that are not held, read for a note that they wait on another change.
# One that does gets the mainred word "waiting" and, as a 15th field, its own reason (propose_round); one whose named
# change has since ended gets "fixed", so main is merged in and its checks run again before any fix is asked.
plan_red_waits() {
  prw_said=$(printf '%s\n' "$1" | awk -F'\t' '$1 == "pr" && $4 == "red" && $8 != "yes" { print $2 }' | while IFS= read -r prw_n; do
    prw_sha=$(printf '%s\n' "${pr_shas:-}" | awk -F'\t' -v n="$prw_n" '$1 + 0 == n + 0 { sub(/[ \t\r]+$/, "", $2); print $2; exit }')
    prw_at=""; [ -z "$prw_sha" ] || prw_at=$(gh api "repos/{owner}/{repo}/commits/$prw_sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
    prw=$(red_waits "$prw_n" "$prw_at")
    case "$prw" in
      open"	"*) printf '%s\twaiting\t%s\n' "$prw_n" "$(waits_why "$(printf '%s' "$prw" | cut -f3)" "$(printf '%s' "$prw" | cut -f2)")" ;;
      landed"	"*) printf '%s\tfixed\t\n' "$prw_n" ;;
    esac
  done)
  [ -n "$prw_said" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | PRW=$prw_said awk -F'\t' -v OFS='\t' '
    BEGIN { n = split(ENVIRON["PRW"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); word[f[1]] = f[2]; why[f[1]] = f[3] } }
    $1 == "pr" && ($2 in word) { while (NF < 14) $(NF + 1) = ""; $11 = word[$2]; $15 = why[$2] }
    { print }'
}

# plan_red_main SNAPSHOT PR_LIST FACTS: the snapshot without the "red" row of an issue an open change closes (PR_LIST
# fields split by \037: number first, labels fourth, hold line fifth, closes sixth), and, in its place, a "rednote" row
# with what to say. propose_round reads neither, so no fix-main goal is made for it. Of two such changes, one that
# carries unlanded work is passed over (red_fix_pick).
plan_red_main() {
  printf '%s\n' "$1" | while IFS= read -r prm_l; do
    case "$prm_l" in
      "red	"*)
        prm_n=${prm_l#red	}
        prm_pr=$(red_fix_pick "$(printf '%s\n' "$2" | awk -F'\037' -v n="$prm_n" 'index("," $6 ",", "," n ",") { print $1 "\t" $3 "\t" ((tolower("," $4 ",") ~ /,queue:(hold|paused),/ || $5 != "") ? "yes" : "no") }')")
        [ -n "$prm_pr" ] || { printf '%s\n' "$prm_l"; continue; }
        prm_num=${prm_pr%%	*}
        prm_ci=$(printf '%s\n' "$1" | awk -F'\t' -v n="$prm_num" '$1 == "pr" && $2 == n { print $4; exit }')
        prm_title=$(printf '%s\n' "$3" | awk -F'\t' -v n="$prm_num" '$1 == "pr" && $2 == n { print $3; exit }')
        prm_kind=waiting
        if [ "$prm_ci" = red ]; then prm_kind=red; [ "${prm_pr##*	}" != yes ] || prm_kind=held; fi
        printf 'rednote\t%s\n' "$(main_fix_words "$prm_kind" "$prm_title" "$prm_num")" ;;
      *) printf '%s\n' "$prm_l" ;;
    esac
  done
}

# files_named BODY AREAS: yes when the body's first line names the files it touches and, where the project keeps an areas
# list (AREAS, its text), every one of them falls in an area of it, so nothing is left for an agent to name.
files_named() {
  fn_list=$(listed_files "$1")
  [ -n "$fn_list" ] || { echo no; return 0; }
  [ -n "$2" ] || { echo yes; return 0; }
  printf '%s\n' "$2" | tr -d '\r' | FN_LIST=$fn_list awk '
    $1 == "" || $1 ~ /^#/ { next }
    { for (i = 2; i <= NF; i++) { p = $i; sub(/^\.\//, "", p); if (p !~ /^@/) path[++n] = p } }
    END {
      m = split(ENVIRON["FN_LIST"], f, ",")
      for (j = 1; j <= m; j++) { hit = 0; for (i = 1; i <= n; i++) if (index(f[j], path[i]) == 1 || index(path[i], f[j]) == 1) hit = 1; if (!hit) { print "no"; exit } }
      print "yes"
    }'
}

# release_change CHANGES VERSION: the open change that is already the release of VERSION, as its open_changes line, or nothing.
release_change() {
  printf '%s\n' "$1" | awk -F'\t' -v v="$2" '
    { s = $6 " " $4; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1); if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower($6) ~ /(plugin|release)/) { print; exit } }'
}

# release_issues: the open issues the release script filed, one number a line (#5775). REST only.
release_issues() {
  gh api --cache 60s "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq '.[] | select(.pull_request == null) | select(.title | test("^Release the plugin as [0-9]+[.][0-9]+[.][0-9]+$")) | "release\t\(.number)"' </dev/null 2>/dev/null | tr -d '\r' | sed -n 's/^release\t\([0-9][0-9]*\)$/\1/p'
}

# plan_holds_keep ROUND: the hold lines of the look's round ("hold N<TAB>TITLE<TAB>WHY"), kept for the approval. A look that
# planned only part of the board keeps the earlier proposed round; a unit this look holds is then not started from it (#6835).
plan_holds_keep() {
  mkdir -p .scratch/drive 2>/dev/null
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 ~ /^hold [0-9]+$/' > .scratch/drive/plan-holds.txt 2>/dev/null || true
}

# plan_hold_why N: why the newest look holds issue N, when it wrote that in the last half hour (PLAN_GOALS_MINUTES); else nothing.
plan_hold_why() {
  [ -n "$(find .scratch/drive/plan-holds.txt -mmin "-${PLAN_GOALS_MINUTES:-30}" 2>/dev/null)" ] || return 0
  tr -d '\r' < .scratch/drive/plan-holds.txt | awk -F'\t' -v n="hold $1" '$1 == n { print $3; exit }'
}

# approval_left_out APPROVED: the approved goals less the ones already done or under way, each left out with one
# "held:" line saying why: a start for an issue an open change closes or for a release, a release that has its change, a fix for a red main
# that has one, a name-the-files goal for an issue that names them, and a deploy while one is running.
approval_left_out() {
  alo_changes=""; alo_releases=""
  if printf '%s\n' "$1" | grep -q '^dispatch '; then alo_releases=$(release_issues); fi
  if printf '%s\n' "$1" | grep -qE '^(dispatch|release|fix-main) '; then alo_changes=$(open_changes); fi
  alo_areas=""; [ ! -f .claude/areas.txt ] || alo_areas=$(cat .claude/areas.txt)
  notes_read $(printf '%s\n' "$1" | awk -F'\t' '$1 ~ /^dispatch / { n = split(substr($1, 10), a, " "); for (i = 1; i <= n; i++) { sub(/:$/, "", a[i]); if (a[i] ~ /^[0-9]+$/) print a[i] } }')
  printf '%s\n' "$1" | while IFS= read -r alo_l; do
    alo_head=${alo_l%%	*}; alo_rest=${alo_l#"$alo_head"}
    case "$alo_head" in
      "dispatch "*)
        alo_keep=""
        for alo_n in ${alo_head#dispatch }; do
          alo_c=$(change_closing "$alo_changes" "${alo_n%:}")
          if printf '%s\n' "$alo_releases" | grep -qx "${alo_n%:}"; then printf 'held: issue #%s is not started: it is a release, which the release script prepares itself\n' "${alo_n%:}"
          elif [ -z "$alo_c" ] && [ "$(nothing_left_to_build "${alo_n%:}")" = yes ]; then printf 'held: issue #%s is not started: its newest release note says nothing is left to build; close it, or write a note saying what is left\n' "${alo_n%:}"
          elif [ -z "$alo_c" ] && [ -n "$(plan_hold_why "${alo_n%:}")" ]; then printf 'held: issue #%s is not started: the newest look holds it (%s)\n' "${alo_n%:}" "$(plan_hold_why "${alo_n%:}")"
          elif [ -z "$alo_c" ]; then alo_keep="$alo_keep $alo_n"
          else printf 'held: issue #%s is not started: an open change, “%s” (change #%s), already carries it\n' "${alo_n%:}" "$(printf '%s' "$alo_c" | cut -f6)" "$(printf '%s' "$alo_c" | cut -f1)"; fi
        done
        [ -z "$alo_keep" ] || printf 'dispatch%s%s\n' "$alo_keep" "$alo_rest" ;;
      "release "*)
        alo_v=${alo_head#release }; alo_v=${alo_v%% *}
        alo_c=$(release_change "$alo_changes" "$alo_v")
        if [ -z "$alo_c" ]; then printf '%s\n' "$alo_l"
        else printf 'held: the release of %s is left out: its change is already open, “%s” (change #%s)\n' "$alo_v" "$(printf '%s' "$alo_c" | cut -f6)" "$(printf '%s' "$alo_c" | cut -f1)"; fi ;;
      "fix-main "[0-9]*)
        alo_c=$(red_fix_change "$alo_changes" "${alo_head#fix-main }")
        if [ -z "$alo_c" ]; then printf '%s\n' "$alo_l"
        else printf 'held: no second fix for the red main is started: one is already open, “%s” (change #%s)\n' "$(printf '%s' "$alo_c" | cut -f6)" "$(printf '%s' "$alo_c" | cut -f1)"; fi ;;
      "name-files "[0-9]*)
        alo_n=${alo_head#name-files }
        if [ "$(files_named "$(gh api "repos/{owner}/{repo}/issues/$alo_n" --jq '.body // ""' 2>/dev/null)" "$alo_areas")" = yes ]; then
          printf 'held: naming the files of issue #%s is left out: it already names them\n' "$alo_n"
        else printf '%s\n' "$alo_l"; fi ;;
      "deploy "*|deploy)
        alo_run=$(gh api "repos/{owner}/{repo}/actions/workflows/deploy.yml/runs?per_page=10" --jq '[.workflow_runs[] | select(.status != "completed")] | length' 2>/dev/null | tr -d '\r')
        case "$alo_run" in ''|0|*[!0-9]*) printf '%s\n' "$alo_l" ;; *) echo "held: the deploy is left out: one is already running" ;; esac ;;
      *) printf '%s\n' "$alo_l" ;;
    esac
  done | refusals_kept
}

# refusals_kept: passes the lines on, keeping the "held:" ones for the round's note, however the approval then ends (#7164).
refusals_kept() {
  rk_all=$(cat); [ -n "$rk_all" ] || return 0; printf '%s\n' "$rk_all"
  [ ! -d .scratch/drive ] || printf '%s\n' "$rk_all" | grep '^held: ' > .scratch/drive/approval-held.txt || :
}

# notes_read N...: the comments of those issues in ONE call (#6785), kept in NOTES_READ for nothing_left_to_build: a
# "N<TAB>" line for each issue answered, then "N<TAB>BODY" a comment, oldest first. With one issue, or when the read fails,
# nothing is kept and each is asked about on its own.
notes_read() {
  NOTES_READ=""; [ $# -gt 1 ] || return 0
  nr_q=""; for nr_n in "$@"; do nr_q="$nr_q i$nr_n: issueOrPullRequest(number: $nr_n) { ... on Issue { number comments(last: 100) { nodes { body } } } }"; done
  NOTES_READ=$(gh api graphql -F owner='{owner}' -F name='{repo}' -f query="query(\$owner:String!,\$name:String!){repository(owner:\$owner,name:\$name){$nr_q}}" \
    --jq '.data.repository | to_entries[] | .value | select(. != null and .number != null) | (.number | tostring) as $n | "\($n)\t", (.comments.nodes[] | "\($n)\t\(.body | gsub("\r"; "") | gsub("\n"; "\\n"))")' 2>/dev/null | tr -d '\r') || NOTES_READ=""
}

# nothing_left_to_build N: "yes" when issue N's newest note says nothing is left to build, or only closing it is (left-lib.sh),
# so a kept round does not start it again (#6704). Anything unread is "no".
nothing_left_to_build() {
  nl_tab=$(printf '\t')
  case "
${NOTES_READ:-}" in
    *"
$1$nl_tab"*) nl_c=$(printf '%s\n' "$NOTES_READ" | awk -v p="$1$nl_tab" 'index($0, p) == 1 { l = substr($0, length(p) + 1); if (l != "") print l }') ;;
    *) nl_c=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | gsub("\n"; "\\n")' 2>/dev/null) || nl_c= ;;
  esac
  [ -n "$nl_c" ] || { echo no; return 0; }
  [ "$(left_is_nothing "$(left_comments_say "$nl_c")")" != yes ] || { echo yes; return 0; }
  left_release_nothing "$nl_c"
}

# approval_leave_out: approval.sh's step. Sets approved to the goals that stand and left_out to the "held:" lines of the
# rest; with no goal standing it says why and ends the run.
approval_leave_out() {
  approved=$(approval_left_out "$approved")
  left_out=$(printf '%s\n' "$approved" | grep '^held: ')
  approved=$(printf '%s\n' "$approved" | grep -v '^held: ')
  [ -z "$approved" ] || return 0
  printf '%s\n' "$left_out" | sed 's/^held: /nothing: /'; exit 0
}

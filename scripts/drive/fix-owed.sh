#!/bin/sh
# Read the red changes nobody is on, for the wake to ask a fix agent for before it
# plans (specs/023-drive-on-work, "A stall is named"). Read-only, no model: one line
# a pull request, "fix-agent N", or nothing. A pull request is owed one when its
# newest commit's checks ended red (for checks left to SipNShip's line, by the line's
# commit status: line_checks, #5178), it is not held for the builder, its last push is
# about five minutes old, no "Fix agent asked" comment is newer than that push, and
# nobody reads as still on it (#3084): its issue or itself carries no live claim
# (claim-lib.sh's claim_or_push_live, the same claim the round's own dispatch reads),
# and its last push is not under twenty minutes old whatever a claim says. A building
# agent's own worktree is never sent a second, colliding agent for the same change.
# Ready issues that wait on a change (the last round's own hold lines, no call) shorten its wait and let it go while its other
# checks still run (red-wait-lib.sh, #2445). REST only: one list of the open pull requests, then per pull request its checks,
# and, only for a red one, its head commit's time and its comments.
# A green one the queue will not land is owed one too (refused-lib.sh, #3064): only for a green head are its comments
# read, for the queue's own note on that commit; one line "fix-refused N: WORDS" (the agent's brief) or, once two agents
# could not get it landed, "refused-ask N: WORDS". A step only a person can take, or an issue that already waits on the
# builder, sends nobody (one more call, only then, for each closed issue's labels).
# A change the queue set aside for a conflict with main (labeled blocked, its note for this head commit) is owed one too
# (#3379): one line "fix-conflict N: WORDS", the queue's own words as the brief, when nobody reads as on it (a claim not
# released, or, with none made, a push under fifteen minutes old) and no agent was asked since that note.
#
# An owed agent the claim would turn away is not listed (#5859, #5874): where an issue the change closes, or says
# "Part of #N: <what is left>" of (#6885), is marked as taken,
# or another folder of this checkout has its branch out with work not yet sent, the line is "fix-waits N: WHY" instead. Unsent
# commits whose agent released its claim after making them are sent, to the change's branch or else its side branch, and
# the line is "fix-sent N: WORDS". The search keeps its own time, FIX_OWED_SECONDS (75), and lists what it found when that
# runs out, with a "cut:" line; the next look starts where this one stopped (#5910).
#
# One whose issues were all closed by changes that already landed is replaced, not mended (#5503): one line
# "fix-replaced N: WORDS" and no agent.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/fix-owed.sh" [--findings]
# --findings, the plan's own read (#5160), looks at paused changes alone: it prints their fix-findings lines, and
# "mended N" for one pushed to since its findings note with nobody left on it.
here=$(dirname "$0")
only=${1:-}
. "$here/../../hooks/scripts/lib.sh"
. "$here/../../hooks/scripts/board-checks-lib.sh"
. "$here/round-lib.sh"
. "$here/plan-green-lib.sh"
. "$here/wake-lib.sh"
. "$here/fix-side-lib.sh"
. "$here/red-wait-lib.sh"
. "$here/dropped-lib.sh"
. "$here/refused-lib.sh"
. "$here/comments-page-lib.sh"
. "$here/claim-lib.sh"; . "$here/taken-lib.sh"; . "$here/claimed-lib.sh"
. "$here/open-change-lib.sh"; . "$here/waiting-change-lib.sh"
. "$here/claim-worktrees-lib.sh"
. "$here/own-push-lib.sh"
type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-30}" git "$@"; else git "$@"; fi; }

command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 || exit 0
rows=""; refused=""; conflicts=""; findings=""; stood=""; fo_pair=""
# somebody_on N CLOSES PUSHED [STRICT MINUTES]: "yes" while an agent reads as working the change or an issue it closes. A
# live claim, or a push under twenty minutes old whatever a claim says, is somebody (#3084). STRICT (the conflict look, #3379)
# trusts the claims over the push: once any claim was made and none is live, nobody is on it however fresh the push; with
# none ever made, a push under MINUTES (default 15) is somebody.
somebody_on() {
  so_now=$(date +%s); so_strict=${4:-no}; so_seen=no
  if [ "$so_strict" != yes ]; then
    [ "$(claim_or_push_live "" "$so_now" "${CLAIM_TTL:-14400}" "$3")" != yes ] || { echo yes; return 0; }
  fi
  for so_c in $1 $(printf '%s' "$2" | tr ',' ' '); do
    [ -n "$so_c" ] || continue
    so_cc=$(gh api "repos/{owner}/{repo}/issues/$so_c/comments?$(comments_page $so_c)" --jq 'reverse | [.[] | select(.body | test("^Claim(: | released: )"))] | reverse | .[] | [.id, (.created_at | fromdateiso8601), (.body | split("\n")[0]), ((.body | capture("(?m)^Run: (?<r>[0-9]+)$")?.r) // "")] | @tsv' 2>/dev/null)
    # Claims the service keeps that cannot be read are never "nobody holds it" (#5496, #5914): somebody is on it.
    so_held=$(claim_held_lines "$so_c") || { echo yes; return 0; }
    so_cc=$(printf '%s\n%s\n' "$so_cc" "$so_held" | sed '/^$/d')
    [ -n "$so_cc" ] || continue
    if printf '%s\n' "$so_cc" | grep -q "Claim"; then so_seen=yes; fi
    so_ended=""
    for so_r in $(claim_run_ids "$so_cc"); do
      [ "$(gh api --cache 60s "repos/{owner}/{repo}/actions/runs/$so_r" --jq .status 2>/dev/null)" != completed ] || so_ended="$so_ended
$so_r"
    done
    [ "$(claim_or_push_live "$so_cc" "$so_now" "${CLAIM_TTL:-14400}" "" "$so_ended")" != yes ] || { echo yes; return 0; }
  done
  if [ "$so_strict" = yes ] && [ "$so_seen" = no ]; then claim_or_push_live "" "$so_now" "${CLAIM_TTL:-14400}" "$3" "" "${5:-15}"; return 0; fi
  echo no
}
# send_unsent N ISSUES BRANCH FOLDER: sends FOLDER's commits that are on no remote branch, only when an agent released its
# claim on the change or an issue it closes at or after the newest of them (claim.sh leaves that mark), so it has ended.
# Never forced. Prints where they went, or fails when nothing was sent.
send_unsent() {
  [ -n "$(gitb -C "$4" rev-list HEAD --not "refs/remotes/origin/$3" --remotes=origin/fixside 2>/dev/null)" ] || return 1
  su_at=$(gitb -C "$4" log -1 --format=%ct HEAD 2>/dev/null | tr -d '\r'); case "$su_at" in ''|*[!0-9]*) return 1 ;; esac
  su_ended=no
  for su_i in $1 $(printf '%s' "$2" | tr ',' ' '); do
    su_rel=$(claim_mark_at released "$su_i"); [ -z "$su_rel" ] || [ "$su_rel" -lt "$su_at" ] || su_ended=yes
  done
  [ "$su_ended" = yes ] || return 1
  if gitb -C "$4" push -q origin "HEAD:refs/heads/$3" >/dev/null 2>&1; then echo "the change's branch"; return 0; fi
  gitb -C "$4" push -q origin "HEAD:refs/heads/$(fix_side_branch "$1")" >/dev/null 2>&1 || return 1
  echo "its side branch"
}
# turned_away N ISSUES BRANCH [PARTS]: sets "away" to why an agent sent to change N would be refused its claim, or to nothing, and
# "sent" to where unsent work went when this look sent it. PARTS are the issues the change says "Part of" of. The "Taken by" notes are read once, and only for a change that
# would otherwise get an agent (#5847, #5877). The folder is read as the claim reads it (claim-worktrees-lib.sh).
turned_away() {
  away=""; sent=""
  if [ -n "$2${4:-}" ]; then
    [ -n "${taken_read:-}" ] || { taken_read=yes; taken_failed=; taken_now=$(taken_board_standing) || taken_failed=yes; }
    [ -z "$taken_failed" ] || { away=$(taken_reason unread); return 0; }
    [ -z "$taken_now" ] || away=$(taken_reds "pr${tab}$1${tab}t${tab}red${tab}x${tab}x${tab}0${tab}no" "$1$us$us$us$us$us$2,${4:-}" "$taken_now" | awk -F'\t' '$11 == "waiting" { print $15 }')
    [ -z "$away" ] || return 0
  fi
  case "$3" in ''|main|master) return 0 ;; esac
  ta_dir=$(claim_worktrees "$3" "$(( ${CLAIM_TTL:-14400} / 60 ))" | awk -F'\t' '$1 == "live" { print $2; exit }')
  [ -n "$ta_dir" ] || return 0
  [ "$only" = --findings ] || { sent=$(send_unsent "$1" "$2" "$3" "$ta_dir") || sent=""; }
  [ -n "$sent" ] || away="the folder ${ta_dir##*/} on this computer has work on it that is not sent yet, changed in the last $(( ${CLAIM_TTL:-14400} / 3600 )) hours, so an agent would be turned away"
}
# keep LIST LINE: adds LINE to the variable LIST. A line that sends an agent is added only when that agent could take its
# claim on the change in hand; else the line saying what is in the way, or what was just sent. No subshell, so what
# turned_away read stays read.
keep() {
  [ -n "$2" ] || return 0
  kp_line=$2
  case "$2" in
    "fix-agent "*|"fix-refused "*|"fix-conflict "*|"fix-findings "*)
      turned_away "$n" "$closes" "$head_ref" "$parts"
      if [ -n "$sent" ]; then kp_line="fix-sent $n: work an ended agent left unsent is now on $sent"
      elif [ -n "$away" ]; then kp_line="fix-waits $n: $away"; fi ;;
  esac
  eval "$1=\"\${$1}\$kp_line
\""
}
# mended_owed N SINCE: "mended N" when the change has a commit of its own, never a merge, newer than the findings note.
mended_owed() {
  mo_at=$(gh api "repos/{owner}/{repo}/pulls/$1/commits?per_page=100" --jq '.[] | select((.parents | length) < 2) | .commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r' | sort -n | tail -n 1)
  case "$mo_at" in ''|*[!0-9]*) return 0 ;; esac
  [ "$mo_at" -le "$2" ] || echo "mended $1"
}
# landed_closers N CLOSES: "ISSUE<TAB>CHANGE" for each issue of CLOSES that is closed and that a merged pull request other
# than N says it closes (its cross reference on the issue's timeline). Stops at the first issue with none, since all
# must have one; an issue that cannot be read has none.
landed_closers() {
  for lc_i in $(printf '%s' "$2" | tr ',' ' '); do
    [ "$(gh api "repos/{owner}/{repo}/issues/$lc_i" --jq .state 2>/dev/null | tr -d '\r')" = closed ] || return 0
    lc_by=$(gh api --paginate "repos/{owner}/{repo}/issues/$lc_i/timeline?per_page=100" --jq '.[] | select(.event == "cross-referenced") | .source.issue | select(.pull_request.merged_at != null) | select((.body // "") | test("(?i)(closes|fixes|resolves) #'"$lc_i"'\\b")) | .number' 2>/dev/null | tr -d '\r' | grep -vx "$1" | tail -n 1)
    [ -n "$lc_by" ] || return 0
    printf '%s\t%s\n' "$lc_i" "$lc_by"
  done
}
# One query for every read of a change's comments here (the newest 100, newest first), so a look reads them once, not once a question (#3181).
cq="per_page=100&sort=created&direction=desc"
tab=$(printf '\t')
list=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [(.number | tostring), .head.sha, ([.labels[].name] | join(",")), ((.body // "") | [splits("\r?\n")] | map(select(test("^Queue: hold"; "i"))) | first // ""), ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(",")), (if .head.repo.full_name == .base.repo.full_name then .head.ref else "" end), ((.body // "") | [scan("(?i)(?:^|\n)[ \t]*part of #([0-9]+):[ \t]*[^ \t\r\n]") | .[0]] | join(","))] | join("\u001f")' 2>/dev/null | tr -d '\r')
round_text=$(cat .scratch/drive/round.txt 2>/dev/null)
batch_rows=$(cat .scratch/queue/red-batches.tsv 2>/dev/null)
main_sha=""; [ -z "$batch_rows" ] || main_sha=$(git rev-parse -q --verify origin/main 2>/dev/null)
# green_but_red N SHA ROUND BATCHROWS MAIN (#5224): "yes" for a change whose check runs all passed but whom the plan still reads
# as red, so it is owed a fix agent as a red one is. Two ways, neither costing a read for a green change that is not named:
# the last batch went red with it on this very commit and this very main, alone on its reason (red-batches.tsv, a local file,
# the plan's own rule in red-batch-lib.sh), or the last round names it in a fix-pr line and a commit status from outside the
# checks says failure (one read, only for a change the round names).
green_but_red() {
  if [ -n "$4" ] && [ -n "$5" ]; then
    gb_hit=$(printf '%s\n' "$4" | tr -d '\r' | awk -F'\t' -v n="$1" -v s="$2" -v m="$5" '
      $3 == m && $1 != "" { why[$1] = $4; if ($1 == n && $2 == s) mine = $1 }
      END { if (mine == "") exit; c = 0; for (k in why) if (why[k] == why[mine]) c++; if (c < 2) print "yes" }')
    [ "$gb_hit" != yes ] || { echo yes; return 0; }
  fi
  if printf '%s\n' "$3" | tr -d '\r' | grep -Eq "^fix-pr $1([[:space:]]|\$)"; then
    [ "$(gh api "repos/{owner}/{repo}/commits/$2/status" --jq .state 2>/dev/null | tr -d '\r')" = failure ] && { echo yes; return 0; }
  fi
  echo no
}
drop_heads=$(dropped_heads)  # changes the queue dropped as a batch's breaker (dropped-lib.sh, #5731)
us=$(printf '\037')  # not whitespace, so an empty hold field keeps its place and the Closes numbers are not shifted into it
# Each change's comment count, from the one list of open issues the plan reads too, so no change costs a call of its own to find
# the page its newest comments are on (#5877).
[ -z "$list" ] || COMMENT_COUNTS=$(gh api --paginate "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq '.[] | "\(.number)\t\(.comments)"' 2>/dev/null | tr -d '\r')
# A search cut short last time starts where it stopped, so the same changes are not left out every time (#5910).
if [ "$only" != --findings ]; then
  fo_from=$(cat .scratch/drive/fix-owed-from 2>/dev/null)
  [ -z "$fo_from" ] || list=$(printf '%s\n' "$list" | awk -F"$us" -v f="$fo_from" '$1 == f { go = 1 } go { print; next } { held[++k] = $0 } END { for (i = 1; i <= k; i++) print held[i] }')
  rm -f .scratch/drive/fix-owed-from 2>/dev/null
fi
fo_t0=$(date +%s); fo_done=0; fo_cut=""; fo_sides_read=""
while IFS="$us" read -r n sha labels hold closes head_ref parts; do
  [ -n "$n" ] && [ -n "$sha" ] || continue
  if [ "$only" != --findings ] && [ "$fo_done" -gt 0 ] && [ $(( $(date +%s) - fo_t0 )) -ge "${FIX_OWED_SECONDS:-75}" ]; then
    mkdir -p .scratch/drive 2>/dev/null && printf '%s\n' "$n" > .scratch/drive/fix-owed-from
    fo_cut="cut: the search for red changes ran short of time after $fo_done of them; the next look starts with the rest"
    break
  fi
  fo_done=$(( fo_done + 1 ))
  held_by "$labels" "$hold" >/dev/null; [ "$hb" = yes ] && continue
  # A change paused on purpose: its checks never owe it an agent, as the service reads it (#3876). A reader's findings do (#4087):
  # a paused change joins no batch, but nobody is barred from mending it, so a "Findings:" note newer than its last push,
  # with no agent asked since and nobody on it, is owed one, whatever its checks say.
  case ",$labels," in
    *,[Qq][Uu][Ee][Uu][Ee]:[Pp][Aa][Uu][Ss][Ee][Dd],*)
      fnotes=$(gh api "repos/{owner}/{repo}/issues/$n/comments?$(comments_page $n)" --jq 'reverse | .[] | "\(.created_at | fromdateiso8601)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null | tr -d '\r')
      fpushed=$(gh api "repos/{owner}/{repo}/commits/$sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
      ff=$(findings_of "$fnotes" "$fpushed")
      if [ -z "$ff" ]; then
        if [ "$only" = --findings ] && [ -n "$(findings_of "$fnotes" 0)" ] && [ "$(somebody_on "$n" "$closes" "$fpushed" yes 15)" = no ]; then
          findings="${findings}$(mended_owed "$n" "$(findings_of "$fnotes" 0 | cut -f1)")
"
        fi
        continue
      fi
      fasked=$(printf '%s\n' "$fnotes" | awk -F'\t' '$2 ~ /^Fix agent asked/ && $1 + 0 > m { m = $1 + 0 } END { if (m) print m }')
      keep findings "$(findings_owed "$n" "$ff" "$fasked" "$(somebody_on "$n" "$closes" "$fpushed")")"
      continue ;;
  esac
  [ "$only" != --findings ] || continue
  waiters=0; [ -z "$closes" ] || waiters=$(red_waiters "$round_text" "$closes")
  # Set aside for a conflict with main (#3379): the queue labels it blocked and leaves one note for this head commit. Read only
  # for a blocked change, so the look costs no call for the rest. With nobody on it and no agent asked since, one is owed, with
  # the queue's own words as its brief; the queue's own update step already settles a clash a plain merge resolves.
  case "$labels" in
    *blocked*)
      cnotes=$(gh api "repos/{owner}/{repo}/issues/$n/comments?$(comments_page $n)" --jq '.[] | "\(.created_at | fromdateiso8601)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null | tr -d '\r')
      cn=$(conflict_note_of "$cnotes" "$sha")
      if [ -n "$cn" ]; then
        cpushed=$(gh api "repos/{owner}/{repo}/commits/$sha" --jq '.commit.committer.date | fromdateiso8601' 2>/dev/null | tr -d '\r')
        con=$(somebody_on "$n" "$closes" "$cpushed" yes 15)
        gone=""; [ -z "$closes" ] || gone=$(conflict_replaced "$n" "$closes" "$(landed_closers "$n" "$closes")")
        if [ -z "$gone" ]; then
          keep conflicts "$(conflict_owed "$n" "$(printf '%s' "$cn" | cut -f2-)" "$(conflict_asked "$cnotes" "$(printf '%s' "$cn" | cut -f1)")" "$con")"
        elif [ "$con" != yes ]; then  # never ended under an agent's feet
          conflicts="${conflicts}${gone}
"
        fi
        continue
      fi ;;
  esac
  checks=$(head_check_lines "$sha"); case "$checks" in *"	cancelled"*) checks=$(check_lines_steps "$checks") ;; esac  # a cancelled job whose own step failed is red (plan-green-lib.sh)
  # Green, and the queue may have said it will not land it: its own note on this head commit is read, never a log.
  gowed=$(dropped_at "$drop_heads" "$n" "$sha")  # green by its check runs yet red as the plan reads it (#5224, #5731): it goes down the red path below
  if [ "$gowed" != yes ] && [ "$(settled_green "$checks")" = yes ]; then gowed=$(green_but_red "$n" "$sha" "$round_text" "$batch_rows" "$main_sha"); fi
  if [ "$gowed" != yes ] && [ "$(settled_green "$checks")" = yes ]; then
    notes=$(gh api "repos/{owner}/{repo}/issues/$n/comments?$(comments_page $n)" --jq '.[] | "\(.created_at | fromdateiso8601)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null | tr -d '\r')
    ref=$(refused_of "$notes" "$sha"); [ -n "$ref" ] || continue
    kind=$(printf '%s' "$ref" | cut -f1); [ "$(refused_builders "$kind")" = no ] || continue
    asks=$(refused_asks "$notes" "$(printf '%s' "$ref" | cut -f2)")
    waits=no
    for c in $(printf '%s' "$closes" | tr ',' ' '); do
      gh api "repos/{owner}/{repo}/issues/$c" --jq '[.labels[].name] | join(",")' 2>/dev/null | tr ',' '\n' | tr -d '\r' | grep -qx 'state:waiting-on-owner' && waits=yes
    done
    keep refused "$(refused_owed "$n" "$kind" "$(printf '%s' "$asks" | cut -f1)" "$(printf '%s' "$asks" | cut -f2)" "$waits" "$(printf '%s' "$ref" | cut -f3)")"
    continue
  fi
  # Settled red, or, with ready work waiting on it, one check failed while others still run, or a red the queue found to
  # be the change's own, whatever its checks are doing now (#6867).
  [ "$gowed" = yes ] || [ "$(settled_red "$checks")" = yes ] || { [ "$waiters" -gt 0 ] && [ "$(any_failed "$checks")" = yes ]; } || own_red "$n" || continue
  # A fix already waits on a side branch (fix-side-lib.sh): fix-side.sh frees it, and asks again only if that fails (#2260).
  # One list of every side branch, the one fix-side.sh reads just before, not one read a red change (#5877).
  [ -n "$fo_sides_read" ] || { fo_sides_read=yes; fo_sides=$(gh api "repos/{owner}/{repo}/git/matching-refs/heads/fixside/" --jq '.[].ref' 2>/dev/null | tr -d '\r'); }
  if printf '%s\n' "$fo_sides" | grep -qx "refs/heads/$(fix_side_branch "$n")"; then
    [ "$(fix_side_failed "$(gh api "repos/{owner}/{repo}/issues/$n/comments?$(comments_page $n)" --jq 'reverse | .[].body' 2>/dev/null)")" = yes ] || continue
  fi
  pushed=$(pushed_at "$n" "$sha")  # a bring-up of main is no push of the builder's (own-push-lib.sh)
  # A fix agent is not sent to a change somebody is on (#3084): the same
  # claim the round's own dispatch reads (claim-lib.sh, idle-lib.sh's own
  # TTL), checked on the pull request and on each issue it closes, or a
  # push under twenty minutes old whatever a claim says. Two agents once
  # worked the same worktree at once because this quick look read neither.
  [ "$(somebody_on "$n" "$closes" "$pushed")" != yes ] || { fo_pair="$fo_pair $n"; continue; }
  # One read for two questions (#3181): when an agent was last asked (the first line), then every note, oldest first, each
  # after "note ". A note saying the change waits on another one (#5587) asks nobody while that one is open, and once it has
  # ended the plan merges main in first, so no fix is asked for a run that predates it.
  said=$(gh api "repos/{owner}/{repo}/issues/$n/comments?$(comments_page $n)" --jq 'reverse | (([.[] | select(.body | startswith("Fix agent asked")) | (.created_at | fromdateiso8601)] | max // ""), (sort_by(.created_at) | .[] | "note " + (.body | gsub("[\r\n]+"; " "))))' 2>/dev/null | tr -d '\r')
  [ -z "$(red_waits "$n" "$pushed" "$(printf '%s\n' "$said" | sed -n 's/^note //p')")" ] || continue
  asked=$(printf '%s\n' "$said" | head -n 1)
  asked=$(fix_ask_current "$asked" "$(date +%s)" "${CLAIM_TTL:-14400}")  # an ask past the claim's limit, with nobody on it, is asked again (#3841)
  # An agent that was turned away at its claim was never on it, so its ask does not count (#5874); 15 minutes of slack, since
  # the ask may be written just after the agent it names was refused.
  away_at=$(claim_mark_at turned-away "$n")
  [ -z "$asked" ] || [ -z "$away_at" ] || [ "$away_at" -lt "$(( asked - 900 ))" ] || asked=""
  row="${n}${tab}yes${tab}no${tab}${pushed}${tab}${asked}${tab}${waiters}"
  [ -n "$(wake_fix_owed "$(date +%s)" "$row")" ] || { fo_pair="$fo_pair $n"; continue; }
  turned_away "$n" "$closes" "$head_ref" "$parts"
  if [ -n "$sent" ]; then stood="${stood}fix-sent $n: work an ended agent left unsent is now on $sent
"
  elif [ -n "$away" ]; then stood="${stood}fix-waits $n: $away
"
  else rows="${rows}${row}
"
  fi
done <<EOF_FIX
$list
EOF_FIX
[ "$only" = --findings ] || carried_waits  # one agent for a change and the change it carries (claimed-lib.sh, #6227)
[ "$only" = --findings ] || wake_fix_owed "$(date +%s)" "$rows"
printf '%s' "$refused" | sed '/^$/d'
printf '%s' "$conflicts" | sed '/^$/d'
printf "%s" "$findings" | sed "/^$/d"
printf '%s' "$stood" | sed '/^$/d'
[ -z "$fo_cut" ] || echo "$fo_cut"
exit 0

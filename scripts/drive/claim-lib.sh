#!/bin/sh
# Pure helpers for claiming an issue before an agent starts on it, so one issue has one agent
# (specs/023-drive-on-work). Nothing here runs git or gh; every function takes text and prints text.
#
# A claim is a comment on the issue whose first line is "Claim: TOKEN"; "Claim released: TOKEN"
# ends it. GitHub cannot set a label only when it is unset, but it numbers comments in the order it
# received them, so of the live claims on one issue the lowest comment number wins, and a starter
# that finds its own claim is not the lowest stands down. Every starter (the scheduled drive, the
# wake, a Start now press) claims through claim.sh, so they all read the same line.

# CLAIM_CARRIES_JQ: of a pull request, the issue numbers it carries, comma separated: those it closes, and those it
# says "Part of #N: <what is still to build>" of, so nobody starts the rest while that first piece is still open (#6088).
CLAIM_CARRIES_JQ='def carries: (.body // "") | [(scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]), (scan("(?i)(?:^|\n)[ \t]*part of #([0-9]+):[ \t]*[^ \t\r\n]") | .[0])] | join(",");'

# claim_busy_reason ISSUE PULLS BRANCHES [PR_BRANCHES]
# Why an issue already has work: an open pull request that closes it, or a branch named for it whose
# work has not ended. PULLS are "NUMBER<TAB>CLOSES" lines (issue numbers comma separated), BRANCHES
# branch names one a line. PR_BRANCHES are "HEAD<TAB>STATE" lines, one per pull request of any state
# (open or closed, a squash merge included), for every branch git lists; with none given (or a
# branch no pull request of PR_BRANCHES names), a branch is read as busy, as before (#2259). A branch
# named for the issue is a real claim only while a pull request on it is still open: once its only
# pull requests have all ended (merged or closed with no squash commit main lacks), the branch is
# free, whatever it is named, since a squash merge leaves main with every commit the branch had.
# PR_BRANCHES may carry a third column, the issue numbers (comma separated) the pull request closes: an
# open pull request that closes other issues and not this one does not hold the branch for this issue
# (a split issue whose old branch name is reused by the change that took the other half, #3052); one that
# names no issue still holds it, as before.
# Prints one plain line, or nothing when the issue is free.
claim_busy_reason() {
  cb_pr=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v n="$1" '{ k = split($2, a, ","); for (i = 1; i <= k; i++) if (a[i] == n) { print $1; exit } }')
  [ -z "$cb_pr" ] || { printf 'an open pull request (#%s) already carries it\n' "$cb_pr"; return 0; }
  cb_br=$(printf '%s\n' "$3" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | awk -v n="$1" '$0 == "issue-" n || index($0, "issue-" n "-") == 1 || $0 == "fix-" n { print; exit }')
  [ -z "$cb_br" ] || {
    cb_ended=$(printf '%s\n' "${4:-}" | tr -d '\r' | awk -F'\t' -v b="$cb_br" -v n="$1" '
      $1 == b { seen = 1; if ($2 == "open") { k = split($3, a, ","); mine = (k == 0 || $3 == ""); for (i = 1; i <= k; i++) if (a[i] == n) mine = 1; if (mine) live = 1 } }
      END { print (seen && !live) ? "yes" : "no" }')
    [ "$cb_ended" = yes ] || printf 'a branch (%s) already works it\n' "$cb_br"
  }
}

# claim_live COMMENTS NOW TTL [ENDED]
# COMMENTS are "ID<TAB>EPOCH<TAB>BODY<TAB>RUN" lines (BODY's first line only, RUN the run id a "Run:" second
# line named, or empty for a starter outside GitHub Actions), oldest first. ENDED, when given, are run ids
# already read as completed, one a line (the caller's own gh calls, one per distinct run): a live claim naming
# one is read as released too, without waiting out the four-hour TTL, since its starter has ended and nobody
# is really on the issue (#2328). Prints the live claims, "ID<TAB>TOKEN" one a line: made within TTL seconds of
# NOW, not released, and not naming an ended run.
claim_live() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" -v ttl="$3" -v ended="$(printf '%s\n' "${4:-}" | tr -d '\r' | tr '\n' ' ')" '
    BEGIN { m = split(ended, ea, " "); for (i = 1; i <= m; i++) if (ea[i] != "") end[ea[i]] = 1 }
    { b = $3 }
    b ~ /^Claim released: / { t = b; sub(/^Claim released: /, "", t); sub(/[ \t].*/, "", t); rel[t] = 1; next }
    b ~ /^Claim: / { t = b; sub(/^Claim: /, "", t); sub(/[ \t].*/, "", t); id[++n] = $1; tok[n] = t; at[n] = $2; run[n] = $4 }
    END { for (i = 1; i <= n; i++) if (!(tok[i] in rel) && now - at[i] <= ttl && !(run[i] != "" && (run[i] in end))) print id[i] "\t" tok[i] }'
}

# claim_idle COMMENTS NOW TTL IDLE
# The live claim that holds the issue when it names no run (a person's session, the desktop app) and is older
# than IDLE seconds: "TOKEN<TAB>EPOCH", or nothing. A claim naming a run ends with the run (claim_live); one that
# names none has only the clock, so the caller releases it by itself only when nothing else shows anyone on the
# issue (no agent, branch, open pull request or note since, #2847). COMMENTS are claim_live's lines.
claim_idle() {
  ci_win=$(claim_live "$1" "$2" "$3" | sort -n | head -n 1 | cut -f1)
  [ -n "$ci_win" ] || return 0
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v id="$ci_win" -v now="$2" -v idle="$4" '
    $1 == id && $4 == "" && now - $2 >= idle { t = $3; sub(/^Claim: /, "", t); sub(/[ \t].*/, "", t); print t "\t" $2 }'
}

# claim_winner COMMENTS NOW TTL [ENDED]
# The token that holds the issue: the live claim with the lowest comment number. Nothing when none.
claim_winner() {
  claim_live "$1" "$2" "$3" "${4:-}" | sort -n | head -n 1 | cut -f2
}

# claim_or_push_live COMMENTS NOW TTL PUSHED [ENDED [MINUTES]]
# "yes" when COMMENTS (claim_live's own input shape) names a live claim, or
# PUSHED (the change's own last push, epoch seconds) is under MINUTES
# (default 20) of NOW, whatever a claim says; "no" otherwise, including when
# PUSHED is not a number. The same claim the round's own dispatch reads
# (idle-lib.sh's idle_claimed calls claim_live the same way), plus the push
# alone: a fix agent is not sent to a change somebody is still on, whether
# its claim comment is fresh or only its push is (#3084, two agents once
# worked the same worktree at once because the quick look read neither).
claim_or_push_live() {
  [ -z "$(claim_live "$1" "$2" "$3" "${5:-}")" ] || { echo yes; return 0; }
  case "${4:-}" in ''|*[!0-9]*) echo no; return 0 ;; esac
  if [ $(( $2 - $4 )) -lt $(( ${6:-20} * 60 )) ]; then echo yes; else echo no; fi
}

# claim_run_ids COMMENTS
# COMMENTS are claim_comments' lines ("ID<TAB>EPOCH<TAB>BODY<TAB>RUN"). Every distinct non-empty RUN a live or
# released claim names, one a line, so the caller asks GitHub once per run instead of once per claim (#2328).
claim_run_ids() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$4 != "" && !seen[$4]++ { print $4 }'
}

# claim_ended COMMENTS PUSH_EPOCH
# "yes" when the agent that held an issue has ended: it made at least one claim, every claim was released, and the
# last release came at or after PUSH_EPOCH (the change's last push), so nobody is on the change any more and it
# needs no half hour of waiting. "no" otherwise, and for a claim still held or no claim at all. COMMENTS are
# claim_live's lines, "ID<TAB>EPOCH<TAB>BODY".
claim_ended() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v push="$2" '
    { b = $3 }
    b ~ /^Claim released: / { t = b; sub(/^Claim released: /, "", t); sub(/[ \t].*/, "", t); rel[t] = 1; if ($2 + 0 > last) last = $2 + 0; next }
    b ~ /^Claim: / { t = b; sub(/^Claim: /, "", t); sub(/[ \t].*/, "", t); tok[++n] = t }
    END {
      if (n == 0 || push !~ /^[0-9]+$/ || last < push + 0) { print "no"; exit }
      for (i = 1; i <= n; i++) if (!(tok[i] in rel)) { print "no"; exit }
      print "yes"
    }'
}

# claim_release_slug ISSUE_STATE PR: the State label a freed claim leaves the issue at, by script, never a model's
# guess (#2441). ISSUE_STATE is "open" or "closed" (the issue's own state over REST); PR is the number of an open
# pull request that closes the issue, or empty. Closed stays closed; open with such a pull request stays In
# progress, since the change still carries it; open with none goes back to Ready, printed as "ready", so an agent
# that freed its claim and left a note of what is left is never the reason an issue sits In progress with nobody
# on it. Prints nothing when the issue keeps its state as it is.
# LABELS (third, the issue's labels one per line or comma separated, optional): an issue that carries a State label other than In
# progress (waiting on the owner, parked, blocked, already Ready) keeps it, so a release that ends after the coordinator or the
# agent itself set it never overwrites it (#5016); only In progress, or no State label at all, goes back to Ready.
claim_release_slug() {
  [ "$1" = open ] && [ -z "${2:-}" ] || return 0
  cs_st=$(printf '%s\n' "${3:-}" | tr ',' '\n' | tr -d '\r' | awk 'tolower($0) ~ /^state: ?/ { print }')
  if [ -n "$cs_st" ] && ! printf '%s\n' "$cs_st" | grep -qi 'in[- ]progress'; then return 0; fi
  echo ready
}

# claim_release_hold PULL PENDING [WHY]
# Whether a claim may be released while PULL (the open change that closes the issue) has its checks PENDING ("yes" when
# they have not all ended). Prints one plain line saying it is kept, or nothing when the release may go ahead: its checks
# have ended, there is no such change (PULL empty), or WHY says plainly why the agent cannot stay (#2445).
claim_release_hold() {
  [ -n "$1" ] && [ "$2" = yes ] && [ -z "${3:-}" ] || return 0
  printf 'kept: the checks on pull request #%s have not finished, so the claim stays with you; wait for them to end (a red one is yours to fix once), or release with the plain reason you cannot: claim.sh N release TOKEN "WHY"\n' "$1"
}

# A claim kept without a comment (#4930). Where the project is connected, the service holds the claim in its own state
# and answers one caller at a time, so two looks racing for one issue are put in a line there and no comment is posted:
# a claim posted as a comment is mail to the builder who wrote the issue. These two and taken_ready_holds (below) are
# the only impure functions in this file; the two need curl, node and scripts/ci/service-auth.sh, and with any of them missing say nothing, so the claim
# is a comment as before. CLAIM_HOLD_OFF=1 turns them off.

# The sign-in helper is the repository's own, found from its root whatever folder the caller is in (#5234).
sv_auth_load() {
  sal_top=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  sal_file=${sal_top:+$sal_top/}scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || sal_file=scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || return 1
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . "$sal_file"; QUEUE_SERVICE_AUTH_LOADED=1; }
}

# claim_hold ACTION ISSUE TOKEN [RUN]: ACTION is take or release. Prints "took", "held TOKEN" (another starter holds the
# issue) or "released" and returns 0; prints nothing and returns 1 when the service did not answer or does not keep the
# claim (an issue it does not hold, a claim that is a comment), so the caller goes on with a comment.
claim_hold() {
  [ -z "${CLAIM_HOLD_OFF:-}" ] || return 1
  command -v curl >/dev/null 2>&1 && command -v node >/dev/null 2>&1 || return 1
  sv_auth_load || return 1
  service_sign_in || return 1
  ch_run=; [ -z "${4:-}" ] || ch_run=",\"run\":\"$4\""
  ch_json="{\"action\":\"$1\",\"issue\":$2,\"token\":\"$3\"$ch_run}"
  ch_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 15 -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$ch_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/claim-hold" 2>/dev/null) || return 1
  [ "$(printf '%s' "$ch_out" | tail -n 1 | tr -d '\r')" = 200 ] || return 1
  ch_body=$(printf '%s' "$ch_out" | sed '$d')
  case "$ch_body" in
    *'"took":true'*) echo took ;;
    *'"took":false'*) echo "held $(printf '%s' "$ch_body" | sed -n 's/.*"holder":"\([^"]*\)".*/\1/p')" ;;
    *'"released":true'*) echo released ;;
    *) return 1 ;;
  esac
}

# claim_held_lines ISSUE: the claims the service keeps without a comment for ISSUE, as claim_comments' own lines
# ("0<TAB>EPOCH<TAB>Claim: TOKEN<TAB>RUN"; a service claim is the lowest number, since it was only made while no other
# claim lived), so every reader of an issue's claims sees them. Nothing, exit 0, when there are none to see: not
# connected, or the service says it keeps none for this caller (400, 401, 403, 404). Nothing, exit 1, when that cannot be
# known: the service did not answer, or answered that it could not. An unread claim is never "nobody holds it" (#5496).
# CLAIM_HELD_TRIES calls (one unless set), SIPNSHIP_SETTLE seconds apart, before giving up.
claim_held_lines() {
  [ -z "${CLAIM_HOLD_OFF:-}" ] || return 0
  command -v curl >/dev/null 2>&1 && command -v node >/dev/null 2>&1 || return 0
  sv_auth_load || return 0
  command -v service_sign_in >/dev/null 2>&1 || return 0
  chl_try=0
  while :; do
    if service_sign_in; then
      chl_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 15 -w '\n%{http_code}' -H @- "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/claim-lines/$1" 2>/dev/null) || chl_out=
      case "$(printf '%s' "$chl_out" | tail -n 1 | tr -d '\r')" in
        200) printf '%s\n' "$chl_out" | sed '$d' | tr -d '\r' | sed '/^$/d'; return 0 ;;
        400|401|403|404) return 0 ;;
      esac
    else
      # A run that can ask for an identity token and got none is a failed sign-in, not an unconnected project.
      [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] || return 0
    fi
    chl_try=$((chl_try + 1))
    [ "$chl_try" -lt "${CLAIM_HELD_TRIES:-1}" ] || return 1
    sleep "${SIPNSHIP_SETTLE:-3}"
  done
}

# branch_prs BRANCH: its pull requests, "REF<TAB>STATE<TAB>CARRIES" a line; fails when GitHub did not answer.
branch_prs() {
  bp_out=$(gh api "repos/{owner}/{repo}/pulls?head={owner}:$1&state=all&per_page=100" --jq "$CLAIM_CARRIES_JQ"'.[] | [.head.ref, .state, carries] | @tsv' 2>/dev/null) || return 1
  printf '%s\n' "$bp_out" | tr -d '\r' | sed '/^$/d'
}

# branches_ahead: the names of the branches, here or on origin, holding work main lacks, one a line, from one read: asking
# git branch by branch was most of the step (#7187). "*", every branch, when it cannot be read.
branches_ahead() {
  ba_out=$(gitb for-each-ref --no-merged=refs/remotes/origin/main --format='%(refname)' refs/heads refs/remotes/origin 2>/dev/null) || { echo '*'; return 0; }
  printf '%s\n' "$ba_out" | sed 's#^refs/heads/##; s#^refs/remotes/origin/##; /^$/d'
}

# branch_prs_ahead FACTS REFS: that read for every branch with work that a Ready issue of FACTS is named for, made at the
# start of a look so a slow one never holds an issue unread (#7121; a branch already in main holds nothing, #7187): "BRANCH<TAB>read" for each branch that answered, then
# "BRANCH<TAB>REF<TAB>STATE<TAB>CARRIES" for each of its pull requests.
branch_prs_ahead() {
  bpa_refs=$(printf '%s\n' "$2" | tr -d '\r' | sed 's#^refs/heads/##; s#^refs/remotes/origin/##; s#^origin/##' | sort -u)
  bpa_work=$(branches_ahead)
  [ "$bpa_work" = '*' ] || bpa_refs=$(printf '%s\n//end\n%s\n' "$bpa_work" "$bpa_refs" | awk '$0 == "//end" { two = 1; next } !two { w[$0] = 1; next } ($0 in w)')
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v refs="$bpa_refs" 'BEGIN { m = split(refs, r, "\n") } $1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { n = $2; for (i = 1; i <= m; i++) if (r[i] == "issue-" n || index(r[i], "issue-" n "-") == 1 || r[i] == "fix-" n) print r[i] }' | while IFS= read -r bpa_b; do
    bpa_prs=$(branch_prs "$bpa_b") || continue
    printf '%s\tread\n' "$bpa_b"
    [ -z "$bpa_prs" ] || printf '%s\n' "$bpa_prs" | awk -v b="$bpa_b" '{ print b "\t" $0 }'
  done
}

# branch_ready_holds FACTS REFS: the plan's hold line for each Ready issue of FACTS (board-now.sh's lines) that a branch
# named for it keeps from being claimed (#5181): claim.sh refuses an issue whose branch (issue-N, issue-N-*, fix-N) has work
# main lacks and no pull request still open on it, so a plan that proposed it took a slot, started no agent, and proposed it
# again at the next look. REFS are the branch names of this checkout and its remote-tracking refs, one a line, read once by
# the caller. A branch is read the way the claim reads it: with no commit of its own it is a leftover, and one whose pull
# requests have all ended is free; both are left out. One REST read per branch left, none for an issue without one.
branch_ready_holds() {
  # Only a Ready issue some branch is named for is read further: one pass over the board's lines and the branch names, not a few
  # processes for each of the issues that have none (#5993).
  brh_work="
$(branches_ahead)
"
  brh_only=$2; case "$brh_work" in *"
*
"*) ;; *) brh_only=$brh_work ;; esac  # a branch already in main costs its issue no processes (#7187)
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v refs="$(printf '%s\n' "$brh_only" | tr -d '\r' | sed 's#^refs/heads/##; s#^refs/remotes/origin/##; s#^origin/##')" 'BEGIN { m = split(refs, r, "\n") } $1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { n = $2; for (i = 1; i <= m; i++) if (r[i] == "issue-" n || index(r[i], "issue-" n "-") == 1 || r[i] == "fix-" n) { print n "\t" $3; break } }' | while IFS='	' read -r brh_n brh_title; do
    [ -n "$brh_n" ] || continue
    brh_bs=$(printf '%s\n' "$2" | tr -d '\r' | sed 's#^refs/heads/##; s#^refs/remotes/origin/##; s#^origin/##' | awk -v n="$brh_n" '$0 == "issue-" n || index($0, "issue-" n "-") == 1 || $0 == "fix-" n' | sort -u)
    [ -n "$brh_bs" ] || continue
    brh_prs=""; brh_live=""; brh_short=""
    brh_unread=${BRANCH_HOLD_UNREAD:-}
    if [ -n "$brh_unread" ] && [ -n "${BRANCH_UNREAD_FILE:-}" ]; then  # a branch left unread for BRANCH_UNREAD_LOOKS looks running is read at the next one however short of time it is, so a long plan never holds an issue for good (#6870)
      brh_seen=$(awk -F'\t' -v n="$brh_n" '$1 == n { print $2 }' "$BRANCH_UNREAD_FILE" 2>/dev/null | tr -d '\r' | head -n 1); brh_seen=${brh_seen:-0}
      if [ "$brh_seen" -ge "${BRANCH_UNREAD_LOOKS:-3}" ] 2>/dev/null; then brh_unread=""; brh_seen=0; else brh_seen=$((brh_seen + 1)); fi
      mkdir -p "$(dirname "$BRANCH_UNREAD_FILE")" 2>/dev/null; { awk -F'\t' -v n="$brh_n" '$1 != n && NF' "$BRANCH_UNREAD_FILE" 2>/dev/null; [ "$brh_seen" -eq 0 ] || printf '%s\t%s\n' "$brh_n" "$brh_seen"; } > "$BRANCH_UNREAD_FILE.tmp" 2>/dev/null && mv "$BRANCH_UNREAD_FILE.tmp" "$BRANCH_UNREAD_FILE"
    fi
    for brh_b in $brh_bs; do
      case "$brh_work" in *"
*
"*|*"
$brh_b
"*) ;; *) continue ;; esac
      brh_pr=""
      if printf '%s\n' "${BRANCH_PRS_AHEAD:-}" | grep -qx "$brh_b	read"; then brh_pr=$(printf '%s\n' "$BRANCH_PRS_AHEAD" | awk -F'\t' -v b="$brh_b" '$1 == b && $2 != "read" { sub(/^[^\t]*\t/, ""); print }')
      elif [ -z "$brh_unread" ]; then brh_pr=$(branch_prs "$brh_b")
      else brh_short=yes; fi
      brh_live="$brh_live$brh_b
"
      brh_prs="$brh_prs$brh_pr
"
    done
    [ -n "$brh_live" ] || continue
    if [ -n "$brh_short" ]; then  # a look short of time cannot ask whether the branch's pull requests ended (#6814): the branch holds the issue, and the line says so
      brh_nm=$(printf '%s' "$brh_live" | head -n 1)
      printf 'hold\t%s\t%s\tThe branch %s already has work on it; this look was short of time to check whether its pull request ended, so the issue is held until a later look reads it\n' "$brh_n" "$brh_title" "$brh_nm"
      continue
    fi
    printf '%s\n' "$brh_prs" | awk -F'\t' '$2 == "open" { f = 1 } END { exit !f }' && continue  # an open pull request is the pull request's own hold
    brh_why=$(claim_busy_reason "$brh_n" "" "$brh_live" "$brh_prs")
    case "$brh_why" in "a branch ("*) ;; *) continue ;; esac
    brh_nm=${brh_why#a branch (}; brh_nm=${brh_nm%%)*}
    printf 'hold\t%s\t%s\tThe branch %s already has work on it and no open pull request, so an agent would be turned away at its claim; it starts once a person carries on from that branch or removes it\n' "$brh_n" "$brh_title" "$brh_nm"
  done
}

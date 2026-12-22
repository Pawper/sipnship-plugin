#!/bin/sh
# Claim an issue before an agent starts on it, so a second starter sees the first (specs/023-drive-on-work).
# Every starter calls this first: the scheduled drive, the wake, a Start now press, the agent itself.
#
# Usage, from the project root:
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/claim.sh" ISSUE claim [TOKEN]   claim it; prints "claimed TOKEN" (exit 0) or "taken: WHY" (exit 1)
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/claim.sh" ISSUE check [TOKEN]   only look: "free" (exit 0) or "taken: WHY" (exit 1); an agent's first step, with the token it was given (its own claim is no reason to stop)
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/claim.sh" ISSUE claim|check [TOKEN] fix PR   a fix agent's form (#3841): the open pull request PR and its branch are the change the agent was sent to fix, so they are no reason to stop; any other pull request, branch or live claim still is, so a second starter is refused, and so is another worktree that has the change's branch out with work not yet pushed, changed within the claim's time limit (an older one only gets a note naming it). Every agent sent to a pull request takes this claim first, one sent only to merge main in too
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/claim.sh" ISSUE release TOKEN [WHY]   end the claim, when the agent is done; kept ("kept: ...", exit 1) while an open pull request that closes the issue has checks still running, unless WHY (or CLAIM_RELEASE_REASON) says plainly why the agent cannot stay, which is left on the pull request (#2445)
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/claim.sh" N,M claim|check|release [TOKEN] [WHY]   a unit of several issues as one (#5311): claim takes every issue under one token or none, giving back what it got when one is taken ("taken: #M: WHY", exit 1); check and release go through each
# An issue is taken when it is closed, an open pull request closes it, a branch named for it exists, or
# another live claim (under four hours old; CLAIM_TTL seconds, unless its starter's run has already
# completed, #2328) is older than this one, or a plain "Taken by" note stands on it (claim-lib.sh, #5202; the holder of
# the live claim passes its own check). REST only.
here=$(dirname "$0")
. "$here/../../hooks/scripts/lib.sh"
. "$here/../../hooks/scripts/board-checks-lib.sh"
. "$here/round-state-lib.sh"
. "$here/claim-lib.sh"; . "$here/paused-lib.sh"
. "$here/empty-round-lib.sh"  # what an agent that built nothing said (#3791)
. "$here/left-lib.sh"  # ask_open_in: an ask with no answer after it (#5016)
. "$here/stale-lib.sh"
. "$here/app-post-lib.sh"  # the notes it leaves, other than the claim itself, are posted by the app (#3320)
# A token of the drive's own, when the owner has set one up (as the queue
# does, QUEUE_MERGE_TOKEN): every starter calls this first, the agent
# itself included, so this one line gives an identity of its own to both
# (#2863).
[ -z "${SIPNSHIP_DRIVE_TOKEN:-}" ] || export GH_TOKEN="$SIPNSHIP_DRIVE_TOKEN"
type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-120}" git "$@"; else git "$@"; fi; }
usage() { echo "usage: claim.sh ISSUE claim [TOKEN] [fix PR] | check [TOKEN] [fix PR] | release TOKEN [WHY]" >&2; exit 2; }
# A unit of several issues (#5311): each is run through this same script, lowest number first, so the claim is whole or
# not made at all, and of two starters on one unit the one refused the first issue holds nothing.
case "${1:-}" in
  *,*)
    case "$1" in *[!0-9,]*) usage ;; esac
    unit=$(printf '%s\n' "$1" | tr ',' '\n' | sed '/^$/d' | sort -n -u)
    [ -n "$unit" ] || usage
    case " ${3:-} ${4:-} " in *" fix "*) usage ;; esac  # a fix agent is sent to one change and claims its one issue
    case "${2:-}" in
      claim)
        token=${3:-$$-$(date +%s)}; got=
        for u in $unit; do
          u_out=$(sh "$0" "$u" claim "$token"); u_rc=$?
          u_why=$(printf '%s\n' "$u_out" | tail -n 1)
          if [ "$u_rc" -ne 0 ] || [ "$u_why" != "claimed $token" ]; then
            for g in $got; do sh "$0" "$g" drop "$token" >/dev/null || echo "note: the claim on #$g could not be given back; release it with: claim.sh $g release $token" >&2; done
            echo "taken: #$u: ${u_why#taken: }"; exit 1
          fi
          got="$got $u"
        done
        echo "claimed $token"; exit 0 ;;
      check)
        for u in $unit; do
          u_out=$(sh "$0" "$u" check "${3:-}") || { u_why=$(printf '%s\n' "$u_out" | tail -n 1); echo "taken: #$u: ${u_why#taken: }"; exit 1; }
        done
        echo free; exit 0 ;;
      release)
        [ -n "${3:-}" ] || usage
        u_all=0
        for u in $unit; do
          u_out=$(sh "$0" "$u" release "$3" ${4:+"$4"}) || u_all=1
          printf '#%s: %s\n' "$u" "$u_out"
        done
        exit "$u_all" ;;
      *) usage ;;
    esac ;;
  ''|*[!0-9]*) usage ;;
esac
issue=$1; mode=${2:-}
# The fix form (#3841): "claim|check [TOKEN] fix PR". tokarg is the token, whichever place it is in.
fixpr=; tokarg=${3:-}
if [ "$tokarg" = fix ]; then fixpr=${4:-}; tokarg=; elif [ "${4:-}" = fix ]; then fixpr=${5:-}; fi
case "$fixpr" in *[!0-9]*) usage ;; esac
[ "$mode" = check ] || [ "$mode" = claim ] || fixpr=
ttl=${CLAIM_TTL:-14400}
command -v gh >/dev/null 2>&1 || { echo "taken: gh is not available, so the claim cannot be checked"; exit 1; }

# The claim and release comments and the "Taken by" notes, oldest first: ID, epoch second, first line, and the run its own second
# line names ("Run: ID", left by this script when GITHUB_RUN_ID is set, so a reader can tell a claim whose
# starter has ended apart from one still running, #2328).
claim_comments() {
  gh api "repos/{owner}/{repo}/issues/$issue/comments?per_page=100&sort=created&direction=desc" --jq '[.[] | select((.body | test("^Claim(: | released: )")) or '"$TAKEN_NOTE_JQ"')] | reverse | .[] | [.id, (.created_at | fromdateiso8601), (.body | split("\n")[0]), ((.body | capture("(?m)^Run: (?<r>[0-9]+)$")?.r) // "")] | @tsv' 2>/dev/null
  claim_held_lines "$issue"  # claims the service keeps without a comment (#4930)
}
# Which of COMMENTS' named runs have completed, over REST, one call per distinct run (#2328): a starter's run
# that has ended means nobody is really on the issue, whatever the four-hour TTL still allows.
claim_ended_runs() {
  for cr_r in $(claim_run_ids "$1"); do
    cr_st=$(gh api "repos/{owner}/{repo}/actions/runs/$cr_r" --jq .status 2>/dev/null)
    if [ "$cr_st" = completed ]; then echo "$cr_r"; fi
  done
}
# claim_worktrees BRANCH MINUTES: each other worktree of this checkout with BRANCH out and work not pushed (files its
# status lists, or commits its remote-tracking branch lacks), one line each: "live<TAB>PATH" while its HEAD reflog or a file
# its status lists changed within MINUTES (an agent is at work there), else "old<TAB>PATH<TAB>KIND<TAB>SHORT HASHES": KIND
# "behind" when its index differs from the branch's commit (the branch moved on under it: what it lists is no one's work,
# only an old checkout), "left" when only uncommitted files nobody has touched lately remain, "clean" with none; HASHES the branch's own
# commits its remote lacks. A worktree whose git read fails, or whose top level is not itself (a folder that lost its .git
# link inside another checkout reads as that checkout), holds nothing. Status is read without optional locks.
claim_worktrees() {
  [ -n "$1" ] || return 0
  cw_here=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  gitb worktree list --porcelain 2>/dev/null | tr -d '\r' | awk -v b="refs/heads/$1" 'index($0, "worktree ") == 1 { p = substr($0, 10) } $0 == "branch " b { print p }' | while IFS= read -r cw_p; do
    [ -n "$cw_p" ] && [ -d "$cw_p" ] && [ "$cw_p" != "$cw_here" ] || continue
    [ "$(gitb -C "$cw_p" rev-parse --show-toplevel 2>/dev/null | tr -d '\r')" = "$cw_p" ] || continue
    cw_st=$(gitb --no-optional-locks -C "$cw_p" status --porcelain 2>/dev/null | tr -d '\r')
    cw_new=$(gitb -C "$cw_p" rev-list --abbrev-commit "refs/remotes/origin/$1..HEAD" 2>/dev/null | tr -d '\r' | tr '\n' ' ' | sed 's/ *$//')
    [ -n "$cw_st" ] || [ -n "$cw_new" ] || continue
    cw_gd=$(gitb -C "$cw_p" rev-parse --absolute-git-dir 2>/dev/null | tr -d '\r')
    cw_live=
    [ -z "$cw_gd" ] || cw_live=$( { printf '%s\n' "$cw_gd/logs/HEAD"; printf '%s\n' "$cw_st" | cut -c4- | sed 's/.* -> //; s/^"//; s/"$//' | head -n 200 | while IFS= read -r cw_f; do [ -z "$cw_f" ] || printf '%s/%s\n' "$cw_p" "$cw_f"; done; } | while IFS= read -r cw_f; do [ -e "$cw_f" ] && find "$cw_f" -prune -mmin "-$2" 2>/dev/null | head -n 1; done | head -n 1)
    cw_kind=clean; [ -z "$cw_st" ] || { cw_kind=left; gitb --no-optional-locks -C "$cw_p" diff --cached --quiet 2>/dev/null || cw_kind=behind; }
    if [ -n "$cw_live" ]; then printf 'live\t%s\n' "$cw_p"; else printf 'old\t%s\t%s\t%s\n' "$cw_p" "$cw_kind" "$cw_new"; fi
  done
}
# claim_noted COMMENTS: why a "Taken by" note holds the issue now, or nothing (#5202).
claim_noted() {
  cn_line=$(taken_standing "$1" "$(date +%s)" "${TAKEN_TTL:-86400}" "$issue")
  [ -z "$cn_line" ] || taken_why "$(printf '%s' "$cn_line" | cut -f2)" "$(printf '%s' "$cn_line" | cut -f3)"
}
# Why the issue already has work, or nothing.
claim_busy() {
  state=$(gh api "repos/{owner}/{repo}/issues/$issue" --jq .state 2>/dev/null) || { echo "the issue could not be read"; return 0; }
  [ "$state" = open ] || { echo "the issue is not open"; return 0; }
  why=$(paused_issue_why "$issue"); [ -z "$why" ] || { echo "$why"; return 0; }  # no starter takes a paused issue (#3663, #3794)
  pulls=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.number, ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(","))] | @tsv' 2>/dev/null)
  # A fix agent's own change (#3841): its pull request and its branch are what it was sent to fix, not other work.
  fix_head=
  if [ -n "$fixpr" ]; then
    pulls=$(printf '%s\n' "$pulls" | tr -d '\r' | awk -F'\t' -v f="$fixpr" '$1 != f')
    fix_head=$(gh api "repos/{owner}/{repo}/pulls/$fixpr" --jq .head.ref 2>/dev/null | tr -d '\r')
    # Another worktree of this checkout with the change's branch out and work not yet pushed, changed within the claim's
    # own time limit, is an agent still on it: a second one that reset the branch to the remote would drop that work, so it
    # stops here instead. An older one is a folder nobody uses: a note (on stderr) names it as one to leave alone, never
    # as holding work, and names the branch's own commits not yet pushed, which working from its newest commit keeps.
    cb_wts=$(claim_worktrees "$fix_head" "$(( ttl / 60 ))")
    printf '%s\n' "$cb_wts" | awk -F'\t' -v b="$fix_head" -v h="$(( ttl / 3600 ))" '$1 == "old" {
      printf "note: an old worktree (%s) has the branch %s out, %s; it is no agent. Leave it alone: never stage or commit anything in it, and work from the branch'"'"'s newest commit in a worktree of your own%s\n", $2, b, ($3 == "behind" ? "its checkout behind the branch'"'"'s newest commit (what it lists as changed is only that)" : ($3 == "left" ? "with uncommitted files nobody has changed for over " h " hours" : "with nothing of its own in it")), ($4 != "" ? ". The branch has commits not yet pushed: " $4 "; they are on the branch itself, so its newest commit keeps them" : "") }' >&2
    cb_wt=$(printf '%s\n' "$cb_wts" | awk -F'\t' '$1 == "live" { print $2; exit }')
    [ -z "$cb_wt" ] || { echo "a worktree ($cb_wt) has its branch ($fix_head) out with work not yet pushed, changed in the last $(( ttl / 3600 )) hours"; return 0; }
  fi
  branches=$( { gitb ls-remote --heads origin "issue-$issue" "issue-$issue-*" "fix-$issue" 2>/dev/null | sed 's#.*refs/heads/##'; git branch --list "issue-$issue" "issue-$issue-*" "fix-$issue" 2>/dev/null | sed 's/^[*+ ]*//'; } )
  # Every pull request of this branch, any state (a squash merge leaves no commit of the branch's own that main lacks,
  # so a branch whose only pull requests ended is free of its claim, whatever it is named, #2259).
  # Asked per branch by name (head=OWNER:BRANCH), never by paging the newest pull requests, so a branch whose pull
  # request is older than any page still reads as ended (#3360).
  pr_branches=
  [ -z "$fix_head" ] || branches=$(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | awk -v h="$fix_head" '$0 != h')
  for cb_b in $(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | sort -u); do
    pr_branches="$pr_branches$(gh api "repos/{owner}/{repo}/pulls?head={owner}:$cb_b&state=all&per_page=100" --jq '.[] | [.head.ref, .state, ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(","))] | @tsv' 2>/dev/null)
"
  done
  # A branch named for the issue whose every commit is already on main and that has no pull request, open or closed, is a
  # leftover nobody works on (#4817): it is no reason to refuse, in any form of the claim; a note names it instead. One with a
  # commit main lacks, or a pull request, still counts.
  for cb_b in $(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | sort -u); do
    printf '%s\n' "$pr_branches" | tr -d '\r' | awk -F'\t' -v b="$cb_b" '$1 == b { f = 1 } END { exit !f }' && continue
    cb_own=
    for cb_ref in "refs/heads/$cb_b" "refs/remotes/origin/$cb_b"; do
      gitb rev-parse -q --verify "$cb_ref" >/dev/null 2>&1 || continue
      cb_n=$(gitb rev-list --count "refs/remotes/origin/main..$cb_ref" 2>/dev/null | tr -d '\r')
      case "$cb_n" in ''|*[!0-9]*) cb_own=unknown ;; 0) ;; *) cb_own=yes ;; esac
    done
    [ -z "$cb_own" ] || continue
    gitb rev-parse -q --verify refs/heads/$cb_b >/dev/null 2>&1 || gitb rev-parse -q --verify "refs/remotes/origin/$cb_b" >/dev/null 2>&1 || continue
    echo "note: the branch $cb_b has no commit of its own and no pull request; it is a leftover, not work, so it does not stop this claim" >&2
    branches=$(printf '%s\n' "$branches" | tr -d '\r' | sed 's#^refs/heads/##; s#^origin/##' | awk -v h="$cb_b" '$0 != h')
  done
  claim_busy_reason "$issue" "$pulls" "$branches" "$pr_branches"
}

# claim_end TOKEN SAY: end this issue's claim and nothing else. The release is the claim's own comment, edited in
# place: an edit sends the builder no email, a new comment does (#4905). Only when that comment cannot be edited (not
# listed, or neither sign-in may) is a new note left. A claim the service keeps without a comment is ended there (#4930).
claim_end() {
  ce_body="Claim released: $1
$2"
  if [ "$(claim_hold release "$issue" "$1")" = released ]; then return 0; fi
  ce_cid=$(claim_comments | tr -d '\r' | awk -F'\t' -v t="Claim: $1" '$3 == t { print $1; exit }')
  if [ -n "$ce_cid" ] && { app_patch_claim_text "$ce_cid" "$ce_body" service || app_patch_claim_text "$ce_cid" "$ce_body" gh; } >/dev/null 2>&1; then return 0; fi
  app_post_note_text "$issue" "$ce_body" "the drive"
}

case "$mode" in
  check)
    why=$(claim_busy)
    comments=$(claim_comments)
    win=$(claim_winner "$comments" "$(date +%s)" "$ttl" "$(claim_ended_runs "$comments")")
    # A branch named for the issue is the normal result of the starter's own claim (claim, then worktree, then
    # the agent's check), so when the live claim carries the token given, the branch is explained and no reason to
    # stop; a closed issue or an open pull request still is (#2420).
    case "$why" in "a branch ("*) [ -n "$tokarg" ] && [ "$win" = "$tokarg" ] && why="" ;; esac
    [ -z "$why" ] || { echo "taken: $why"; exit 1; }
    [ -z "$win" ] || [ "$win" = "$tokarg" ] || { echo "taken: another starter claimed it ($win)"; exit 1; }
    # The note never stops the agent whose own claim holds the issue: its starter may have written it.
    [ -n "$win" ] || why=$(claim_noted "$comments")
    [ -z "$why" ] || { echo "taken: $why"; exit 1; }
    echo free ;;
  claim)
    token=${tokarg:-$$-$(date +%s)}
    why=$(claim_busy)
    [ -z "$why" ] || { echo "taken: $why"; exit 1; }
    comments=$(claim_comments)
    win=$(claim_winner "$comments" "$(date +%s)" "$ttl" "$(claim_ended_runs "$comments")")
    [ -z "$win" ] || { echo "taken: another starter claimed it ($win)"; exit 1; }
    why=$(claim_noted "$comments")
    [ -z "$why" ] || { echo "taken: $why"; exit 1; }
    # The run that makes this claim, so a later reader can tell it apart from one whose starter ended (#2328);
    # empty outside GitHub Actions (an interactive session, the desktop app), which the four-hour TTL still governs.
    run_line=""
    [ -n "${GITHUB_RUN_ID:-}" ] && run_line="
Run: $GITHUB_RUN_ID"
    # Where the service keeps claims, the claim is kept there with no comment (#4930): a comment is mail to the builder, and the service
    # puts two looks racing for one issue in a line. It answers who holds the issue; with no answer the claim is a comment, as before.
    if hold_say=$(claim_hold take "$issue" "$token" "${GITHUB_RUN_ID:-}"); then
      case "$hold_say" in
        took) echo "claimed $token"; exit 0 ;;
        held*) echo "taken: another starter claimed it first (${hold_say#held })"; exit 1 ;;
      esac
    fi
    mine_out=$(app_post_claim_text "$issue" "Claim: $token
An agent is about to start on this issue; nothing else should start one.${run_line}") || { echo "taken: the claim could not be posted"; exit 1; }
    mine=$(printf '%s\n' "$mine_out" | tail -n 1 | cut -f1)
    mine_via=$(printf '%s\n' "$mine_out" | tail -n 1 | cut -f2)
    # Who holds the issue is read only from a list that holds this claim: a list read right after the post may not show it
    # yet, and a claim that reads "nobody holds it" stands down to no one (#4861: a release stayed unopened for hours
    # because every look's claim did). Up to six reads, CLAIM_SEE_SECONDS apart; a claim never seen is given back, saying so.
    cs_try=0; cs_seen=yes
    case "$mine" in ''|*[!0-9]*) ;; *) cs_seen=no ;; esac
    while :; do
      comments=$(claim_comments)
      [ "$cs_seen" = yes ] && break
      printf '%s\n' "$comments" | awk -F'\t' -v id="$mine" '$1 == id { f = 1 } END { exit !f }' && { cs_seen=yes; break; }
      cs_try=$((cs_try + 1)); [ "$cs_try" -lt 6 ] || break
      sleep "${CLAIM_SEE_SECONDS:-1}"
    done
    if [ "$cs_seen" != yes ]; then
      app_patch_claim_text "$mine" "Claim released: $token
This claim was not listed on the issue after $cs_try reads, so it could not be confirmed." "$mine_via" >/dev/null 2>&1
      echo "taken: the claim could not be confirmed (it was not listed after $cs_try reads)"; exit 1
    fi
    win=$(claim_winner "$comments" "$(date +%s)" "$ttl" "$(claim_ended_runs "$comments")")
    if [ "$win" = "$token" ]; then echo "claimed $token"; exit 0; fi
    app_patch_claim_text "$mine" "Claim released: $token
Another starter claimed this issue first.
Held by: ${win:-no live claim in the list}" "$mine_via" >/dev/null 2>&1
    echo "taken: another starter claimed it first (${win:-unknown})"; exit 1 ;;
  holder)
    # Only a look: who holds the issue and for how long, "TOKEN<TAB>SECONDS", or nothing when no live claim holds it (#4861).
    comments=$(claim_comments)
    win=$(claim_winner "$comments" "$(date +%s)" "$ttl" "$(claim_ended_runs "$comments")")
    if [ -n "$win" ]; then
      h_at=$(printf '%s\n' "$comments" | awk -F'\t' -v t="Claim: $win" '$3 == t { print $2; exit }')
      case "$h_at" in ''|*[!0-9]*) h_at=$(date +%s) ;; esac
      printf '%s\t%s\n' "$win" "$(( $(date +%s) - h_at ))"
    fi ;;
  release)
    [ -n "${3:-}" ] || usage
    # An agent that opened a change stays with it until its checks have ended, or says plainly why it cannot (#2445): a claim freed on
    # a change whose checks are still running leaves a red one nobody is on.
    # "release TOKEN fix PR [WHY]", written by analogy with the claim form, is the same release: "fix PR" is no reason.
    if [ "${4:-}" = fix ]; then rel_why=${6:-${CLAIM_RELEASE_REASON:-}}; else rel_why=${4:-${CLAIM_RELEASE_REASON:-}}; fi
    rel_pr=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.number, .head.sha, ((.body // "") | [scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(","))] | @tsv' 2>/dev/null | tr -d '\r' | awk -F'\t' -v n="$issue" '{ k = split($3, a, ","); for (i = 1; i <= k; i++) if (a[i] == n) { print $1 "\t" $2; exit } }')
    if [ -n "$rel_pr" ]; then
      rel_n=$(printf '%s' "$rel_pr" | cut -f1); rel_sha=$(printf '%s' "$rel_pr" | cut -f2)
      rel_pending=$(checks_pending "$(head_check_lines "$rel_sha")")
      rel_say=$(claim_release_hold "$rel_n" "$rel_pending" "$rel_why")
      if [ -n "$rel_say" ]; then echo "$rel_say"; exit 1; fi
      if [ "$rel_pending" = yes ] && [ -n "$rel_why" ]; then
        app_post_note_text "$rel_n" "The agent that opened this change is leaving before its checks ended, because: $rel_why" "the agent that opened it"
      fi
    fi
    # The State label is set here, by the script, not left for the agent to remember (#2441): closed stays
    # closed; open with a change that closes it (rel_pr above) stays In progress; open with nothing that closes
    # it goes back to Ready, whatever note of what is left the agent already left as a comment.
    rel_pr_num=$(printf '%s' "$rel_pr" | cut -f1)
    rel_info=$(gh api "repos/{owner}/{repo}/issues/$issue" --jq '[.state, (.labels | map(.name) | join(","))] | @tsv' 2>/dev/null)
    rel_slug=$(claim_release_slug "$(printf '%s' "$rel_info" | cut -f1)" "$rel_pr_num" "$(printf '%s' "$rel_info" | cut -f2)")
    # An agent that ends with an ask nobody has answered leaves the issue waiting on the builder in this same step, so the ask is
    # posted once and no later round starts it again (#5016).
    if [ "$rel_slug" = ready ]; then
      rel_cm=$(gh api "repos/{owner}/{repo}/issues/$issue/comments?per_page=100" --jq '.[] | .body | gsub("\r"; "") | gsub("\n"; "\\n")' 2>/dev/null) || rel_cm=
      [ "$(ask_open_in "$rel_cm")" != yes ] || rel_slug=waiting-on-owner
    fi
    if [ -n "$rel_slug" ]; then
      stale_labels_json "$(printf '%s' "$rel_info" | cut -f2 | tr ',' '\n')" "$rel_slug" | gh api -X PUT "repos/{owner}/{repo}/issues/$issue/labels" --input - >/dev/null 2>&1
    fi
    # An agent that finds it was started on something that should wait says so in one line, so a second start does not repeat the first (#3367).
    if [ -z "$rel_pr" ] && [ -n "$rel_why" ]; then
      app_post_note_text "$issue" "$(empty_round_note "$rel_why")" "the agent that was started on it"
      [ "$rel_slug" != ready ] || empty_round_log "$issue" "$rel_why"  # the drive's log says the round built nothing (#5364)
      [ "$(empty_round_fault "$rel_why")" != yes ] || echo "start-again $issue"  # the agent never got to work: start it again now (#3791)
    fi
    if claim_end "$3" "The agent is done with this issue."; then echo "released $3"; else echo "could not release $3" >&2; exit 1; fi ;;
  drop)
    # A unit's claim that was not won whole gives this one back: no label, no note that nothing was built (#5311).
    [ -n "${3:-}" ] || usage
    claim_end "$3" "Another issue of its unit is taken, so this claim is given back." ;;
  *) usage ;;
esac

#!/bin/sh
# Read the approval for the latest proposal on the project's drive issue.
# Read-only: it prints the approved goals, or says there is nothing to do.
#
# The drive issue is the open issue labeled "drive". A proposal is a comment
# that starts with "Proposal". An approval is the newest comment after that
# proposal written by someone other than the proposer, whose first line is
# "all", "none", a list of numbers, or "all but" a list, with a short lead-in or ending around it
# ("yes, 1 and 2", "ok all", "start 2 please"); reply-lib.sh tells the forms, and the drive's own notes, apart.
#
# Auto Drive: when the drive issue carries the label drive:auto, approval is
# standing. The latest proposal is approved whole, with no reply needed, and
# the last line says "approved by Auto Drive". Without the label, the
# proposal waits for a reply as above. The issue and its labels come from
# one REST call.
#
# "Start this round": a reply "Queue request: start-round by LOGIN" (the
# dashboard's button) approves the latest proposal whole, at once. A newer
# proposal that still holds some of the work pressed for carries it (#2928).
#
# One round, taking new units (#2122): a dispatch whose unit shares no area with a unit
# running in the started round joins it at once (join-round-lib.sh). While the latest
# started round on the drive issue
# (its sipnship-proposal marker) still has issues In progress, or a unit
# whose pull request is still open, approved
# dispatch goals wait and a "held:" line says so; landing, fixing and
# asking go ahead. Only the newest two pages of comments are read.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/approval.sh"
# Prints: the approved goal lines, one per line, then "approved by NAME"; or
# one line saying why there is nothing: no drive issue, no proposal, no
# reply yet, or a reply that approved nothing.
here=$(dirname "$0")
. "$here/drive-lib.sh"
. "$here/auto-lib.sh"
. "$here/round-lib.sh"
. "$here/areas-lib.sh"; . "$here/unlisted-lib.sh"
. "$here/join-round-lib.sh"
. "$here/comment-lib.sh"; . "$here/no-goal-lib.sh"
. "$here/round-state-lib.sh"
. "$here/wake-lib.sh"
. "$here/dead-round-lib.sh"
. "$here/worktree-access-lib.sh"; . "$here/commands-access-lib.sh"
. "$here/done-lib.sh"; . "$here/dropped-lib.sh"; . "$here/held-running-lib.sh"; . "$here/closed-lib.sh"
. "$here/settle-lib.sh"
. "$here/claim-lib.sh"; . "$here/taken-lib.sh"
. "$here/comments-page-lib.sh"; . "$here/idle-lib.sh"; . "$here/press-lib.sh"
. "$here/left-lib.sh"; . "$here/open-change-lib.sh";. "$here/reply-lib.sh"; . "$here/area-plan-lib.sh"; . "$here/bundle-lib.sh"; . "$here/guess-lib.sh"; . "$here/claim-holders-lib.sh"; . "$here/approval-time-lib.sh"; . "$here/add-only-lib.sh"; . "$here/fit-lib.sh"; . "$here/clash-lib.sh"; . "$here/running-files-lib.sh"; . "$here/fix-head-lib.sh"; . "$here/unready-lib.sh"

. "$here/gh-limit-lib.sh"
gh_out=$(gh_signed_out_why); [ -z "$gh_out" ] || { echo "nothing: $gh_out"; exit 0; }
ap_begin; ap_cutoff=$(carry_cutoff)  # the check's own clock and the oldest proposal a newer look still carries (approval-time-lib.sh, #5840)

rm -f .scratch/drive/reply-answer.txt 2>/dev/null
drive_line=$(drive_issue_line)
auto=$(auto_drive_state "$drive_line"); ap_cut_gate  # a read cut for time is said by name, never read as nothing there (approval-time-lib.sh, #6010)
[ "$auto" != failed ] || { gh_why=$(gh_limit_why); echo "nothing: the lookup of the drive issue failed, so no reply could be read; ${gh_why:-try again}"; exit 0; }
[ "$auto" != none ] || { echo "nothing: no open issue labeled drive"; exit 0; }
issue=${auto#* }; auto=${auto%% *}
count=$(printf '%s\n' "$drive_line" | head -n 1 | cut -f3)

me=$(gh api user --jq .login 2>/dev/null)
tab=$(printf '\t')
# The newest comments: the last two pages of 100, since GitHub lists oldest first.
comments=""
for page in $(comment_pages "$count"); do
  comments="${comments}$(gh api "repos/{owner}/{repo}/issues/$issue/comments?per_page=100&page=$page" --jq '.[] | [.created_at, .user.login, (.body | gsub("\t"; " ") | gsub("\r"; ""))] | @tsv' 2>/dev/null)
"
done
comments=$(without_bare_path_comments "$(printf '%s\n' "$comments" | sed '/^$/d')")  # a body that is only a file name is no reply
comments=$(without_sample_rounds "$(areas_read .claude/areas.txt)" "$comments"); . "$here/round-said-lib.sh"; comments=$(units_in_review "$comments" "$here")  # a sample round a test run posted is read past (#5850)
narrow_running "$(areas_read .claude/areas.txt)" "$comments"  # a wide running unit is compared as the plan compared it (#6784)
ap_cut_gate; [ -n "$comments" ] || { echo "nothing: no proposal on issue $issue yet"; exit 0; }
ap_stage "comments read"
proposal=""; proposal_at=""; reply=""; reply_by=""
# Walk the comments in order; keep the last proposal and the last reply after it.
# A round published for the dashboard (publish-round.sh's marker) is a
# proposal too, one dispatch goal per unit, unless it only repeats the
# numbered proposal before it; a started round that shares an issue with the
# proposal is that proposal started, so no earlier reply approves it again.
state=$(printf '%s\n' "$comments" | awk -F'\t' -v me="$me" -v auto="$auto" -v cutoff="$ap_cutoff" "$reply_awk$carry_awk"'
  function marker_goals(b,   j, s, out) {
    j = b; sub(/.*sipnship-proposal /, "", j); sub(/"held":.*/, "", j); out = ""
    while (match(j, /"issues":\[[0-9, ]*\]/)) {
      s = substr(j, RSTART + 10, RLENGTH - 11); gsub(/ /, "", s); gsub(/,/, " ", s)
      if (s != "") out = out "dispatch " s "\n"
      j = substr(j, RSTART + RLENGTH)
    }
    return out
  }
  function dispatched(lines,   n, a, i, s, m, w, k, t, x) {
    t = " "; n = split(lines, a, "\n")
    for (i = 1; i <= n; i++) {
      s = a[i]; sub(/^[0-9]+\. /, "", s)
      if (s !~ /^dispatch /) continue
      m = split(substr(s, 10), w, /[ \t]+/)
      for (k = 1; k <= m && w[k] ~ /^[0-9]+:?$/; k++) { x = w[k]; sub(/:$/, "", x); t = t x " "; if (x != w[k]) break }
    }
    return t
  }
  # A numbered proposal and the round published after it in the same tick:
  # the round names the dispatches, the proposal keeps every other goal
  # (drain, merge, fix, audit, release), renumbered.
  # A dispatch the proposal wrote for the same issues keeps its own words (a "First:" field), so a fix for main still leads.
  # The goal as its issues in ascending order, so a bundle is the same goal in any order (#2341).
  function gkey(t,   n, a, i, j, v, o) { n = split(t, a, " "); for (i = 3; i <= n; i++) { v = a[i]; for (j = i - 1; j > 1 && a[j] + 0 > v + 0; j--) a[j + 1] = a[j]; a[j + 1] = v } o = ""; for (i = 1; i <= n; i++) o = o (i > 1 ? " " : "") a[i]; return o }
  function merge_round(prop, gl,   n, a, i, line, s, out, c, m, g, k, was) {
    n = split(prop, a, "\n"); out = ""; c = 0; delete was
    for (i = 1; i <= n; i++) {
      line = a[i]; s = line
      if (line ~ /^[0-9]+\. /) {
        sub(/^[0-9]+\. /, "", s)
        if (s ~ /^dispatch /) { if (match(s, /^dispatch [0-9]+( [0-9]+)*/)) was[gkey(substr(s, 1, RLENGTH))] = s; continue }
        line = (++c) ". " s
      }
      out = out (out == "" ? "" : "\n") line
    }
    m = split(gl, g, "\n")
    for (i = 1; i <= m; i++) if (g[i] != "") out = out (out == "" ? "" : "\n") (++c) ". " ((gkey(g[i]) in was) ? was[gkey(g[i])] : g[i])
    return out
  }
  function shares(a, b,   n, x, i) { n = split(a, x, " "); for (i = 1; i <= n; i++) if (index(b, " " x[i] " ")) return 1; return 0 }
  function within(a, b,   n, x, i) { n = split(a, x, " "); if (n == 0) return 0; for (i = 1; i <= n; i++) if (!index(b, " " x[i] " ")) return 0; return 1 }
  # A newer proposal ends a reply, never a Start press: the press keeps the round the builder was shown, and press_filter starts only that (#2928, #3564).
  function drop() { if (pressed == "") { reply = ""; by = "" } }
  {
    body = $3
    gsub(/\\n/, "\n", body)
    if (index(body, "sipnship-proposal {")) {
      goals = marker_goals(body); named = dispatched(goals)
      if (index(body, "\"status\":\"started\"")) {
        # The same round published as started again (a pull request number filled in) is a refresh, not a newer start: it spends no later proposal.
        refresh = (named in seenstart); seenstart[named] = 1; if (!refresh) drop_carried(named)
        if (!refresh && proposal != "" && shares(named, pissues " " pressed)) { proposal = ""; pissues = " "; reply = ""; by = ""; pressed = "" }
        if (!refresh && mk && shares(named, mknamed)) { mk = 0; mkgoals = ""; mknamed = " " }
        next
      }
      # The latest proposed round on the Work tab: whatever is approved, its units are the dispatches, no other (#2101).
      if (auto == "on" && cutoff != "") carry(body); mk = 1; mkgoals = goals; mknamed = named
      if (goals != "" && proposal != "" && !frommarker && !within(named, pissues)) {
        proposal = merge_round(proposal, goals); pissues = named; at = $1; drop()
        next
      }
      if (goals != "" && !(proposal != "" && within(named, pissues))) {
        frommarker = 1
        proposal = "Proposal: the round published on the drive issue"; c = 0
        n = split(goals, g, "\n"); for (i = 1; i <= n; i++) if (g[i] != "") proposal = proposal "\n" (++c) ". " g[i]
        pissues = named; at = $1; drop()
      }
      next
    }
    if (body ~ /^Proposal/) { frommarker = 0; proposal = body; pissues = dispatched(body); at = $1; drop(); next }
    # The plugin wake record that it heard a press and did not take it (#3017) is no reply, so it never ends the press it records.
    if (index(body, "sipnship-wake-passed {")) next
    # The round-wide Start now (no issue number, with or without words) starts the round as Start this round does; the work it was pressed for is kept.
    if (proposal != "" && $2 != me && (body ~ /^Queue request: start-now( #0)? by / || body ~ /^Queue request: start-round( #0)? by /)) { first = body; sub(/\n.*/, "", first); reply = first; by = $2; pressed = mk ? mknamed : pissues; rat = $1; next }
    # The other requests and answers left here are not a reply to the proposal (work-requests.sh reads them).
    if (body ~ /^Queue ahead: #/ || tolower(body) ~ /^[ \t]*(auto (on|off)|move them)[ \t]*[.!]*[ \t]*(\n|$)/) next  # "auto on" answers auto-ask.sh and "move them" the first look (standing-lib.sh), not the proposal
    if (body ~ /^Queue (request: (start-next|start-now|hold-agent|send-agent|land-next|land-now|deploy-now) ?|answer: )/) next
    if (proposal != "" && $2 != me) { first = body; sub(/\n.*/, "", first); if (canon(first) == "" && ours(body)) next; reply = first; by = $2; pressed = ""; rat = $1 }
  }
  END {
    if (proposal == "") { print "noproposal"; exit }
    # Only when the numbered proposal names other dispatches than the tab shows, so the numbers of a reply keep their meaning otherwise.
    if (mk) { pd = dispatched(proposal); if (!(within(pd, mknamed) && within(mknamed, pd)) && !(pd == " " && mknamed == " ")) proposal = merge_round(proposal, mkgoals) }
    if (reply == "") print "noreply"
    else print "reply\t" by "\t" reply "\t" rat "\t" pressed
    print proposal
  }')

[ "$state" != noproposal ] || { [ "$auto" = on ] && [ -n "$(plan_goals_fresh)" ] || { no_proposal_line "$issue" "$(cat .scratch/drive/plan.txt 2>/dev/null)" "$comments"; exit 0; }; state=noreply; }
head1=$(printf '%s\n' "$state" | head -n 1)
proposal=$(printf '%s\n' "$state" | tail -n +2)
started_by=""
[ "$head1" != noreply ] && started_by=$(start_request "$(printf '%s' "$head1" | cut -f3)")
[ -z "$started_by" ] || [ "$(press_old "$(printf '%s' "$head1" | cut -f4)")" = no ] || { started_by=; [ "$auto" = on ] || { echo "nothing: the press on Start is more than ${PRESS_MINUTES:-30} minutes old, so it starts nothing; press Start again"; exit 0; }; }
if [ -n "$started_by" ]; then
  # "Start this round" from the dashboard: the whole proposal, now.
  reply=all; reply_by="$started_by, with Start this round"
elif [ "$auto" = on ]; then
  # Standing approval: the whole proposal, whatever any reply said.
  reply=all; reply_by="Auto Drive"
elif [ "$head1" = noreply ]; then
  echo "nothing: the latest proposal on issue $issue has no reply yet"; exit 0
else
  reply_by=$(printf '%s' "$head1" | cut -f2)
  reply=$(printf '%s' "$head1" | cut -f3)
  # What reply-answer.sh needs to say once, for this reply, that it started nothing: the issue, the reply's time, and whether that note is already there.
  mkdir -p .scratch/drive; { echo "$issue"; printf '%s\n' "$head1" | cut -f4; printf '%s\n' "$comments" | grep -qF "sipnship-reply-answered {\"at\":\"$(printf '%s' "$head1" | cut -f4)\"}" && echo yes || echo no; } > .scratch/drive/reply-answer.txt 2>/dev/null
fi

approved=$(approved_goals "$proposal" "$(reply_canon "$reply")")
[ "$auto" != on ] || approved=$(with_plan_goals "$approved"); approved_named=$approved  # Auto Drive approves the plan's other goals on the same tick, not only the round's starts (#5469)
# A goal already recorded as done (goal-done.sh, after a round found it no longer
# true) is never derived again from this same static proposal and reply (#2052).
forget_done_changes "$approved"  # a goal naming a change comes back once the change needs it again and nobody is on it (#5257)
approved=$(drop_done_goals "$approved" "$(cat .scratch/drive/done.tsv 2>/dev/null)")
[ -z "$started_by" ] || [ "$auto" = on ] || approved=$(press_filter "$approved" "$(printf '%s' "$head1" | cut -f5)")  # only what the press was for (#3564)
if [ -z "$approved" ]; then
  if [ -n "$approved_named" ]; then
    # Every goal the reply named was already recorded done, in an earlier look: say that plainly, so the
    # stall line names the check that held it, not only the reply that approved it (#3312).
    echo "nothing: $reply_by replied \"$reply\" and approved no goal; held: every goal it named was already recorded done in an earlier look, so none is derived again"
    exit 0
  fi
  [ -n "$(approved_goals "$proposal" all)" ] || { no_goal_line "$(held_count "$(cat .scratch/drive/plan.txt 2>/dev/null)" "$comments")"; exit 0; }
  # A proposed unit on no known area is the likeliest quiet cause: say it (#3192).
  noarea=$(proposed_units "$comments" | awk -F'\t' '$2 == "" && $3 != "yes" { printf "%s#%s", (n++ ? ", " : ""), $1 }')
  if [ -n "$noarea" ]; then
    echo "nothing: $reply_by replied \"$reply\" and approved no goal; held: the proposed unit ($noarea) names no known area, so nothing shows it is free of the running work"
  else
    echo "nothing: $reply_by replied \"$reply\" and approved no goal"
  fi
  exit 0
fi
ap_stage "goals read"; approved=$(unready_left_out "$approved"); ap_counts; approval_leave_out; ap_probes_start "$approved" "$here"  # an issue that left Ready (#6899), what the same look did, or an open change carries, is left out, saying why (#5515, #5565)
# One round at a time: while the latest started round still has issues in
# progress, its dispatches wait (one more REST call). "Start this round"
# starts it now, since the drive planned it against the running files.
if [ -z "$started_by" ] && printf '%s\n' "$approved" | grep -q '^dispatch '; then
  inprog=$(gh api --cache 60s "repos/{owner}/{repo}/issues?state=open&labels=state:in-progress&per_page=100" --jq "$RUNNING_ISSUES_JQ" 2>/dev/null)
  # A started unit whose pull request is open is running too, whatever State its issues show (a held change leaves them Ready).
  # A change held for the owner's read holds no runner and no other unit (only its areas stay taken, areas-lib.sh), so it never keeps the round "running".
  # A unit whose pull request has merged or closed has landed, whatever its issues still show (a unit's other issues stay In progress when the pull request did not name them): every open pull request, held ones too, is read once, and running_round drops a unit whose pull request is not among them.
  pull_lines=$(gh api --cache 60s "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$PULL_LINES_JQ" 2>/dev/null | tr -d '\r')
  # A hold read only from a description's wording ends once the builder answered the question about that change (#4781).
  case "$pull_lines" in *"	words	"*)
    . "$here/answers-lib.sh"; . "$here/../../templates/scripts/ci/ask-lib.sh"; . "$here/../../templates/scripts/ci/held-ask-lib.sh"; . "$here/stale-hold-lib.sh"
    pull_lines=$(pull_lines_settle "$pull_lines") ;;
  esac
  all_open=$(printf '%s\n' "$pull_lines" | awk -F'\t' 'NF { print $1 "\t" ($2 == "yes" ? "true" : "false") }')
  # A pull request whose issue waits on the owner is held, label or not (#2030): it is the owner's read, not a running unit.
  if [ -f "$here/../../templates/scripts/ci/waiting-hold-lib.sh" ]; then
    . "$here/../../templates/scripts/ci/waiting-hold-lib.sh"
    wh_prs=$(prs_closing_waiting "$(open_pr_pairs | awk -F'\t' '{ print $1 "\t" $3 }')" "$(waiting_issue_numbers)" | cut -f1)
    all_open=$(printf '%s\n' "$all_open" | awk -F'\t' -v w="$wh_prs" 'BEGIN { n = split(w, a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") h[a[i]] = 1 } NF { print $1 "\t" (($1 in h) ? "true" : $2) }')
    pull_lines=$(printf '%s\n' "$pull_lines" | awk -F'\t' -v OFS='\t' -v w="$wh_prs" 'BEGIN { n = split(w, a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") h[a[i]] = 1 } NF { if ($1 in h) $2 = "yes"; print }')
  fi
  open_prs=$(printf '%s\n' "$all_open" | awk -F'\t' '$2 == "false" { print $1 }')
  # A unit counts as running only while there is evidence of it: a round whose units made no pull request and no branch for twenty minutes is dead, and its issues no longer hold the round. The tick's report sends them back to Ready.
  # An issue whose only pull request is held for the owner's read is not running work, whatever its State label says: the same rule the plan reads (held-running-lib.sh, #2128).
  inprog=$(without_issues "$inprog" "$(held_only_issues "$pull_lines")"); inprog=$(without_issues "$inprog" "$(closed_among "$inprog")")  # a closed issue is never a running unit, whatever label it carries (#2198)
  # DEAD_ROUND_MINUTES (environment), when set, overrides the usual twenty minutes: wake-check.sh sets
  # it to 0 once a round has been proposed with nothing started two looks running, so a unit with no
  # real evidence is freed at once rather than making a third identical "held:" line (#2513).
  # A unit with an open pull request is never one that left nothing, however long its checks wait in line (#3740): the pull lines are evidence too.
  ap_branches=$(gh api "repos/{owner}/{repo}/git/matching-refs/heads/issue-" --jq '.[].ref' 2>/dev/null); ap_cut_gate "$approved"  # before anything is freed or settled on what was read
  ap_stage "running work read"; ap_now=$(date -u +%s); ap_started=$(started_at "$comments")
  dead=$(dead_round_issues "$ap_now" "$ap_started" "$ap_branches" "$(started_units "$comments")" "${DEAD_ROUND_MINUTES:-20}" "$pull_lines")
  [ -z "$dead" ] || inprog=$(release_dead_units "$(started_units "$comments")" "$dead" "$inprog")  # a claimed unit is kept (#5624)
  # A round never waits on work nobody is on (#3789): an issue In progress with no branch, no open pull request and no live claim
  # is no running work, so it no longer holds the round; the plan sets it back to Ready when it finishes, and this look does not wait for that.
  ap_idle=""
  for ap_n in $(unattended_round_issues "$ap_now" "$ap_started" "$inprog" "$ap_branches" "$pull_lines" "${IDLE_GRACE:-300}"); do
    [ -n "$(idle_claimed "$ap_n")" ] || ap_idle="$ap_idle $ap_n"
  done
  if [ -n "$ap_idle" ]; then
    inprog=$(without_issues "$inprog" "$(printf '%s\n' $ap_idle)")
    echo "note: the running round waited on work nobody is on (#$(printf '%s' "$ap_idle" | sed 's/^ //; s/ /, #/g')); it no longer holds the next round" >&2
  fi
  # A running round takes a unit that conflicts with none of its running units, as a unit of itself; one that shares an area waits for that unit alone (join-round-lib.sh, #2122).
  all_nums=$(printf '%s\n' "$all_open" | cut -f1)
  # A round is over when every issue it took is settled (settle-lib.sh, #2128): the drive settles what its landed pull requests left open in Ready, here, in the same run, and an issue it cannot settle holds the round and is said.
  mkdir -p .scratch/drive; printf '%s\n' "$comments" > .scratch/drive/settle-comments.txt; printf '%s\n' "$all_nums" > .scratch/drive/settle-open.txt
  unsettled=$(sh "$here/settle-round.sh" .scratch/drive/settle-comments.txt .scratch/drive/settle-open.txt)
  approved=$(settle_swap_dispatches "$approved" .scratch/drive/settle-moved.txt)  # an issue the settle step just closed is never started; what was left of it takes its place (#6295)
  ap_stage "round settled"; ap_round=$(running_round "$comments" "$inprog" "$open_prs" "$all_nums" "$unsettled")
  [ -z "$ap_idle" ] || ap_round=$(printf '%s\n' "$ap_round" | tr ' ' '\n' | grep -vxF "$(printf '%s\n' $ap_idle)" | tr '\n' ' ' | sed 's/ *$//')
  # Issues In progress that no started round names (work begun another way) hold a wide dispatch too, even when the tick's plan did not finish (#3823).
  # Only where the project keeps an areas list: without one, areas are file names and nothing places the loose work.
  # And only work with evidence, the rule the round's own check holds to (#3789): a branch, an open pull request or a live claim; a
  # stale In-progress label with none of them holds nothing. A freshly started issue has its starter's claim, so it holds from the start.
  ap_loose=""
  if [ -z "$ap_round" ] && [ -f .claude/areas.txt ]; then
    ap_quiet=""
    for ap_n in $(unattended_round_issues "$ap_now" 0 "$inprog" "$ap_branches" "$pull_lines" 0); do
      [ -n "$(idle_claimed "$ap_n")" ] || ap_quiet="$ap_quiet $ap_n"
    done
    ap_loose=$(without_issues "$inprog" "$(printf '%s\n' $ap_quiet)" | tr -d '\r' | sed '/^$/d' | tr '\n' ' ' | sed 's/ *$//')
  fi
  join_published  # join_dispatch on the areas the round was published with (fit-lib.sh, #5205)
  # A dispatch held for a unit with an open pull request says which pull request (#3740).
  ap_prs=$(round_pull_names "$ap_round" "$pull_lines")
  [ -z "$ap_prs" ] || approved=$(printf '%s\n' "$approved" | sed "s/^\(held: [0-9]* dispatch goal(s) \(wait for\|name no known area\).*\)$/\1 (open pull request $ap_prs)/")
  ap_stage "units fitted"; fit_dispatches  # held: a unit meeting a change not landed yet (#5393), or one publishing would refuse (#5205)
elif [ -n "$started_by" ]; then fit_pressed; fi  # a pressed start waits for no round, but not past publishing's own check (#5443)
[ -z "$left_out" ] || approved=$(printf '%s\n%s\n' "$approved" "$left_out")
# An agent needs a worktree: when this run cannot make one (a scheduled run
# under an account with no access to the worktrees folder), start none.
ap_probes_wait; ap_stage "fitted"; ap_cut_gate "$approved"; approved=$(drop_moved_fixes "$approved" held); if printf '%s\n' "$approved" | grep -qE '^(dispatch|merge-main|fix|start-next|start-now) '; then
  approved=$(hold_no_worktree "$approved" "$(ap_probe_of worktree-access "$here")")
fi
ap_stage "worktree checked"; approved=$(hold_no_commands_for_builds "$approved" "$here")  # an agent that builds needs a session that can run commands (#5347)
ap_stage "commands checked"; held_kept "$approved"; if [ -z "$(printf '%s\n' "$approved" | grep -v '^held: ')" ]; then
  printf '%s\n' "$approved" | sed 's/^held: /nothing: /'
  exit 0
fi
! printf '%s\n' "$approved" | grep -q '^dispatch ' || { approval_round_file "$comments" "$here"; settle_swap_round_file .scratch/drive/round.txt .scratch/drive/settle-moved.txt; }  # the round file names the round approved (#5753), never an issue this look closed (#6358)
printf '%s\n' "$approved"
echo "approved by $reply_by"

#!/bin/sh
# Gather the project's state and print the proposal the project-drive skill
# would put to a person. This script never acts: it reads, decides, prints.
# The skill posts the proposal and, once approved, pursues it.
#
# Usage, from the project root:
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/plan.sh" [--dry-run] [--snapshot] [--fast] [--facts FILE]
# --dry-run changes nothing (always dry); --snapshot also prints the raw facts;
# --facts FILE reuses facts from board-now.sh; --fast skips the audit-comment call.
# The whole board comes from one GraphQL call (hooks/scripts/board-now.sh).
# Reads .claude/project-drive.json when present: runners (an optional cap on
# the agents at once; with none, the runners GitHub lists online and free decide),
# maxAgents (4), maxMinutes (90), queueLogGlob, ownerDecisions, and the
# round's choices (node/settings.mjs): unitsPerRound (2),
# dispatchModel, setAsideAfterReds (2), summaryAt, healthNote.
# Open pull requests are read again over REST (round-lib.sh, overlay_rest): one
# conflicting with main is merge-main, one red too often is set-aside.
here=$(dirname "$0")
# The whole run is bounded, and the bound and its words live in plan-bound-lib.sh with the ones the look
# that bounds this run from outside uses (#1937, #3541). Returns only inside the bounded run itself.
. "$here/plan-bound-lib.sh"; plan_bound_self "$0" "$@"; PLAN_T0=$(date +%s)  # the run's own start, for a shell with no SECONDS (plan_elapsed)
# A look can be recorded and replayed (PLAN_RECORD names a folder under .scratch/). Before anything here defines a gh of
# its own, so the recording is put in front of the real program.
. "$here/plan-record-lib.sh"; plan_record_start "$here"

. "$here/../../hooks/scripts/lib.sh"; . "$here/../../hooks/scripts/budget-rest-lib.sh"; [ -z "${SIPNSHIP_DRIVE_TOKEN:-}" ] || export GH_TOKEN="$SIPNSHIP_DRIVE_TOKEN"; budget_floor_stop "$(budget_read_logged .)" "$(date +%s)"  # #2863: an identity of the drive's own where the owner set one, and the floor budget-rest-lib.sh keeps for a look the single-call guard cannot see once it has started
. "$here/../../hooks/scripts/session-brief-lib.sh"
. "$here/../../hooks/scripts/board-checks-lib.sh"
. "$here/../../hooks/scripts/session-brief-versions.sh"
[ -f "$here/../../templates/scripts/ci/git-bounded-lib.sh" ] && . "$here/../../templates/scripts/ci/git-bounded-lib.sh"
. "$here/drive-lib.sh"
. "$here/labels-lib.sh"; . "$here/standing-lib.sh"
. "$here/auto-lib.sh"
. "$here/bundle-lib.sh"; . "$here/guess-lib.sh"; . "$here/reads-held-lib.sh"; . "$here/hold-reasons-lib.sh"
. "$here/round-lib.sh"
. "$here/workflow-models-lib.sh"
. "$here/round-notes-lib.sh"
. "$here/round-words-lib.sh"
. "$here/round-sizing-lib.sh"
. "$here/round-state-lib.sh"
. "$here/areas-lib.sh"; . "$here/unlisted-lib.sh"; . "$here/join-round-lib.sh"
. "$here/area-plan-lib.sh"
. "$here/fit-lib.sh"; . "$here/clash-lib.sh"; . "$here/running-files-lib.sh"
. "$here/name-files-lib.sh"
. "$here/look-cache-lib.sh"; . "$here/plan-read-lib.sh"; . "$here/owner-lib.sh"; . "$here/snapshot-rows-lib.sh"; . "$here/plan-order-lib.sh"  # the snapshot in one pass, the ready issues in priority order (#3876)
. "$here/plan-green-lib.sh"
. "$here/comment-lib.sh"
. "$here/priority-lib.sh"
. "$here/held-round-lib.sh"
. "$here/ask-gate-lib.sh"
. "$here/../../templates/scripts/ci/ask-lib.sh"; . "$here/../../templates/scripts/ci/held-ask-lib.sh"  # held_ask for the stale issues' asks, from the plugin's own copy
. "$here/plan-holds-lib.sh"
. "$here/answers-lib.sh"; . "$here/stale-lib.sh"; . "$here/stale-hold-lib.sh"; . "$here/held-running-lib.sh"
. "$here/release-lib.sh"; . "$here/checkout-lib.sh"
. "$here/deploy-goal-lib.sh"
. "$here/rank-lib.sh"
. "$here/red-batch-lib.sh"
. "$here/dropped-lib.sh"
. "$here/comments-page-lib.sh"; . "$here/claim-lib.sh"; . "$here/taken-lib.sh"; . "$here/claimed-lib.sh"; . "$here/closed-lib.sh"; . "$here/closes-lib.sh"; . "$here/idle-lib.sh"; . "$here/pr-read-lib.sh"; . "$here/landing-unread-lib.sh"; . "$here/left-lib.sh"; . "$here/asked-lib.sh"; . "$here/set-aside-lib.sh"; . "$here/round-bound-lib.sh"; . "$here/propose-lib.sh"; . "$here/red-wait-lib.sh"
. "$here/plan-leftovers-lib.sh"; . "$here/fix-side-lib.sh"; . "$here/app-post-lib.sh"; . "$here/twin-changes-lib.sh"; . "$here/fix-head-lib.sh"
. "$here/folder-lib.sh"; . "$here/open-change-lib.sh"; . "$here/waiting-change-lib.sh"; . "$here/held-over-lib.sh"  # work an open change already covers is owed no agent; a question whose change is over is withdrawn
. "$here/plan-ready-lib.sh"; . "$here/plan-reasons-lib.sh"  # every ready issue placed by one program (#3955), with what holds each back

# No GitHub call waits for ever (#1794): a call that has not answered in PLAN_GH_SECONDS (120) is stopped, the plan
# names it on its error stream, and reads what that call would have told as not known, as for any failed call. A read
# of one issue's comments or events is kept for the next look while the issue is unchanged (#3876). Both are the
# plan's own gh, in issue-reads-lib.sh.
. "$here/issue-reads-lib.sh"

show_snapshot=no; fast=no; facts_file=""
while [ $# -gt 0 ]; do
  case "$1" in
    --snapshot) show_snapshot=yes ;;
    --fast) fast=yes ;; --dry-run) PLAN_PUBLISH=no ;;
    --facts) shift; facts_file=$1 ;;
  esac
  shift
done

runners=2; runners_cap=0; max_agents=4; max_minutes=90; queue_glob=""; owner_phrases=""; priorities=""
. "$here/plan-settings-lib.sh"  # the project's settings, read in one Node start (node/settings.mjs, #6838)
wm_var=$(workflow_models_variable); plan_record workflow-models "$wm_var"
plan_settings "$wm_var" || { echo "not published: the drive's settings could not be read (it needs Node.js 18 or later)."; exit 0; }

if [ -n "$facts_file" ] && [ -f "$facts_file" ]; then
  facts=$(cat "$facts_file")
else
  facts=$(sh "$here/../../hooks/scripts/board-now.sh" 2>"${TMPDIR:-/tmp}/board-now.$$.err") || { board_rc=$?; facts=""; }
fi
if [ -z "$facts" ]; then
  . "$here/gh-limit-lib.sh"; plan_board_unread "$(cat "${TMPDIR:-/tmp}/board-now.$$.err" 2>/dev/null)" "${board_rc:-0}"
  echo "not published: the board could not be read ($pb_cause), so the Work tab still shows the last round it was given."; rm -f "${TMPDIR:-/tmp}/board-now.$$.err" 2>/dev/null
  exit 0
fi
grep -q "can't read check results" "${TMPDIR:-/tmp}/board-now.$$.err" 2>/dev/null && plan_say "this token can't read check results; the checks are read from the Actions runs and commit statuses instead"
rm -f "${TMPDIR:-/tmp}/board-now.$$.err" 2>/dev/null
plan_record facts "$facts"; facts=$(facts_without_standing "$(facts_without_closed "$facts")"); issue_reads_start "$facts" .scratch/drive/issue-reads; plan_say "read the board: $(printf '%s\n' "$facts" | grep -c '^issue') issues, $(printf '%s\n' "$facts" | grep -c '^pr') pull requests"
# What the rest of the look cannot do without is read first, before any step long enough to pass the late mark (#7121):
# the drive issue's comments, read once (the started round's units and the time it started), and the pull requests of
# each branch a Ready issue is named for (claim-lib.sh).
drive_line=$(drive_issue_line)
. "$here/round-said-lib.sh"
drive_comments=$(read_drive_comments "$drive_line"); plan_drive_read=$(plan_drive_read_word "$drive_line" "$drive_comments"); [ "$plan_drive_read" = yes ] || drive_comments=$(printf '%s\n' "$drive_comments" | grep -vx "$DRIVE_UNREAD_MARK")  # not read is never read as no comments (#3876)
BRANCH_PRS_AHEAD=$(branch_prs_ahead "$facts" "$(gitb for-each-ref --format='%(refname:short)' refs/heads refs/remotes/origin 2>/dev/null)"); drive_comments=$(units_in_review "$drive_comments" "$here")

rules=""
[ -f scripts/ci/classes.txt ] && [ -f scripts/ci/lib.sh ] && rules=$(cat scripts/ci/classes.txt)
tab=$(printf '\t'); us=$(printf '\037')
tmp=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX")
trap 'rm -f "$tmp"' EXIT

# Turn the facts into a snapshot (snapshot-rows-lib.sh).
snapshot_rows "$facts" "$rules" "$owner_phrases" >> "$tmp"

# The audit issue's latest comment: one extra call, skipped with --fast.
if [ "$fast" = no ]; then audit_last_line "$facts" >> "$tmp"; fi

queue_state=$(queue_state_of "$queue_glob")
batch_pr=$(open_batch_pr); [ -n "$batch_pr" ] && queue_state="batch $batch_pr"
printf 'queue\t%s\n' "$queue_state" >> "$tmp"

plan_stage "board read"
snapshot=$(cat "$tmp"); plan_open_threads  # and how many comments each open thread has, and which issues wait on the builder (issue-reads-lib.sh)
# Every open pull request keeps moving (pr-read-lib.sh): its state, red count and busy flag are overlaid on the snapshot.
read_open_pull_requests
plan_stage "pull requests read"
[ "$show_snapshot" = yes ] && { echo "snapshot:"; printf '%s\n' "$snapshot"; echo; }
# What the saved digest adds: goals that labels alone miss, such as an
# issue still labeled waiting on owner that the owner has answered. Only
# summaries that are current count.
extra=""
[ "${plan_prs_read:-yes}" = yes ] || plan_drive_read=no  # nor an open pull request list that could not be read: the work in flight is not known, so nothing is set right or started
if [ -f .scratch/board/digest.tsv ] && [ -f "$here/../board/board-lib.sh" ]; then
  . "$here/../board/board-lib.sh"
  saved=$(cat .scratch/board/digest.tsv)
  extra=$(digest_goals "$facts" "$saved")
  # An open question counts only while no answer follows it, and an issue a started unit owns is its agent's, not the owner's.
  extra=$(drop_waiting_goals "$extra" "$(answered_for "$extra")")
  # A closing note of what an agent left is not a question to the owner, so it is neither marked waiting nor sent back to be reshaped (#1712).
  extra=$(drop_waiting_goals "$extra" "$(closing_notes_for "$extra")")
  extra=$(drop_waiting_goals "$extra" "$(unit_issues "$(started_units "$drive_comments")")")
  # What waits on an issue a held pull request closes is the builder's read of that pull request, which has its own hold line; no question is open on the issue (#1798).
  extra=$(drop_waiting_goals "$extra" "$(held_closing_issues "$pull_links")")
  # An open question is proposed as mark-waiting only when its ask is in the shape and, if it names a held pull request, that pull request is still held (#3109); otherwise as ask-fix.
  if [ -f scripts/ci/ask-lib.sh ]; then . scripts/ci/ask-lib.sh; . "$here/ask-gate-lib.sh"; extra=$(mark_waiting_goals "$extra" "$(ask_verdicts_for "$extra")" "$pull_links"); fi
  fresh=$(digest_freshness "$facts" "$saved")
  note="digest: ${fresh%%	*} of ${fresh##*	} summaries current"
else
  note="digest: none yet; run /project-status so the proposal reads bodies and comments, not only labels"
fi
# An issue waiting on the builder with no question on it is the drive's to set right, never the builder's (ask-gate-lib.sh).
extra=$(printf '%s\n%s\n' "$extra" "$(ASK_VERDICTS_FILE=.scratch/drive/ask-verdicts.tsv; mkdir -p .scratch/drive 2>/dev/null; unasked_goals "$facts" "$here/../../templates/scripts/ci/ask-audit.sh")" | sed '/^$/d')
extra=$(drop_standing_goals "$extra" "$facts")  # the drive and audit issues are never proposed as work or as a question (#1845)

# Runners are looked at once, for the round as a whole (how many are online, for the sized line); they never set how many agents start.
plan_stage "answers and asks read"
. "$here/../../hooks/scripts/build-machines-lib.sh"; runners_online=$(build_machines_online "$here/../../templates/scripts/ci/signoff-lib.sh")  # build machines only: never the sign-off place
[ "$fast" = yes ] || plugin_note  # first line of the output: a proposal made by an old plan is read as such (#1846)
echo "proposal for $(date '+%A %Y-%m-%d'), the owner's local day (at most $max_agents agents, at most $max_minutes minutes; $note):"
# In progress is not taken on faith: an issue nobody works, or whose pull request is held for the owner, is set right first (./stale-lib.sh).
drive_started_at=$(started_at "$drive_comments"); stale=$(stale_lines "$facts" "$pull_links" "$(gitb for-each-ref --format='%(committerdate:unix)%09%(refname:short)' refs/heads refs/remotes 2>/dev/null | grep -v 'fixside/')" "$(date +%s)" 2 "$(started_units "$drive_comments")" "$drive_started_at")  # the round's own start, read once: stale_lines and the idle check below both grace a unit's issues from it, never forever (#2451)
# An issue In progress with no claim, no branch, no open pull request and no unit of the round, past a short grace, has nobody on it: it is set to Ready and planned as ready work in this same run, so the drive never says "no ready work" with it waiting (#2365).
stale=$(idle_freed "$facts" "$pull_links" "$(gitb for-each-ref --format='%(committerdate:unix)%09%(refname:short)' refs/heads refs/remotes 2>/dev/null)" "$(started_units "$drive_comments")" "$stale" "$drive_started_at")
[ -z "$stale" ] || [ "$(plan_may_settle "$plan_drive_read")" = yes ] || { plan_settle_note; stale=""; }  # a claim or a round not read is never no claim (#3876)
stale_out=$(stale_only_drive_work "$stale" "$(started_units "$drive_comments")"); stale=$(printf '%s\n' "$stale_out" | grep -v '^left'); stale_said=$(stale_left_say "$(printf '%s\n' "$stale_out" | grep '^left')"); [ -z "$stale_said" ] || printf '%s\n' "$stale_said"  # an In progress issue no agent of the drive ever claimed is the builder's, never reset (standing-lib.sh, #7184)
stale_pre_look=$stale  # a dry run writes nothing, so it still says what a look would set right (#7291)
first_look_gate "$drive_comments" "$drive_line"; [ "${PLAN_PUBLISH:-yes}" != no ] || stale=$stale_pre_look  # a project's first look moves no issue before the builder has seen what it would move (standing-lib.sh, #7291)
# A change the builder approved whose issue a look that began before the approval put back to waiting is put right here, so it lands (#4748).
stale_back=$(stale_approved_lines "$facts" "$pull_links"); [ -z "$stale_back" ] || stale="${stale:+$stale
}$stale_back"
if [ -n "$stale" ]; then
  stale_say "$stale" 2; bundle_idle_notes "$(started_units "$drive_comments")" "$(printf '%s\n' "$stale" | awk -F'\t' '$1 == "stale" && $6 == "idle" { print $2 }')"  # a started bundle nobody works is picked up, or no longer waited for, said plainly (#2828)
  if [ "${PLAN_PUBLISH:-yes}" = no ]; then echo "stale: this is a dry run, so none of that is written; a real look would set it right."; else stale_apply "$stale" "$facts"; fi  # a dry run changes no issue (#5569)
  facts=$(stale_facts "$facts" "$stale"); snapshot=$(stale_snapshot "$snapshot" "$stale")
fi
# A question about a change that has since landed or closed is over: withdrawn here, and its issue is Ready again (held-over-lib.sh, #6102).
over=$(plan_hold_read held_over_waiting "$facts")
if [ -n "$over" ]; then
  held_over_apply "$over"; facts=$(stale_facts "$facts" "$over"); snapshot=$(stale_snapshot "$snapshot" "$over"); extra=$(held_over_drop "$extra" "$over")
fi
# A held pull request whose question has been answered is said, so nobody reads the answer as the hold's release.
held_answered=$(held_answered_lines "$pull_links")
[ -z "$held_answered" ] || printf '%s\n' "$held_answered"; closes_notes "$facts" "$pr_list" "$(closes_part_prs "$pr_list")"  # a change the closes check would fail is said before the owner approves it (#2269)
plan_stage "stale issues checked"
units_per_round=$(setting "$settings" unitsPerRound)
aside_after=$(setting "$settings" setAsideAfterReds)
MAINFIX_ISSUES=$(mainfix_numbers "$facts"); export MAINFIX_ISSUES  # ready fixes for a failure on main lead (rank-lib.sh)
snapshot=$(plan_red_main "$(plan_carried "$(plan_red_asked "$(plan_red_taken "$(plan_red_claimed "$(plan_red_waits "$snapshot")" "$pr_list")" "$pr_list")")")" "$pr_list" "$facts")  # a red change asked for already (#6219) or carrying another's commits (#6227) is shown as worked on; a red change waiting on another, and a red main with its fix open (#5587, #5600)
round=$(propose_round "$snapshot" "$max_agents" "$max_agents" "$aside_after")
rednotes=$(printf '%s\n' "$snapshot" | awk -F'\t' '$1 == "rednote" { print $2 }'); [ -z "$rednotes" ] || round=$(printf '%s\n' "$round" | RN=$rednotes awk '!done && /^stop:/ { print ENVIRON["RN"]; done = 1 } { print }')
# A set-aside already done (its issue blocked, the cause written after the pull request's last red run) is a note, not a goal again (set-aside-lib.sh).
round=$(drop_settled_set_asides "$round" "$pr_list" "$snapshot")
# Plan the ready issues by the files they touch: overlapping guesses become
# one bundle (one agent, one pull request), disjoint ones stay apart, and an
# issue touching files a running issue touches is held, naming it.
plan_stage "round proposed"
mocks_text=""; [ -f scripts/ci/mocks.txt ] && mocks_text=$(cat scripts/ci/mocks.txt)
areas_text=""; [ -f .claude/areas.txt ] && areas_text=$(areas_read .claude/areas.txt); PLAN_ADD_ONLY="";[ -f .claude/add-only.txt ] && PLAN_ADD_ONLY=$(sed 's/#.*//' .claude/add-only.txt | tr -d '\r' | tr -s ' \t\n' ' '); export PLAN_ADD_ONLY  # the paths this project's changes only add to, named in its own file (bundle-lib.sh, #4922)
past=$(past_spec_files "$(gitb log -n 300 --name-only --format='@@ %s' main 2>/dev/null || gitb log -n 300 --name-only --format='@@ %s' 2>/dev/null)")
asked=$(asked_cancelled "$drive_comments" "$(asked_kept "$drive_comments" .scratch/drive/asked.tsv)"); ASKED_ISSUES=$asked; export ASKED_ISSUES; asked_notes=""  # issues the builder asked for by name keep their place until done (asked-lib.sh, #1930)
held_only=$(held_only_building "$pull_links" "$pull_parts" "$(started_units "$drive_comments")" | tr "
" " "); idle=$(idle_in_progress "$facts" "$pull_links" "$(gitb for-each-ref --format='%(committerdate:unix)%09%(refname:short)' refs/heads refs/remotes 2>/dev/null)" "$(date +%s)" "$(started_units "$drive_comments")" "" "$drive_started_at" | tr "\n" " "); plan_soft=$(plan_soft_deadline); left_reads=0; plan_left_until=$(( $(plan_elapsed) + ${PLAN_LEFT_SECONDS:-90} ))
plan_ready_hold_reasons  # what holds each ready issue back, and why (plan-reasons-lib.sh)
plan_owner_asks=" $(printf '%s\n' "$snapshot" | awk -F'\t' '$1 == "issue" && $5 == "yes" { printf "%s ", $2 }')"; plan_reasons0=$reasons; plan_first="$asked ${RUSH_ISSUES:-} $(asked_now "$drive_comments")"  # read once, not once an issue; the issues asked for first lead a short look and are never cut (#3876)
plan_ready "$facts"  # one program over the whole board, however many issues are ready (plan-ready-lib.sh, #3955)
folder_said=$(folder_note "$guesses" "$running" "$plan_listed" "$(issue_titles_from_facts "$facts")"); running=$(holding_rows "$running" "$plan_listed" "$pull_links
$pull_parts")  # a whole folder holds nothing: the files named and the open change's own do (folder-lib.sh, #6967)
# A paused change sent back with findings is work that can move; one mended and pushed is told to whoever paused it (#5160).
findings_said=""; [ "$plan_late" = yes ] || findings_said=$(plan_findings_read "$here" "$pr_list")
findings_units=$(plan_findings_units "$findings_said" "$pr_list" "$facts")
findings_issues=$(printf '%s\n' "$findings_units" | awk -F'\t' '$1 == "unit" { printf "%s ", $2 }')
reasons=$(plan_without_holds "$reasons" "$findings_issues")
if [ -n "$guesses" ] || [ -n "$reasons" ] || [ -n "$findings_units" ]; then
  plan_listed="$plan_listed $findings_issues"; PLAN_LISTED=$plan_listed; export PLAN_LISTED; units=$(READ_ISSUES="$read_issues" PLAN_LISTED="$plan_listed" plan_units "$guesses" "$running")  # exported, so area_units reads it too: a listed issue is never held or bundled by area alone (#2452)
  [ -z "$findings_units" ] || units=$(findings_ahead "$(printf '%s\n%s\n' "$units" "$findings_units")" "$findings_issues")
  # The running round's areas, read as publish-round.sh reads them: an issue in an area a running unit owns is a hold behind it, and units sharing an area are one unit, so the proposal publishes as it stands.
  # A running unit published over many areas is compared by its open pull request's files once it has one (#6784).
  areas_text=$(areas_own "$areas_text" "$(printf '%s\n' "$guesses" | cut -f3) $(areas_named "$drive_comments")"); RUNNING_NARROWED=$(wide_running "$areas_text" "$drive_comments"); export RUNNING_NARROWED  # a file no line holds is an area of its own for this look (#6895)
  UNPLACED_OPEN=$(printf '%s\n%s\n' "$pull_links" "$pull_parts" | awk -F'\t' '$2 != "yes" { gsub(/,/, " ", $3); printf "%s ", $3 }'); export UNPLACED_OPEN
  run_with_pr=$(RUNNING_WITH_PR=yes RUNNING_FREED=$idle running_units "$(printf '%s\n' "$drive_comments" | cut -f3-)" "$(without_issues "$(printf '%s\n' "$snapshot" | awk -F'\t' '$1 == "issue" && $4 == "in-progress" { print $2 }')" "$held_only $idle")" "$(without_issues "$(printf '%s\n' "$pr_list" | cut -d"$us" -f1)" "$(held_pull_numbers "$pull_links")")" "$(printf '%s\n' "$pr_list" | cut -d"$us" -f1)")  # a unit whose pull request is held for the owner is not running (#2055); nor one with no evidence left, read fresh this same look (#2451)
  if [ -n "$areas_text" ]; then run_units=$(printf '%s\n' "$run_with_pr" | cut -f1,2 | sed '/^$/d')
    issue_titles=$(issue_titles_from_facts "$facts"); units=$(area_units "$areas_text" "$units" "$run_units" "$issue_titles" "$guesses"); units=$(hold_for_publish_view "$areas_text" "$units" "$(printf '%s\n' "$drive_comments" | cut -f3-)" "$snapshot" "$run_units" "$issue_titles"); units=$(held_area_holds "$areas_text" "$units" "$(published_held_areas "$(printf '%s\n' "$drive_comments" | cut -f3-)")" "$published" "$issue_titles"); units=$(unplaced_holds "$units" "$guesses" "$run_units" "$issue_titles" "$(held_pull_of_issues "$pull_links")" "$areas_text")  # files on no area are held for an agent to name them, never a dispatch the approval holds on every look (#6529)
  fi
  # A unit that shares a file or an area with a change of the running round that has not landed waits for it, as the approval holds it (fit-lib.sh, #5393).
  round_open=$(without_issues "$(printf '%s\n' "$pr_list" | cut -d"$us" -f1)" "$(held_pull_numbers "$pull_links")")
  round_open=$(change_files "$(round_changes "$(printf '%s\n' "$drive_comments" | cut -f3-)" "$round_open" "$pull_links")")
  units=$(plan_change_holds "$areas_text" "${PLAN_ADD_ONLY:-}" "$round_open" "$units")
  # Issues a builder rushed (RUSH_ISSUES, space separated, read from work-requests.sh): their bundle leads.
  units=$(rush_first "$units" "${RUSH_ISSUES:-} $(asked_now "$drive_comments") $(printf '%s' "$asked_notes" | awk '$1 == "asked:" { printf "%s ", $2 }')${answer_led}")  # asked issues, a Start now still owed and ones the owner just answered lead, as a rush does (#2079, #2101)
  [ -n "$reasons" ] && units=$(printf '%s\n%s\n' "$units" "$reasons" | sed '/^$/d')
  # The proposal is the next round: up to unitsPerRound units (within
  # maxAgents), planned against the running round's files. It starts only
  # once the running round lands (approval.sh holds its dispatches).
  slots=$(round_slots "$units_per_round" "$max_agents"); [ "$plan_drive_read" = yes ] || slots=9999  # the builder's limit alone: never free runners (#2084), never the health note (#2129); with the work in flight unread nothing starts, so every unit gets its own held line (#7121)
  round=$(apply_units "$round" "$units" 9999 "$MAINFIX_ISSUES" "$(priority_issues "$priorities" "$guesses" "$facts" "$areas_text")" "$asked ${RUSH_ISSUES:-} $(asked_now "$drive_comments") $findings_issues")  # asked-for issues lead after a fix for main, then a project's priority areas (#2122)
  round=$(dispatch_area_holds "$round" "$units" "$areas_text"); at_work=$(agents_at_work "$run_with_pr"); round=$(round_limit "$round" "$slots" "$at_work"); round=$(name_files_goals "$round" "$max_agents" "$(name_files_busy "$snapshot" "$held_only $idle" .scratch/drive/declined.tsv "$(date +%s)")" "$facts" .scratch/drive/declined.tsv)  # a held change whose files are not known gets one agent to name them, once until it changes, within the builder's limit (name-files-lib.sh, #3759); two dispatches apply_units kept can still share one area; the later holds behind the earlier so the round always publishes (#2136)
  round=$(defer_note "$round" "$published_count")  # a small round says which holds kept their issues out of it
  round=$(lead_main_fixes "$round")  # the fix for a failure on main opens the proposal and the approval never holds it behind the round it blocks (rank-lib.sh)
fi
round=$(drop_asks_for_after_holds "$round")  # an issue that names what it follows is a hold, never also an ask (#1875)
# A project whose queue lands green work by itself: rely on it; propose one drain only when green work has sat 15 minutes.
plan_stage "ready issues placed"; round=$(plan_keep_looked "$round" "$plan_drive_read"); round=$(red_wait_lead "$round" "$snapshot" "$pull_links")  # a red change that ready work waits on gets its fix agent first, ahead of new work (red-wait-lib.sh, #2445)
green_prs=$(printf '%s\n' "$snapshot" | awk -F'\t' '$1 == "pr" && $4 == "green" && $5 == "mergeable" && $8 != "yes" { print $2 }')
runs=""; plan_late=$(plan_late_now "$(plan_elapsed)"); [ "$(issue_reads_late)" = no ] || plan_late=yes; [ "$(plan_is_late_by_soft)" = no ] || plan_late=yes; plan_left=$(plan_time_left); [ -z "$plan_left" ] || [ "$plan_left" -ge 70 ] || plan_late=yes  # with under seventy seconds left the release and deploy reads (git fetches of up to 55 s) could pass the bound; past its late mark the plan reads no more and publishes what it has, saying what it left (plan-bound-lib.sh, #3876)
if [ -f scripts/ci/merge-queue.sh ] && [ -n "$green_prs" ] && [ "$plan_late" = no ]; then
  runs=$(gh api "repos/{owner}/{repo}/actions/workflows/queue-drain.yml/runs?per_page=20" --jq '.workflow_runs[] | [.status, (.run_started_at // .created_at | fromdateiso8601), (.updated_at | fromdateiso8601), .path, .event, .head_branch] | @tsv' 2>/dev/null | tr -d '\r')
  ages=$(green_ages "$(printf '%s' "$green_prs" | tr '\n' ' ')" "$pr_shas" "$(date +%s)")  # each head commit's own check runs (plan-green-lib.sh), never a window of recent runs
  round=$(plan_landing "$round" "$ages" "$batch_pr" "$snapshot" "$runs")  # batch members and held pull requests never count toward a drain
  round=$(red_batch_goals "$round" "$(cat .scratch/queue/red-batches.tsv 2>/dev/null)" "$pr_shas" "$(git rev-parse -q --verify origin/main 2>/dev/null)")  # no drain for pull requests whose last batch went red on the same commits and the same main; the failing test is named (red-batch-lib.sh)
  round=$(hold_drain_for_main "$round" "$MAINFIX_ISSUES")  # no drain while main fails the test a batch would fail on (rank-lib.sh)
elif [ -f scripts/ci/merge-queue.sh ] && [ -n "$green_prs" ]; then
  round=$(landing_unread "$round")  # a look that ran short of time before it read the batch proposes no landing at all, and says why (#4225)
fi
[ "$plan_late" = no ] || round=$(merge_main_unread "$round")  # a look that ran short of time before it read the open batch proposes no merge-main goal, which a change the batch carries would turn away (#6834)
round=$(held_green_line "$round" "$snapshot")  # green pull requests held for the builder's read: one line of their own, never landing and never toward a drain
# Unreleased plugin work, read from the remote's main (release-lib.sh): one release goal, or a hold naming the pull request or issue already making it.
if [ "$plan_late" = no ]; then RELEASE_REF=$(release_ref); export RELEASE_REF; round=$(add_release "$round" "$(release_proposal "$facts" "$pull_links")"); else round=$(add_release "$round" "$(plan_late_note)"); fi
# Landed changes that are not live (deploy-goal-lib.sh): one deploy goal when production is behind main for ten minutes and none is running.
[ "$plan_late" = yes ] || round=$(add_deploy "$round" "$(deploy_proposal)")
# A goal declined after a reader looked at the issue is not proposed again until the issue changes (goal-seen.sh).
round=$(quiet_declined_goals "$round" "$facts" .scratch/drive/declined.tsv); extra=$(quiet_declined_goals "$extra" "$facts" .scratch/drive/declined.tsv)
[ -z "$extra" ] || round=$(add_owner_goals "$round" "$extra" "$facts" .scratch/drive/ask-fix.txt)  # an ask-fix the drive already tried stays a hold (ask-fix-seen.sh)
round=$(say_every_pr "$round" "$snapshot")  # every open pull request has a line, whatever its checks say
plan_stage "landing, release and deploy read"
round=$(drop_moved_fixes "$(lead_red_main "$round")" busy)  # a red main's goal is the first numbered line (rank-lib.sh); a fix only for the head of now (#5980)
# Held here, before the proposal is printed or kept, is what publishing the round would refuse (#6248).
run_units=$(publisher_running "$(printf '%s\n' "$drive_comments" | cut -f3-)" "$facts")
[ -z "$run_units" ] || round=$(round_areas_safe "$round" "${units:-}" "$areas_text" "$run_units" "${issue_titles:-$(issue_titles_from_facts "$facts")}")
round=$(drop_closed_goals "$round")  # a goal for an issue this look closed is never proposed (closed-lib.sh, #6680)
round=$(place_every_ready "$round" "$facts")  # no Ready issue is left out of the note without a line (round-bound-lib.sh, #7121)
number_proposal "$round"; [ "${PLAN_PUBLISH:-yes}" = no ] || { plan_goals_keep "$round"; plan_holds_keep "$round"; }; stall_said=$(red_wait_stall "$round" "$snapshot" "$pull_links" "$(stall_note "$(plan_without_holds "$round" "$findings_issues")" "$runners_online")"); [ "$plan_drive_read" = yes ] || stall_said=$(plan_unread_stall); [ -z "$stall_said" ] || printf '%s\n' "$stall_said"  # every ready issue held: said as a stall naming what frees the most (#2055)
# Auto Drive, from the drive issue's label drive:auto: one REST call. On is a
# standing approval; off, the proposal is posted and waits for a reply.
auto=$(auto_drive_state "$drive_line")
auto_line "$auto"
# What a start the builder asked for is owed: a refusal naming the change it waits for, a note once that lands with Auto
# Drive off, and word to whoever paused a change now mended (#5160). A dry run or a look that read too little says none.
[ "${PLAN_PUBLISH:-yes}" = no ] || [ "$plan_drive_read" != yes ] || [ "$plan_late" = yes ] || plan_leftovers_post "$auto" "$drive_comments" "$facts" "$reasons" "$findings_said"
[ "${PLAN_PUBLISH:-yes}" = no ] || [ "$plan_drive_read" != yes ] || [ "$plan_late" = yes ] || twin_changes_post "$pull_links"  # a second open change closing the same issues says so on itself, once (twin-changes-lib.sh, #5516)
model=$(setting "$settings" dispatchModel); effort=$(setting "$settings" dispatchEffort)
if [ "$aside_after" -gt 0 ] 2>/dev/null; then aside_words="a pull request red $aside_after times is set aside"; else aside_words="a red pull request is never set aside"; fi
round_model=$(setting "$settings" roundModel)
[ -z "$asked_notes" ] || printf '%s' "$asked_notes"; [ -z "$answer_led_notes" ] || printf '%s' "$answer_led_notes"  # one line each: a kept request, or an answer, leading the round in plain words (asked-lib.sh, left-lib.sh, #2079)
[ "$plan_late" = no ] || export PLAN_PARTIAL=yes  # a look that stopped reading never replaces a whole look's round (publish-round-lib.sh, #4217)
sized_said=$(sized_words "$(round_ready "$round")" "$(printf '%s\n' "$round" | grep -c '^dispatch ')" "${slots:-$max_agents}" "$runners_online" "${unread_prs:-0}" "${at_work:-0}"); [ "$plan_drive_read" = yes ] || sized_said=$(plan_unread_sized); echo "sized: $sized_said"  # what bounded the round, for the Work band
echo "rounds: at most $units_per_round units a round, one round at a time; each unit's agent on ${model:-the model the agent-model hook allows}${effort:+ at $effort effort}; the round itself on ${round_model:-the app's default model}; $aside_words"
held_wait_note "${held_since:-}" "$(date +%s)"
holds_said "$units"; summary_note
PLAN_WIDEST=$(widest_hold "$round" "${issue_titles:-$(issue_titles_from_facts "$facts")}" "$(printf '%s\n' "$snapshot" | awk -F'\t' '$1 == "issue" && $4 == "in-progress" { print $2 }')" "${RUNNING_NARROWED:-}"); export PLAN_WIDEST
many_said=$(many_held "$round" "${issue_titles:-$(issue_titles_from_facts "$facts")}"); PLAN_WIDEST=${folder_said:-${many_said:-$PLAN_WIDEST}}  # one line: what would hold, else what holds many (#6967)
[ -z "$PLAN_WIDEST" ] || echo "widest: $PLAN_WIDEST"
health_note
wake_note
# The proposal is published by this run itself, never left to the round's model (propose-lib.sh, #2101): the report carries this line. The publisher's running units and TITLES feed round_areas_safe's check inside publish_proposal (#2820).
[ -z "${PLAN_CHECKOUT_SAID:-}" ] || stall_said=$(checkout_stall "$PLAN_CHECKOUT_SAID")  # a drive copy that cannot catch up with main is what the Work tab says first (#5185)
publish_proposal "$round" "$units" "$areas_text" "$facts" "$sized_said" "$stall_said" "${run_units:-}" "${issue_titles:-}" "$(proposed_units "$(printf '%s\n' "$drive_comments" | cut -f3-)")"

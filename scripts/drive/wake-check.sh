#!/bin/sh
# Decide whether a woken run should start a drive tick. First the plan runs
# (plan.sh --fast), which publishes its proposed round to the Work tab by
# itself, so every look, timed or woken, leaves the tab a fresh round or says
# it could not (#2101); its output is kept in .scratch/drive/plan.txt for the
# tick. Then the approval (approval.sh) and the Work tab requests still owed
# (work-requests.sh) are read, all with no model, and it prints the plan's
# "published:" or "not published:" line, then "start: ..." or "nothing: why".
# Reading the approval after the publish is what lets the run that proposes
# also start, with Auto Drive on and no round running.
# With GITHUB_OUTPUT set (a workflow step), also writes start=yes or start=no
# and the reason, so the model step runs only when something is approved.
# WAKE_PLAN, WAKE_APPROVAL and WAKE_REQUESTS name other scripts for the plan, the approval and the owed requests (the suite's stand-ins, so a test never reads the real drive issue).
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/wake-check.sh"
here=$(dirname "$0")
. "$here/wake-lib.sh"
. "$here/round-lib.sh"
. "$here/release-lib.sh"
. "$here/checkout-lib.sh"
. "$here/auto-lib.sh"  # drive_closed_say (#5034)
# The bound this look keeps around its two slow steps, and the words it prints
# when one runs out of time (plan-bound-lib.sh, #3541).
. "$here/plan-bound-lib.sh"
. "$here/commands-access-lib.sh"; . "$here/look-steps-lib.sh"  # every other step bounded and timed (#5378)
. "$here/short-looks-lib.sh"  # a look after one cut short carries on, and cut looks are said (#5923)
. "$here/publish-round-lib.sh"; . "$here/work-ticks-lib.sh"  # plugin_update_step, refused_as_older (#7046); a tick beside a running round (#7446)
# A token of the drive's own, when the owner has set one up (as the queue
# does, QUEUE_MERGE_TOKEN), so this tick and every script it runs sign in
# under it instead of the owner's (#2863).
[ -z "${SIPNSHIP_DRIVE_TOKEN:-}" ] || export GH_TOKEN="$SIPNSHIP_DRIVE_TOKEN"
# One look reads each GitHub answer once (look-cache-lib.sh, #2863): a repeat of the same request, by any script
# this look runs, answers from the look's own folder; a write empties what it changed; the folder goes when the look ends.
. "$here/look-cache-lib.sh"; look_cache_begin "$(cd "$here" && pwd)"; trap look_cache_end EXIT
mkdir -p .scratch/drive 2>/dev/null
look_begin
# The wake check's own calls are counted by name, "wake", beside the queue's (#3407); never a gate: with no shipped counter found, nothing is wrapped.
[ ! -f "$here/../../templates/scripts/ci/queue/gh-count.sh" ] || { . "$here/../../templates/scripts/ci/queue/gh-count.sh"; wc_dir=$(mktemp -d "${TMPDIR:-/tmp}/wc-XXXXXX"); queue_count_gh_begin "$wc_dir" wake; trap 'look_cache_end; rm -rf "$wc_dir"' EXIT; }
# Before anything else is read: the checkout this tick runs from is brought level with main, so every
# fact the rest of the tick gathers is as fresh as the checkout itself, not hours stale with nothing
# saying so (#3315).
wc_sync=$(checkout_level_with_main)
[ -z "$wc_sync" ] || echo "$wc_sync"
# Every caller counted (#2863): this machine's own tally of GitHub calls is posted to the service, so Cost
# shows the drive, the agents and check polling beside the app's own reads. Never a gate: a repository that
# cannot sign in, or a send that fails, is skipped quietly, with no call of its own to GitHub either way.
look_step "sending the call counts" 15 "${WAKE_SPEND:-$here/spend-send.sh}" >/dev/null 2>&1 || true
# First thing, by script (release/update-if-behind.sh): a copy behind the published version is brought up, whoever started this run.
plugin_update_step "$here"
# And a release is prepared by script when plugin changes sit on main with no release open; nothing is printed when there is none.
# A project that holds the plugin's own source runs the step from its own checkout, never an installed
# copy that may be older and cannot mend itself through the very release it would need to prepare
# (#3315); every other project is untouched. When this tick's own checkout could not be brought level
# with main above, a release prepared from it would only fail for a reason main may already have
# fixed, which is not a new gap to file: the one line above already says why, so nothing is attempted.
if [ -n "$wc_sync" ] && [ "$(own_plugin_checkout)" = yes ]; then
  echo "release: not attempted; the checkout is behind main (see above), so it is left for the next tick"
else
  wc_prepare=${WAKE_PREPARE:-$(release_prepare_script "$here/../release/prepare.sh")}
fi
# A red change with nobody on it is looked for first, by script, before the slow plan: its fix agent is owed within minutes (#1897).
look_step "the fixes waiting to be merged" 60 "${WAKE_FIX_SIDE:-$here/fix-side.sh}" --apply 2>/dev/null | tail -n 3  # fixes a fix agent could not push are merged when what they wait on lands, with no model (#2260)
# An issue In progress whose claim's starter run has already ended, with no open pull request on it, is freed
# here too, by script, so a tick never reports "nothing to do" for one simply stuck behind its four-hour claim
# (#2328): this was a prior wake's agent, killed with its job, that pushed nothing. Only the lines that say
# something happened are carried into the report; "nothing to free" is not a line worth repeating every tick.
look_step "freeing ended claims" 45 "${WAKE_CLAIM_STALE:-$here/claim-stale.sh}" --apply 2>/dev/null | grep '^claim-stale: freed\|^claim-stale: released the claim' || true
# The search has room past its usual half minute and past what the earlier steps used (#5910): it keeps its own time under
# this one (FIX_OWED_SECONDS), so a busy machine gets what it found and not nothing.
fix=$(WAKE_PRE_SECONDS=100000 look_step "looking for red changes" 90 "${WAKE_FIX_OWED:-$here/fix-owed.sh}" 2>/dev/null)
# What stands in the way of an agent, what was sent for an ended one and a search cut short are said, and owe no agent.
printf '%s\n' "$fix" | grep -E '^(fix-waits |fix-sent |cut: )' || true
fix=$(printf '%s\n' "$fix" | grep -Ev '^(fix-waits |fix-sent |cut: )')
# A red main with nobody on it is owed a fix agent the same way (#3122): a
# genuinely unattended red-main issue is seen by the very next look, timed or
# woken, rather than waiting for a person to run the plan by hand.
mainfix=$(look_step "looking for a red main" 30 "${WAKE_FIX_MAIN_OWED:-$here/fix-main-owed.sh}" 2>/dev/null)
printf '%s\n' "$mainfix" | grep '^note: ' || true  # a fix already open is said, and owes no agent (#5600)
mainfix=$(printf '%s\n' "$mainfix" | grep -v '^note: ')
[ -z "$mainfix" ] || fix="$mainfix
$fix"
# The changes a landing on course to pass would leave behind main are brought up to date ahead of it, so each is
# checked once (ahead.sh): a landing takes minutes, so this goes with the fix agents, before the plan.
ahead=$(look_step "bringing changes up to date" 45 "${WAKE_AHEAD:-$here/ahead.sh}" 2>/dev/null)
[ -z "$ahead" ] || fix="$ahead
$fix"
# The ten-minute look (WAKE_QUICK=yes) is only this: with no fix agent owed it ends here, with no plan and no model.
if [ "${WAKE_QUICK:-}" = yes ] && [ -z "$fix" ]; then
  [ -z "${wc_prepare:-}" ] || { release_beside_start "$wc_prepare"; release_beside_end; }  # no plan to run beside
  echo "nothing: no red change is waiting for an agent"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "start=no" >> "$GITHUB_OUTPUT"; echo "why=no red change is waiting for an agent" >> "$GITHUB_OUTPUT"; fi
  exit 0
fi
[ -z "${wc_prepare:-}" ] || release_beside_start "$wc_prepare"
# The plan is bounded by this look, not only by its own inner bound (#3541). A tick allows the whole look a
# few minutes and ends it by process id; the plan deep in nested reads is a chain of shells several
# generations long, so that kill orphans the chain and the tick is left with no line at all, which is what
# happened on a board of about 60 issues and 30 pull requests. The look's bound is reached by `timeout`,
# which ends the whole process group, and the plan's own bound is set under it so in the ordinary case the
# plan stops itself and says so in its own words. WAKE_PLAN_SECONDS sets the share the plan may take.
wc_plan_secs=${WAKE_PLAN_SECONDS:-180}
if [ -z "${PLAN_SECONDS:-}" ]; then
  PLAN_SECONDS=$((wc_plan_secs - 30)); [ "$PLAN_SECONDS" -gt 0 ] || PLAN_SECONDS=$wc_plan_secs
  export PLAN_SECONDS
fi
PLAN_PUBLISH_GRACE=$(plan_publish_grace "$wc_plan_secs" "$PLAN_SECONDS"); export PLAN_PUBLISH_GRACE  # room for the publish past the plan's own bound (#6136)
# The plan keeps the step it is in in this file, so a plan stopped at its bound names the step that spent the time (#3641, #3645).
PLAN_CHECKOUT_SAID=$wc_sync; export PLAN_CHECKOUT_SAID  # a copy that cannot catch up is said on the Work tab too (#5185)
PLAN_STAGE_FILE=.scratch/drive/plan-stage.txt; export PLAN_STAGE_FILE; : > "$PLAN_STAGE_FILE" 2>/dev/null || true
echo "planning the round (allowed $wc_plan_secs seconds); its own step is in plan-stage.txt" > .scratch/drive/wake-step.txt 2>/dev/null  # a look cut off from outside leaves the step it was in on disk (#5369)
wc_join=$(work_join); wc_catch=$(short_looks_catch_up); [ -z "$wc_join" ] || wc_catch=yes  # a tick beside a running round does not plan
if [ "$wc_catch" = yes ]; then  # the last look's approval was cut: this one does not plan, and reads the approval of the round already proposed
  : > .scratch/drive/plan.txt; wc_plan_rc=124
  echo "${wc_join:-carrying on: the last look ran out of time reading the approval, so this one does not plan again and gives the approval that time}"
else wc_at=$(date +%s); plan_bound_run "$wc_plan_secs" .scratch/drive/plan.txt "${WAKE_PLAN:-$here/plan.sh}" --fast; wc_plan_rc=$?; look_mark "the plan" "$wc_at"; fi
look_cache_drop all  # the plan may have posted its round through the service, which no gh call here saw: the approval reads the drive issue afresh
# One line always, whatever the plan did: its own published line, or that it ran out of the seconds allowed.
wc_plan_stage=$(plan_bound_stage_of "$PLAN_STAGE_FILE")
[ "$wc_catch" = yes ] || plan_publish_again .scratch/drive/plan.txt "$here"  # a publish cut for time is made now (#6785)
[ "$wc_catch" = yes ] || plan_published_line "$(cat .scratch/drive/plan.txt 2>/dev/null)" "$wc_plan_rc" "$wc_plan_secs" "$wc_plan_stage"
# A finished plan is kept; one stopped for time is replaced by the last finished one, so the approval and the
# owed requests below are still read against a plan (#3722), and a look never ends with nothing but the stop.
# With no finished plan to stand in, the plan proposed nothing, so the requests it would have turned into
# units cannot start this look (#3645).
wc_unfinished=no
if [ "$(plan_bound_stopped "$wc_plan_rc")" = yes ] && ! grep -q '^published:' .scratch/drive/plan.txt 2>/dev/null; then
  if [ -s .scratch/drive/plan-last.txt ]; then
    wc_last_age=$(( $(date +%s) - $(stat -c %Y .scratch/drive/plan-last.txt 2>/dev/null || date +%s) ))
    [ "$wc_catch" = yes ] || plan_last_line "$wc_last_age"
    cp .scratch/drive/plan-last.txt .scratch/drive/plan.txt 2>/dev/null || true
  else
    wc_unfinished=yes
  fi
else
  plan_keep_last "$(cat .scratch/drive/plan.txt 2>/dev/null)" .scratch/drive/plan-last.txt
  wc_unfinished=$(plan_unfinished "$(cat .scratch/drive/plan.txt 2>/dev/null)" "$wc_plan_rc")
fi
# The plan's own floor (round-lib.sh, budget_floor_wait, #2863) already stopped before it read anything: the
# rest of this tick reads the drive issue and its comments afresh too, so it waits for the same reason rather
# than spending what the plan just refused to.
if grep -q "nearly spent" .scratch/drive/plan.txt 2>/dev/null; then
  release_beside_end
  echo "nothing: GitHub's hourly budget is nearly spent; waiting for it to reset before reading anything else"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "start=no" >> "$GITHUB_OUTPUT"; echo "why=GitHub's hourly budget is nearly spent" >> "$GITHUB_OUTPUT"; fi
  exit 0
fi
# With no plan and no fix agent owed, the look says plainly that it is waiting for a plan and ends: never
# "start: N requests" with no plan to read (#3645), and never a silent end (#3619, #3641).
#
# #5105: the look still reads the approval. A round an earlier look already proposed, and nothing has changed for,
# starts from the saved proposal, rather than being proposed again by every look that runs out of time. Only owed
# requests wait for a plan, since the plan turns them into units.
wc_ranout=""
if [ "$wc_unfinished" = yes ]; then
  : > .scratch/drive/started-goals.txt 2>/dev/null || true
  wc_ranout="the plan did not finish${wc_plan_stage:+ (it was in the step \"$wc_plan_stage\")}, so this look starts only what an earlier look already proposed; the next look plans again"
  echo "ran out of time: $wc_ranout"
fi
# A checkout that could not be brought level with main (above) and a plan that printed nothing leave no
# proposal to act on; say so in one line rather than end with none (#5108).
if [ -n "$wc_sync" ] && [ -z "$fix" ] && [ ! -s .scratch/drive/plan.txt ]; then
  : > .scratch/drive/started-goals.txt 2>/dev/null || true
  release_beside_end
  wc_why="this checkout is behind main and could not be brought level with it (it has local changes or a diverged history), so the plan printed nothing; bring it level, or plan from a clean copy of main, and the next look plans again"
  echo "nothing: $wc_why"
  if [ -f .scratch/drive/round.txt ]; then checkout_stall "$wc_sync" >> .scratch/drive/round.txt; wc_areas=.claude/areas.txt; [ -f "$wc_areas" ] || wc_areas=.scratch/drive/areas-guessed.txt; sh "$here/publish-round.sh" --areas "$wc_areas" .scratch/drive/round.txt >/dev/null 2>&1; fi  # the last round, saying why nothing moves (#5185)
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "start=no" >> "$GITHUB_OUTPUT"; echo "why=$wc_why" >> "$GITHUB_OUTPUT"; fi
  exit 0
fi
# The drive issue and its tracking comment (wake_repeat_read, #2342) are read once, here, before the
# approval runs rather than after: a round already proposed, with nothing started, for two looks running
# (one short of the stall line, "proposed 3 times... ") is not made to wait a whole twenty minutes for
# dead_round_issues to free a unit with no real evidence behind it (#2513). DEAD_ROUND_MINUTES, read by
# approval.sh's dead_round_issues call, is set to 0 for this one look, so the round is checked for
# evidence now and a unit with none is dropped at once, letting the rest of the round (or the next one)
# go rather than repeat the same "held:" line a third time with nobody freed.
rk=$(wake_round_key "$(cat .scratch/drive/round.txt 2>/dev/null)")
drive_issue=$(gh api "repos/{owner}/{repo}/issues?labels=drive&state=open&per_page=1" --jq '.[0] // empty | [(.number|tostring), (.comments|tostring)] | @tsv' 2>/dev/null | tr -d '\r')
wc_issue=$(printf '%s' "$drive_issue" | cut -f1)
wc_rows=""
if [ -n "$wc_issue" ]; then
  wc_count=$(printf '%s' "$drive_issue" | cut -f2)
  for wc_page in $(comment_pages "${wc_count:-0}"); do
    wc_rows="${wc_rows}$(gh api "repos/{owner}/{repo}/issues/$wc_issue/comments?per_page=100&page=$wc_page" --jq '.[] | "\(.id)\t" + (.body | gsub("[\r\n]+"; " "))' 2>/dev/null)
"
  done
fi
prev=$(wake_repeat_read "$wc_rows")
pk=$(printf '%s' "$prev" | cut -f1); pc=$(printf '%s' "$prev" | cut -f2)
case "$pc" in ''|*[!0-9]*) pc=0 ;; esac
psince=$(wake_repeat_since "$wc_rows"); now_s=$(date -u +%s)
idle_long=no; [ -z "$rk" ] || [ "$rk" != "$pk" ] || idle_long=$(wake_idle_long "$psince" "$now_s")  # the same round left unstarted for fifteen minutes is an idle drive with Ready work waiting (#3030)
wc_heal=no
if [ -n "$rk" ] && [ "$rk" = "$pk" ] && [ "$pc" -ge 2 ]; then
  wc_heal=yes
  export DEAD_ROUND_MINUTES=0
  echo "the round named $(printf '%s' "$rk" | sed 's/ /, #/g; s/^/#/') was proposed with nothing started $((pc + 1)) times running; its evidence is checked now, not after twenty minutes"
elif [ "$idle_long" = yes ]; then
  wc_heal=yes
  export DEAD_ROUND_MINUTES=0
  echo "the round named $(printf '%s' "$rk" | sed 's/ /, #/g; s/^/#/') has sat unstarted for fifteen minutes with Ready work waiting; the drive is idle, so its evidence is checked now and the round starts"
fi
# Bounded the same way as the plan (#3541), so the other step that reads the drive issue can never be what
# leaves a tick with no line either. WAKE_APPROVAL_SECONDS sets the share it may take.
wc_appr_secs=${WAKE_APPROVAL_SECONDS:-120}
[ "$wc_catch" != yes ] || { wc_appr_secs=${WAKE_CATCHUP_SECONDS:-240}; APPROVAL_SECONDS=$((wc_appr_secs > 60 ? wc_appr_secs - 40 : wc_appr_secs)); export APPROVAL_SECONDS; }
echo "reading the approval (allowed $wc_appr_secs seconds)" > .scratch/drive/wake-step.txt 2>/dev/null; unstarted_why_keep "the last look was stopped before it finished checking what was approved, most likely by its time limit; the next look tries again"
rm -f .scratch/drive/approval-steps.txt 2>/dev/null
wc_at=$(date +%s); plan_bound_run --errs "$wc_appr_secs" .scratch/drive/approval.txt "${WAKE_APPROVAL:-$here/approval.sh}"; wc_appr_rc=$?; look_mark "the approval" "$wc_at"
out=$(cat .scratch/drive/approval.txt 2>/dev/null)
release_beside_end
wc_appr_cut=$(plan_bound_stopped "$wc_appr_rc"); case "$out" in *"ran out of time after "*) wc_appr_cut=yes ;; esac
wc_plan_cut=no; [ "$wc_catch" = yes ] || { wc_plan_cut=$(plan_bound_stopped "$wc_plan_rc"); [ "$wc_unfinished" != yes ] || wc_plan_cut=yes; }
short_looks_record "$wc_appr_cut" "$wc_plan_cut" "$wc_catch"
if [ "$(plan_bound_stopped "$wc_appr_rc")" = yes ]; then
  : > .scratch/drive/started-goals.txt 2>/dev/null || true; unstarted_why_keep "the start check ran out of time before it could send an agent; the next look tries again"  # (#7366)
  wc_step=$(sed -n 's/^approval: step \(.*\), [0-9]*s in$/\1/p' .scratch/drive/approval-steps.txt 2>/dev/null | tail -n 1)
  echo "nothing: the approval did not finish in $wc_appr_secs seconds${wc_step:+ (the last step it finished was \"$wc_step\")}, so no goal is started this look"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "start=no" >> "$GITHUB_OUTPUT"; echo "why=the approval did not finish in $wc_appr_secs seconds" >> "$GITHUB_OUTPUT"; fi
  exit 0
fi
# Goals approved from an older posted proposal that the plan no longer prints start nothing, and the tick says so (#2104).
stale=""; [ "$wc_unfinished" = yes ] || refused_as_older "$(cat .scratch/drive/plan.txt 2>/dev/null)" || stale=$(approved_not_planned "$(cat .scratch/drive/plan.txt 2>/dev/null)" "$out")
# A plan that ran out of time says nothing about what is still true: what it holds is the last round it finished, so a goal
# it does not print is not one it dropped. The approval already read the round on the board by its issues, so that round
# starts, and the look says why (#3789). Only a plan that finished may take a goal back.
if [ -n "$stale" ] && { [ "$(plan_bound_stopped "$wc_plan_rc")" = yes ] || [ "$wc_heal" = yes ]; }; then
  echo "put right: the plan ran out of time or has held this round back for two looks with nothing in progress, so its older words no longer hold the round back (#$(printf '%s' "$stale" | tr '\n' ' ' | sed 's/ $//; s/ /, #/g')); the round the builder approved starts as it stands"
  stale=""
fi
# A look that ran short of time planned only part of the board and kept the whole round proposed earlier, so the approval is
# read against that round, which it already is; a goal its partial plan does not print is not a goal taken back (#5344).
if [ -n "$stale" ] && [ "$(plan_is_partial "$(cat .scratch/drive/plan.txt 2>/dev/null)")" = yes ]; then
  echo "kept: this look ran short of time and planned only part of the board, so the whole round proposed earlier stands; its approved units start as they are (#$(printf '%s' "$stale" | tr '\n' ' ' | sed 's/ $//; s/ /, #/g'))"
  stale=""
fi
if [ -n "$stale" ]; then
  out=$(drop_stale_goals "$out" "$stale")
  out="nothing: the approval names goals the plan no longer prints (#$(printf '%s' "$stale" | tr '\n' ' ' | sed 's/ $//; s/ /, #/g')); none of them is started
$out"
fi
wc_closed=$(drive_closed_say "$(cat .scratch/drive/plan.txt 2>/dev/null)")
[ -z "$wc_closed" ] || out=$wc_closed  # no drive issue is open: no round could be published, so nothing from a stale proposal is approved; a fix agent owed below still goes (#5034)
req=$(WAKE_PRE_SECONDS=100000 look_step "reading the requests" 45 "${WAKE_REQUESTS:-$here/work-requests.sh}" 2>/dev/null)
# Owed requests wait for a plan that finished (#3645), since it turns them into units. A press of "send an agent" names its
# one change and needs none, so it is answered on this look whatever the plan did (#5731); a fix agent owed above needs none.
[ "$wc_unfinished" != yes ] || req=$(printf '%s\n' "$req" | grep '^send-agent ' || true)
commands_agents_held build && hold_agent_work "$fix" "$req" && { fix=$hold_fix; req=$hold_req; }  # agents held for this kind of session: said once, no start for work only an agent can do (#6459)
fix_red=$(printf '%s\n' "$fix" | grep '^fix-agent ')
[ -n "$fix_red" ] && echo "fix agents owed: $(printf '%s' "$fix_red" | sed 's/^fix-agent //' | tr '\n' ' ' | sed 's/ $//; s/ /, /g')"
fix_main=$(printf '%s\n' "$fix" | grep '^fix-main ')
[ -n "$fix_main" ] && echo "red main owed a fix, nobody on it: #$(printf '%s' "$fix_main" | sed 's/^fix-main //' | tr '\n' ' ' | sed 's/ $//; s/ /, #/g')"
printf '%s\n' "$fix" | grep -E '^(fix-refused|refused-ask|fix-conflict|fix-findings|bring-ahead|fix-replaced) '  # a change the queue will not land, or set aside for a conflict nobody is fixing, with the queue's words as the brief or the ask (refused-lib.sh, #3064; #3379)
[ -n "$fix" ] && req="$fix
$req"
d=$(wake_decision "$out" "$req")
printf '%s\n' "$out" | tr -d '\r' | grep -E '^(settle|held): ' || true  # what the approval settled is said in the look's own lines (#5694)
# The issues of the goals this look may start, left for started-check.sh to ask about once the look ends (#3404): a look says "started" only for what is still working.
printf '%s\n' "$out" | tr -d '\r' | sed 's/^[0-9]*\. //' | awk -F'\t' '$1 ~ /^dispatch [0-9]/ { print substr($1, 10) }' | tr ' ' '\n' > .scratch/drive/started-goals.txt 2>/dev/null || true
look_slow_line "$(cat "$LOOK_TIMES" 2>/dev/null)" "$(( $(date +%s) - LOOK_T0 ))"  # where a slow look spent its time (#5378)
kind=$(printf '%s' "$d" | cut -f1)
why=$(printf '%s' "$d" | cut -f2)
# A plan that could not read the board is the cause of a look that starts nothing, and the last line says it (#5975).
wc_unread=$(board_unread_of "$(cat .scratch/drive/plan.txt 2>/dev/null)")
[ "$kind" = start ] || [ -z "$wc_unread" ] || why="the board could not be read: $wc_unread"
[ "$kind" = start ] || why=$(plan_unpublished_why "$(cat .scratch/drive/plan.txt 2>/dev/null)" "$why")
if [ "$kind" = start ]; then unstarted_why_keep "$(work_start_why)"; echo "start: $why"; else unstarted_why_keep "the last look started nothing: $why"; echo "nothing: $why${wc_ranout:+; this look ran out of time before its plan finished}"; fi
# A round proposed again and again without starting is named as a stall, carrying the wake's own reason, once
# three wakes running have found the same round and started nothing (specs/023-drive-on-work, "A round
# proposed again and again without starting shows as a stall", #2342). The count lives on the drive issue
# itself, the way wake_fix_asked_comment already keeps a pull request's own state between separate runs.
# The issue and its prior count were already read above, before the approval ran (#2513); they are not
# read a second time here.
if [ -n "$wc_issue" ]; then
  sh "$here/reply-answer.sh" "$out" >/dev/null 2>&1 || true  # a reply that started nothing is answered once on the drive issue
  started=no; [ "$kind" = start ] && started=yes
  newcount=$(wake_repeat_count "$pk" "$pc" "$rk" "$started")
  if [ "$newcount" != "$pc" ] || [ "$rk" != "$pk" ]; then
    # The app posts it, not the builder's sign-in (app-post-lib.sh, #3320): this hidden count was most of what went out under the owner's name.
    . "$here/app-post-lib.sh"; . "$here/wake-repeat-lib.sh"
    wake_repeat_post "$wc_issue" "$(wake_repeat_comment "$rk" "$newcount" "$( [ "$rk" = "$pk" ] && [ "$started" = no ] && [ -n "$psince" ] && echo "$psince" || echo "$now_s")")" "$wc_rows"
  fi
  note=$(wake_repeat_note "$newcount" "$why")
  if [ -n "$note" ]; then
    echo "stall: $note"
    if [ -f .scratch/drive/round.txt ] && ! grep -q '^stall:' .scratch/drive/round.txt 2>/dev/null; then
      printf 'stall: %s\n' "$note" >> .scratch/drive/round.txt
      wc_areas=.claude/areas.txt; [ -f "$wc_areas" ] || wc_areas=.scratch/drive/areas-guessed.txt
      sh "$here/publish-round.sh" --issue "$wc_issue" --areas "$wc_areas" .scratch/drive/round.txt >/dev/null 2>&1
    fi
  fi
fi
# A summary owed is the last word of a look that starts nothing (#4192): the plan's own "summary: due" line is repeated
# after "nothing:", so a look never ends with the bare "nothing:" while the day's summary is still unwritten.
if [ "$kind" != start ]; then grep -m1 '^summary: due' .scratch/drive/plan.txt 2>/dev/null | tr -d '\r' | sed 's/$/, then end the tick; nothing is started/'; fi
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  if [ "$kind" = start ]; then echo "start=yes" >> "$GITHUB_OUTPUT"; else echo "start=no" >> "$GITHUB_OUTPUT"; fi
  echo "why=$why" >> "$GITHUB_OUTPUT"
fi
exit 0

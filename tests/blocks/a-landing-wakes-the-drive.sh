section 'a landing wakes the drive'
. "$root/scripts/drive/wake-lib.sh"
. "$root/scripts/drive/dead-round-lib.sh"
wk_tab=$(printf '\t')
eq "approved goals start a tick" "start${wk_tab}2 goals" "$(wake_decision "$(printf 'dispatch 301 302\ndispatch 303\napproved by Auto Drive\n')")"
eq "one goal is said in the singular" "start${wk_tab}1 goal" "$(wake_decision "$(printf 'merge 41\napproved by Maya, with Start this round\n')")"
eq "nothing approved ends at once, with approval's own words" "nothing${wk_tab}the latest proposal on issue 7 has no reply yet" "$(wake_decision 'nothing: the latest proposal on issue 7 has no reply yet')"
eq "a round still running holds, and no tick starts" "nothing${wk_tab}1 dispatch goal(s) wait for the running round (#301) to land" "$(wake_decision "$(printf 'nothing: 1 dispatch goal(s) wait for the running round (#301) to land\n')")"
eq "held lines alone start nothing" "nothing${wk_tab}1 dispatch goal(s) wait for the running round (#301) to land" "$(wake_decision 'held: 1 dispatch goal(s) wait for the running round (#301) to land')"
eq "a look that only settled a closed issue starts nothing and keeps the approval's reason" "nothing${wk_tab}no reply yet" "$(wake_decision "$(printf 'settle: #12 closed, nothing is left to build\nnothing: no reply yet\nnothing: no reply yet\n')")"
eq "an empty reading starts nothing" "nothing${wk_tab}nothing approved" "$(wake_decision '')"
eq "a dispatch wakes the drive" "yes yes yes" "$(wake_event_wanted workflow_dispatch '') $(wake_event_wanted repository_dispatch '') $(wake_event_wanted workflow_run '')"
eq "the start-round comment wakes it" "yes" "$(wake_event_wanted issue_comment 'Queue request: start-round by maya')"
eq "so do Start now, Start this next, hold-agent and send-agent" "yes yes yes yes" "$(wake_event_wanted issue_comment 'Queue request: start-now by maya') $(wake_event_wanted issue_comment 'Queue request: start-next #12 by maya') $(wake_event_wanted issue_comment 'Queue request: hold-agent #12 by maya') $(wake_event_wanted issue_comment 'Queue request: send-agent #41 by maya')"
eq "a request the drive still owes starts a tick with nothing approved" "start${wk_tab}1 request" "$(wake_decision 'nothing: no reply yet' 'start-now 12 by maya')"
eq "approved goals still say goals when requests are owed too" "start${wk_tab}1 goal" "$(wake_decision 'dispatch 301' 'start-next 12 by maya')"
eq "no request owed leaves the reading as it was" "nothing${wk_tab}no reply yet" "$(wake_decision 'nothing: no reply yet' '')"
eq "any other comment does not" "no no" "$(wake_event_wanted issue_comment 'Looks good to me') $(wake_event_wanted issue_comment 'Queue request: land-now #12 by maya')"
# A red change with nobody on it is owed a fix agent within five minutes, before the plan (#1897).
wf_now=1800000000
wf_rows="41${wk_tab}yes${wk_tab}no${wk_tab}$((wf_now - 840))${wk_tab}
42${wk_tab}yes${wk_tab}no${wk_tab}$((wf_now - 270))${wk_tab}
43${wk_tab}yes${wk_tab}no${wk_tab}$((wf_now - 120))${wk_tab}
44${wk_tab}yes${wk_tab}yes${wk_tab}$((wf_now - 900))${wk_tab}
45${wk_tab}no${wk_tab}no${wk_tab}$((wf_now - 900))${wk_tab}
46${wk_tab}yes${wk_tab}no${wk_tab}$((wf_now - 900))${wk_tab}$((wf_now - 600))
47${wk_tab}yes${wk_tab}no${wk_tab}$((wf_now - 900))${wk_tab}$((wf_now - 1200))"
eq "a red change nobody is on for about five minutes is owed a fix agent, the longest first; a young, held, green or already-asked one is not; an ask older than the push is asked again" "fix-agent 47
fix-agent 41
fix-agent 42" "$(wake_fix_owed "$wf_now" "$wf_rows")"
eq "no pull request owes nothing" "" "$(wake_fix_owed "$wf_now" "")"
eq "an owed fix agent starts a tick even with nothing approved" "start${wk_tab}1 request" "$(wake_decision 'nothing: no reply yet' "$(wake_fix_owed "$wf_now" "41${wk_tab}yes${wk_tab}no${wk_tab}$((wf_now - 840))${wk_tab}")")"
eq "the ask the wake leaves on a pull request starts the line the look reads" "1" "$(wake_fix_asked_comment | grep -c '^Fix agent asked')"
eq "the wake check looks for it before the plan, and the ten-minute look ends there with none owed" "1 2 1" "$(grep -c 'fix-owed.sh' "$root/scripts/drive/wake-check.sh") $(grep -c 'WAKE_QUICK' "$root/scripts/drive/wake-check.sh") $(grep -c 'cron:' "$root/../.github/workflows/drive-wake.yml")"
wf_dir=$(mktemp -d); mkdir -p "$wf_dir/bin"
printf '#!/bin/sh\necho "fix-agent 51"\n' > "$wf_dir/fix.sh"; printf '#!/bin/sh\nexit 0\n' > "$wf_dir/none.sh"
# A stand-in gh, so the look never reads or writes the real drive issue.
printf '#!/bin/sh\nexit 1\n' > "$wf_dir/bin/gh"; chmod +x "$wf_dir/bin/gh"
eq "the quick look with a fix agent owed goes on and starts a tick" "fix agents owed: 51
start: 1 request" "$(cd "$wf_dir" && WAKE_QUICK=yes WAKE_FIX_OWED="$wf_dir/fix.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN=/dev/null WAKE_APPROVAL="$wf_dir/none.sh" WAKE_REQUESTS="$wf_dir/none.sh" PATH="$wf_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" | grep -v '^not published')"
eq "the quick look with none owed ends at once and plans nothing" "nothing: no red change is waiting for an agent" "$(cd "$wf_dir" && WAKE_QUICK=yes WAKE_FIX_OWED="$wf_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN=/dev/null WAKE_APPROVAL="$wf_dir/none.sh" WAKE_REQUESTS="$wf_dir/none.sh" PATH="$wf_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh")"
# #3122: a red-main issue nobody is on is owed a fix agent too, the same way
# as a red pull request, so it is seen by the very next look rather than
# waiting for a person to run the plan by hand.
printf '#!/bin/sh\necho "fix-main 99"\n' > "$wf_dir/mainfix.sh"
eq "a red main owed a fix starts the quick look too, with no fix agent of its own owed" "red main owed a fix, nobody on it: #99
start: 1 request" "$(cd "$wf_dir" && WAKE_QUICK=yes WAKE_FIX_OWED="$wf_dir/none.sh" WAKE_FIX_MAIN_OWED="$wf_dir/mainfix.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN=/dev/null WAKE_APPROVAL="$wf_dir/none.sh" WAKE_REQUESTS="$wf_dir/none.sh" PATH="$wf_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" | grep -v '^not published')"
eq "the quick look with neither a pull request's nor main's fix owed still ends at once" "nothing: no red change is waiting for an agent" "$(cd "$wf_dir" && WAKE_QUICK=yes WAKE_FIX_OWED="$wf_dir/none.sh" WAKE_FIX_MAIN_OWED="$wf_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN=/dev/null WAKE_APPROVAL="$wf_dir/none.sh" WAKE_REQUESTS="$wf_dir/none.sh" PATH="$wf_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh")"
eq "the wake check looks for a red main owed a fix too, before the plan" "1" "$(grep -c 'fix-main-owed.sh' "$root/scripts/drive/wake-check.sh")"
eq "the drive skill says a red main with nobody on it comes first too, dispatched before any proposal or reply" "1 1" "$(grep -c 'fix-main-owed.sh' "$root/skills/project-drive/SKILL.md") $(grep -c 'red main owed a fix, nobody on' "$root/skills/project-drive/SKILL.md")"
# fix-main-owed.sh itself (#3122): read the open red-main issue nobody is on,
# the same claim fix-owed.sh reads for a pull request, but counted from the
# issue's own opened time rather than a push.
fm_dir=$(mktemp -d); mkdir -p "$fm_dir/bin"
cat > "$fm_dir/bin/gh" <<'FMGHEOF'
#!/bin/sh
[ "$1" = auth ] && exit 0
shift; url=
while [ $# -gt 0 ]; do case "$1" in repos/*) url=$1 ;; esac; shift; done
case "$url" in
  "repos/{owner}/{repo}/issues?labels=ci-red&state=open&per_page=1") cat "$FAKE/issue" 2>/dev/null ;;
  "repos/{owner}/{repo}/issues/"*"/comments"*) n=${url#*issues/}; cat "$FAKE/comments-${n%%/*}" 2>/dev/null ;;
  "repos/{owner}/{repo}/actions/runs/"*) cat "$FAKE/run-status" 2>/dev/null ;;
esac
FMGHEOF
chmod +x "$fm_dir/bin/gh"
fm_look() { (cd "$fm_dir" && FAKE="$fm_dir" PATH="$fm_dir/bin:$PATH" sh "$root/scripts/drive/fix-main-owed.sh" "$@"); }
fm_tab=$(printf '\t')
eq "no open red-main issue owes nothing" "" "$(rm -f "$fm_dir/issue" "$fm_dir/comments-61"; fm_look)"
printf '61%s%s\n' "$fm_tab" "$(($(date +%s) - 1200))" > "$fm_dir/issue"; : > "$fm_dir/comments-61"
eq "an open red-main issue, twenty minutes old and nobody on it, is owed a fix agent" "fix-main 61" "$(fm_look)"
printf '61%s%s\n' "$fm_tab" "$(($(date +%s) - 60))" > "$fm_dir/issue"
eq "one just opened, within its grace, is left for the plan's own look" "" "$(fm_look)"
printf '61%s%s\n' "$fm_tab" "$(($(date +%s) - 1200))" > "$fm_dir/issue"
printf '1%s%s%sClaim: tok1%s\n' "$fm_tab" "$(($(date +%s) - 300))" "$fm_tab" "$fm_tab" > "$fm_dir/comments-61"
eq "one a fix agent already claimed is left alone" "" "$(fm_look)"
printf '1%s%s%sClaim: tok1%s\n2%s%s%sClaim released: tok1%s\n' "$fm_tab" "$(($(date +%s) - 900))" "$fm_tab" "$fm_tab" "$fm_tab" "$(($(date +%s) - 600))" "$fm_tab" "$fm_tab" > "$fm_dir/comments-61"
eq "a claim already released is not read as somebody on it" "fix-main 61" "$(fm_look)"
rm -rf "$fm_dir"
wk_units=$(cat "$fx/drive-wake-restart/units.tsv")
eq "no branch, old and no agent running is restarted; young or a live agent is starting; a branch or pull request is working" "301${wk_tab}restart
302${wk_tab}working
303${wk_tab}starting
304${wk_tab}starting
305${wk_tab}working" "$(wake_units_read 2000 "$wk_units")"
eq "a dot is blue only for a unit that made something" "working starting" "$(wake_unit_state 2000 1000 yes no no no) $(wake_unit_state 2000 1000 no no no yes)"
eq "the restart is said in one line" "1" "$(wake_restart_comment | wc -l | tr -d ' ')"
dr_units=$(printf '\t301 302\n531\t303\n\t304\n')
dr_branches=$(printf 'main\nissue-304-seed-packets\nissue-3040\n')
eq "a round younger than twenty minutes is never dead" "" "$(dead_round_issues 2000 1000 "$dr_branches" "$dr_units")"
eq "a unit with no pull request and no branch for twenty minutes is dead; a pull request or a branch is evidence" "301 302" "$(dead_round_issues 2400 1000 "$dr_branches" "$dr_units")"
eq "a branch named for another issue is no evidence (issue-3040 is not 304)" "304" "$(dead_round_issues 2400 1000 "$(printf 'issue-3040\n')" "$(printf '\t304\n')")"
eq "an unknown start time says nothing" "" "$(dead_round_issues 2400 '' "$dr_branches" "$dr_units")"
# #5624: a unit whose issue holds a live claim is never one that left nothing, however long it has gone without a push.
eq "a claimed unit with no branch at 25 minutes is not dead; its claim frees the whole unit" "" "$(dead_unclaimed "$dr_units" "$(dead_round_issues 2500 1000 "" "$(printf '\t5624 5750\n')")" "5750")"
eq "a unit whose claim has expired or ended (none live) is still dead, and a claim on one unit spares only that unit" "301 302" "$(dead_unclaimed "$dr_units" "301 302 303" "303")"
# #5775: a release issue the script owns is never a dispatch.
. "$root/scripts/drive/release-lib.sh"
eq "an open release issue is held for the release script, any State; other issues are not" "hold${wk_tab}5800${wk_tab}Release the plugin as 1.2.3${wk_tab}the release script prepares this release itself, so no agent is sent" "$(release_issue_holds "$(printf 'issue\t5800\tRelease the plugin as 1.2.3\tstate: ready\tx\nissue\t5801\tWater the rooftop beds\tstate: ready\tx\n')")"
eq "releasing the dead units keeps a claimed one in progress and drops the rest" "$(printf '303\n400')" "$(idle_claimed() { echo "303 "; }; release_dead_units "$dr_units" "301 302 303" "$(printf '301\n302\n303\n400\n')" 2>/dev/null)"
eq "approval.sh releases dead units through the claim check" "1" "$(grep -c 'release_dead_units' "$root/scripts/drive/approval.sh")"
# #2513: a round proposed with nothing started, two looks running, is not made to wait the usual
# twenty minutes for a third identical "held:" line; wake-check.sh sets MINUTES to 0 for this one
# look (an explicit fifth argument dead_round_issues already took), so a unit with no real evidence
# is checked, and freed, moments after the round started, not twenty minutes later.
eq "MINUTES of 0 checks a round for evidence moments after it started, not after twenty minutes" "301 302" "$(dead_round_issues 1010 1000 "$dr_branches" "$dr_units" 0)"
eq "approval.sh's dead-round check reads DEAD_ROUND_MINUTES from the environment, 20 by default" "1" "$(grep -c 'dead_round_issues .*DEAD_ROUND_MINUTES:-20' "$root/scripts/drive/approval.sh")"
eq "the wake check sets it to 0 once a round has gone two looks running with nothing started, or fifteen minutes idle" "2" "$(grep -c 'export DEAD_ROUND_MINUTES=0' "$root/scripts/drive/wake-check.sh")"
eq "the dead round's restart is said in one line" "1" "$(dead_round_comment | wc -l | tr -d ' ')"
# #3740: a unit with an open pull request is never one that left nothing, however long its checks wait in line.
dr_pulls=$(printf '3731\tno\t3622,3730\t\n3728\tno\t\t3714\n')
dr_open_units=$(printf '\t3622\n\t3714 3722\n\t3572\n')
eq "an open pull request that closes or refers to an issue of a unit is its evidence: only the unit with none is dead" "3572" "$(dead_round_issues 2400 1000 "" "$dr_open_units" 20 "$dr_pulls")"
eq "with no pull request lines the same units are all dead, as before" "3622 3714 3722 3572" "$(dead_round_issues 2400 1000 "" "$dr_open_units" 20)"
eq "a held dispatch names the open pull requests of the running round" "#3731, #3728" "$(round_pull_names "3622 3714" "$dr_pulls")"
eq "no open pull request on the round names none" "" "$(round_pull_names "3572" "$dr_pulls")"
eq "approval.sh hands the pull lines to the dead-round check and names the pull request on a held line" "2" "$(grep -c 'dead_round_issues .*"\$pull_lines"\|round_pull_names' "$root/scripts/drive/approval.sh")"
# #3789: a round never waits on work nobody is on.
ur_inprog=$(printf '3500\n3501\n3502\n')
eq "an In progress issue with no branch and no open pull request is unattended once the round has had its grace" "3501" "$(unattended_round_issues 2000 1000 "$ur_inprog" "$(printf 'issue-3500-x\nissue-35020\n')" "$(printf '3731\tno\t3502\t\n')")"
eq "a round younger than its grace, or of an unknown start, frees nothing" "" "$(unattended_round_issues 1100 1000 "$ur_inprog" "" ""; unattended_round_issues 2000 '' "$ur_inprog" "" "")"
eq "wake-check.sh does not let a plan that ran out of time take a goal back, and says it put it right" "1 1" "$(grep -c 'plan_bound_stopped "\$wc_plan_rc")" = yes \] || \[ "\$wc_heal" = yes' "$root/scripts/drive/wake-check.sh") $(grep -c 'put right:' "$root/scripts/drive/wake-check.sh")"
eq "the tick says how many agents it left running" "Left running when this tick ended: no agents.|Left running when this tick ended: 1 agent.|Left running when this tick ended: 3 agents." "$(wake_agents_left 0)|$(wake_agents_left 1)|$(wake_agents_left 3)"
wk_yml="$root/../.github/workflows/drive-wake.yml"
[ ! -f "$wk_yml" ] || eq "the work step runs the tick and takes up later starts beside it (#7446)" "1" "$(grep -c 'sh plugin/scripts/drive/work-ticks.sh' "$wk_yml")"
if [ -f "$wk_yml" ]; then
  eq "the wake runs on the drive's own runner, never a hosted one" "1 0" "$(grep -c 'runs-on: \[drive\]' "$wk_yml") $(grep -cE 'runs-on:.*(ubuntu|macos|windows-latest)' "$wk_yml")"
  eq "the wake is started by a dispatch, the service's dispatch and a comment, never by a drain run that ended (#5821)" "3 0" "$(grep -cE '^  (workflow_dispatch|repository_dispatch|issue_comment):' "$wk_yml") $(grep -cE '^  workflow_run:' "$wk_yml")"
  wk_drain="$root/../.github/workflows/queue-drain.yml"; wk_tmpl="$root/templates/.github/workflows/queue-drain.yml"
  eq "the drain dispatches the drive's wake itself, once, only when it ran the queue, whatever way it ended, never failing the drain; the template says the same" "1 1 1 1 1" "$(grep -c 'event_type=drive-wake' "$wk_drain") $(grep -c "if: always() && steps.recent.outputs.skip != 'yes' && steps.due.outputs.skip != 'yes'" "$wk_drain") $(grep -c 'event_type=drive-wake .*|| true' "$wk_drain") $(grep -c 'event_type=drive-wake' "$wk_tmpl") $(cmp -s "$wk_drain" "$wk_tmpl" && echo 1)"
  eq "the model step runs only when something is approved, in a job of its own that a look never waits for (#2443)" "1 1 2" "$(grep -c "if: \${{ needs.look.outputs.start == 'yes' }}" "$wk_yml") $(sed -n '/^  look:/,/^  drive:/p' "$wk_yml" | grep -c "&& 'drive-look' ||") $(grep -cE '^  (look|drive):' "$wk_yml")"
  eq "the look never takes the drive's runner, and the work has no place in line with the look (#2443)" "1 0" "$(grep -c 'runs-on: .*QUEUE_RUNS_ON.*linux-build.*"self-hosted","windows"' "$wk_yml") $(grep -c 'group: drive-wake' "$wk_yml")"
fi

# #2342: a round proposed again and again without starting shows as a stall, on the Work tab and in the
# drive's log, carrying the wake's own reason each time; a start, or a different round, clears it.
eq "a round's key is its units' issues, ascending, however the lines wrote them" "12 14" "$(wake_round_key "$(printf 'status: proposed\nunit: 14 12 | why: both | areas: watering\n')")"
eq "two unit lines are one key, each issue once" "12 14 16" "$(wake_round_key "$(printf 'unit: 12 14 | areas: none\nunit: 16 | areas: none\n')")"
eq "held work with no unit line is an empty key" "" "$(wake_round_key "$(printf 'status: proposed\nhold: 16 | why: waits | areas: none\n')")"
eq "nothing started is a count of 1 for a round never tracked before" "1" "$(wake_repeat_count '' '' '12 14' no)"
eq "the same round, still nothing started, counts on" "3" "$(wake_repeat_count '12 14' 2 '12 14' no)"
eq "a different round, even an empty one, starts its own count at 1" "1" "$(wake_repeat_count '12 14' 5 '16' no)"
eq "a start clears the count at once, whatever it was" "0" "$(wake_repeat_count '12 14' 5 '12 14' yes)"
eq "a non-numeric previous count reads as zero, not a parse error" "1" "$(wake_repeat_count '12 14' bogus '12 14' no)"
eq "fewer than three repeats says nothing" "" "$(wake_repeat_note 1 'nothing approved')$(wake_repeat_note 2 'nothing approved')"
eq "three repeats names the wake's own reason" "proposed 3 times running with nothing started: nothing approved" "$(wake_repeat_note 3 'nothing approved')"
eq "more than three still names it, with the growing count" "proposed 5 times running with nothing started: no reply yet" "$(wake_repeat_note 5 'no reply yet')"
eq "the tracking comment carries the round's key and its count, read back the same way" "12 14${wk_tab}3" "$(wake_repeat_read "$(printf '1\tsomething else\n2\t%s\n' "$(wake_repeat_comment '12 14' 3)")")"
eq "the newest tracking comment wins over an older one" "16${wk_tab}1" "$(wake_repeat_read "$(printf '1\t%s\n2\t%s\n' "$(wake_repeat_comment '12 14' 2)" "$(wake_repeat_comment 16 1)")")"
eq "no tracking comment yet reads as an empty key with a count of zero" "${wk_tab}0" "$(wake_repeat_read '')"
eq "the wake check tracks the round proposed and the start decided, on the drive issue, and says the stall in its own log" "1 1 1" "$(grep -c 'wake_round_key' "$root/scripts/drive/wake-check.sh") $(grep -c 'wake_repeat_count' "$root/scripts/drive/wake-check.sh") $(grep -c 'wake_repeat_note' "$root/scripts/drive/wake-check.sh")"
# #3030: an idle drive (Ready work, the same round left unstarted for fifteen minutes) checks its round's evidence now.
eq "the tracking comment carries when the round was first left unstarted, and reads back the same key and count" "12 14${wk_tab}3 1000" "$(c=$(wake_repeat_comment '12 14' 3 1000); printf '%s%s%s' "$(wake_repeat_read "$c")" ' ' "$(wake_repeat_since "$c")")"
eq "a comment without a time reads as none" "" "$(wake_repeat_since "$(wake_repeat_comment '12 14' 3)")"
eq "an idle drive: the same round fifteen minutes unstarted is long" "yes" "$(wake_idle_long 1000 1900)"
eq "fourteen minutes is not" "no" "$(wake_idle_long 1000 1840)"
eq "no time known is never idle" "no" "$(wake_idle_long '' 1900)"
eq "the wake check reads that time and sets the evidence check at once when the drive is idle" "1 1" "$(grep -c 'wake_idle_long' "$root/scripts/drive/wake-check.sh") $(grep -c 'sat unstarted for fifteen minutes' "$root/scripts/drive/wake-check.sh")"

# #2984: which of the four things started this tick, in one word.
eq "the plugin wake's own kind wins over the timed drive's flag its connection was started with (#6824)" "wake look" "$(wake_started_by 1 wake '') $(wake_started_by 1 look 1)"
eq "with no wake kind, the desktop app's timed drive wins" "timed-drive" "$(wake_started_by 1 '' 1)"
eq "the plugin wake's own kind, taking a wake" "wake" "$(wake_started_by '' wake '')"
eq "the plugin wake's own kind, taking a look" "look" "$(wake_started_by '' look '')"
eq "the runner-wake workflow's own marker, with no plugin wake kind" "runner-wake" "$(wake_started_by '' '' 1)"
eq "none of the three is an open session, run by hand" "by-hand" "$(wake_started_by '' '' '')"
eq "an unrecognised wake kind is not trusted as one" "by-hand" "$(wake_started_by '' bogus '')"
eq "the word travels with publish-round.sh's own comment, hidden the way the proposal marker is" "1" "$(grep -c '^  printf .<!-- sipnship-started-by %s -->' "$root/scripts/drive/publish-round.sh")"
eq "wake-tick.js carries the plugin wake's own kind to the check it runs, the tick it spawns and the record of a pass (#3016)" "3" "$(grep -c 'SIPNSHIP_WAKE_KIND: kind' "$root/console/wake-tick.js")"
eq "the runner-wake workflow sets its own marker on the look and on the tick, so its quiet looks are not counted as by hand (#3016)" "2" "$(grep -c 'SIPNSHIP_RUNNER_WAKE: \"1\"' "$root/../.github/workflows/drive-wake.yml")"
eq "the look job's own env carries the marker, which its plan and stalled-round publishes inherit (#3016)" "1" "$(awk '/^  look:/ { l = 1 } /^  drive:/ { l = 0 } l && /SIPNSHIP_RUNNER_WAKE: "1"/ { n++ } END { print n + 0 }' "$root/../.github/workflows/drive-wake.yml")"
# #3418: a project with no runner wake has no timed drive either, so a failed look must never tell the builder
# one will pick the round up; it is this connection's own next look, the same words wake-lib.sh uses for a pass.
eq "wake-tick.js never promises a timed drive this project may not have; it names its own next look instead" "0 4" "$(grep -c 'the timed drive takes it next' "$root/console/wake-tick.js") $(grep -c 'drive.s next look takes it' "$root/console/wake-tick.js")"
eq "a woken tick stays for its agents on a builder's own machine too, not only the project's runner (#3418)" "1 1 0" "$(grep -c 'SIPNSHIP_WAKE_KIND. is set' "$root/skills/project-drive/SKILL.md") $(grep -c 'console/wake-tick.js' "$root/skills/project-drive/SKILL.md") $(grep -c 'headless session kills the background agents it started ten minutes' "$root/skills/project-drive/SKILL.md")"
eq "the backstop names itself as the runner's alone, so a builder's own machine's tick leans on rule 1 instead" "1" "$(grep -c 'It catches only the project.s own runner' "$root/skills/project-drive/SKILL.md")"
# #3013, #3017: a start a connected plugin wake heard and did not take, recorded with why.
. "$root/scripts/drive/wake-passed-lib.sh"
wk_pass=$(wake_passed_comment wake runner-wake-busy "Maya's laptop")
eq "a pass is said in plain words and carries its marker: who heard it, why, and which machine" "Maya's laptop, connected to this project, heard a press and did not start the round: it was left to the project's own wake, which was already on it.

<!-- sipnship-wake-passed {\"by\":\"wake\",\"why\":\"runner-wake-busy\",\"machine\":\"Maya's laptop\"} -->" "$wk_pass"
eq "an unknown kind reads as a wake, an unknown reason as other, and a machine name cannot break the marker" '<!-- sipnship-wake-passed {"by":"wake","why":"other","machine":"Mayas laptop"} -->' "$(wake_passed_comment bogus nope 'Maya"s <laptop>' | tail -n 1)"
eq "with no machine name the comment still says a connected computer heard it" "A computer connected to this project heard a press and did not start the round: the coding agent could not be started on that computer, so your drive's next look takes it." "$(wake_passed_comment look agent-not-started '' | head -n 1)"
wk_pdir=$(mktemp -d); mkdir -p "$wk_pdir/bin"
printf '#!/bin/sh\ncase "$*" in *labels=drive*) echo 99 ;; *issues/99/comments*) printf "%%s\\n" "$*" > "$WK_PDIR/posted"; for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$WK_PDIR/body" ;; esac; done ;; esac\nexit 0\n' > "$wk_pdir/bin/gh"; chmod +x "$wk_pdir/bin/gh"
eq "wake-passed.sh posts the comment on the open drive issue, as the kind that heard it" "Recorded on #99: the plugin wake did not take this start (check-failed).|look" "$(WK_PDIR="$wk_pdir" SIPNSHIP_WAKE_KIND=look PATH="$wk_pdir/bin:$PATH" sh "$root/scripts/drive/wake-passed.sh" check-failed "Maya's laptop")|$(sed -n 's/.*"by":"\([^"]*\)".*/\1/p' "$wk_pdir/body")"
printf '#!/bin/sh\nexit 0\n' > "$wk_pdir/bin/gh"
eq "with no drive issue open, nothing is posted and it says why" "1" "$(PATH="$wk_pdir/bin:$PATH" sh "$root/scripts/drive/wake-passed.sh" runner-wake-busy 2>/dev/null; echo $?)"
rm -rf "$wk_pdir"

# #4192: a look that starts nothing still ends on the summary owed, so the day's summary is never skipped.
printf '#!/bin/sh\necho "summary: due; post the summary on issue 7"\n' > "$wf_dir/due.sh"
eq "a look with a summary owed and nothing approved ends on the summary line" "summary: due; post the summary on issue 7, then end the tick; nothing is started" "$(cd "$wf_dir" && WAKE_FIX_OWED="$wf_dir/none.sh" WAKE_FIX_MAIN_OWED="$wf_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$wf_dir/due.sh" WAKE_APPROVAL="$wf_dir/none.sh" WAKE_REQUESTS="$wf_dir/none.sh" PATH="$wf_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" | tail -n 1)"

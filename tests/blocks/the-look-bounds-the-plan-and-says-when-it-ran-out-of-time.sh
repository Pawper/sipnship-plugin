section 'the look bounds the plan and says when it ran out of time (#3541)'
. "$root/scripts/drive/plan-bound-lib.sh"
eq "a plan stopped at its bound says so, naming the seconds it was allowed" "not published: the plan did not finish in 180 seconds, so the Work tab still shows the last round it was given." "$(plan_bound_line 180)"
eq "timeout's own code for a bound reached is read as one" "yes" "$(plan_bound_stopped 124)"
eq "and so is the code for one it had to end harder" "yes" "$(plan_bound_stopped 137)"
eq "a run that ended on its own is not a bound reached" "no" "$(plan_bound_stopped 0)"
eq "a plan that published its round keeps its own line" "published: the round is on the Work tab." "$(plan_published_line 'read the board: 12 issues
published: the round is on the Work tab.' 0 180)"
eq "a plan that said why it published nothing keeps that reason" "not published: the board could not be read, so the Work tab still shows the last round it was given." "$(plan_published_line 'not published: the board could not be read, so the Work tab still shows the last round it was given.' 0 180)"
eq "a plan that ended in time with no line at all gets the standing one" "not published: the plan printed no proposal, so the Work tab still shows the last round it was given." "$(plan_published_line '' 0 180)"
eq "an empty plan file with the bound reached says the bound, not that it proposed nothing (#3541)" "not published: the plan did not finish in 180 seconds, so the Work tab still shows the last round it was given." "$(plan_published_line '' 124 180)"
eq "a plan stopped before it could publish says the bound, whatever stage line it reached" "not published: the plan did not finish in 180 seconds, so the Work tab still shows the last round it was given." "$(plan_published_line 'read the board: 60 issues, 30 pull requests
stage: board read' 124 180)"
eq "a plan's soft deadline is ten seconds before its late mark on a long bound, or half of a short one (#3714, #3876)" "80 30" "$(PLAN_SECONDS=150 plan_soft_deadline) $(PLAN_SECONDS=60 plan_soft_deadline)"
eq "a plan run with no bound has no soft deadline" "" "$(env -u PLAN_SECONDS -u PLAN_SOFT_SECONDS sh -c '. "$1"; plan_soft_deadline' x "$root/scripts/drive/plan-bound-lib.sh")"
eq "PLAN_SOFT_SECONDS sets the soft deadline itself" "40" "$(PLAN_SECONDS=150 PLAN_SOFT_SECONDS=40 plan_soft_deadline)"
eq "before the deadline the plan is not short of time" "no" "$(plan_time_short 74 75)"
eq "at the deadline it is" "yes" "$(plan_time_short 75 75)"
eq "with no deadline it never is" "no" "$(plan_time_short 9999 '')"
# #3876: a look short of time plans the ready issues asked for first in the next round, then the fixes for a red main, then the
# rest by number from a place the clock turns, so none waits for ever: a look keeps nothing between runs (its checkout is
# cleaned, the next may run in another folder). Maya's board: 150 ready issues, time for 40 a look, a look every twenty minutes.
. "$root/scripts/drive/owner-lib.sh"; . "$root/scripts/drive/snapshot-rows-lib.sh"; . "$root/scripts/drive/plan-order-lib.sh"
po_facts=$(awk 'BEGIN { for (i = 1; i <= 150; i++) printf "issue\t%d\tBed %d\tstate:ready\t2026-12-0%dT09:00:00Z\tb\n", 1000 + i, i, 1 + i % 9; print "issue\t2000\tRoof map\tstate:in-progress\tt\tb"; print "issue\t2001\tThe drive\tdrive,state:ready\tt\tb" }')
po_seen=""; po_first=yes; po_p=2950000
for po_look in 1 2 3 4 5; do
  po_dir=$(mktemp -d)  # a fresh, empty folder each look, as a cleaned checkout on any machine is
  po_order=$(cd "$po_dir" && plan_ready_order "$po_facts" "1150 1003" "1077" "$po_p" | awk -F'\t' '{ print $2 }')
  [ "$(printf '%s\n' "$po_order" | head -n 3 | tr '\n' ' ')" = "1003 1150 1077 " ] || po_first=no
  po_n=0; for po_i in $po_order; do
    case "$po_i" in 2000|2001) continue ;; esac
    case " 1150 1003 " in *" $po_i "*) po_seen="$po_seen $po_i"; continue ;; esac
    [ "$po_n" -lt 40 ] || continue; po_n=$((po_n + 1)); po_seen="$po_seen $po_i"
  done
  po_p=$((po_p + 2))
done
eq "five looks keeping nothing between them reach every one of the 150, asked-for first and the fix for main next every time" "150 yes" "$(printf '%s\n' $po_seen | sort -u | wc -l | tr -d ' ') $po_first"
eq "the order lists each issue once, and two periods start in different places" "152 yes" "$(plan_ready_order "$po_facts" "" "" 7 | wc -l | tr -d ' ') $([ "$(plan_ready_order "$po_facts" "" "" 7 | head -n 1)" != "$(plan_ready_order "$po_facts" "" "" 8 | head -n 1)" ] && echo yes)"
eq "the period is the clock's ten minutes, or the one a test gives" "2950000|yes" "$(PLAN_PERIOD=2950000 plan_period)|$([ "$(PLAN_PERIOD= plan_period)" -ge $(( 1764800000 / 600 )) ] && echo yes)"
# The cut reads the time the plan has run; dash, the sh of Debian and Ubuntu, keeps no SECONDS, so the clock against the
# plan's own start stands in, and no counter is never read as past the deadline.
eq "with no SECONDS: the clock against the plan's start, and with neither, no time at all" "no yes 0" "$( (unset SECONDS; date() { echo 2000; }; PLAN_T0=1990; plan_time_short "$(plan_elapsed)" 100) ) $( (unset SECONDS; date() { echo 2000; }; PLAN_T0=1800; plan_time_short "$(plan_elapsed)" 100) ) $( (unset SECONDS PLAN_T0; plan_elapsed) )"  # the clock is a stand-in: no test waits on the real one (#3990)
eq "time left before the bound, and none with no bound" "50|" "$( (unset SECONDS; date() { echo 2000; }; PLAN_SECONDS=150; PLAN_T0=1900; plan_time_left) )|$( (PLAN_SECONDS=; plan_time_left) )"
# What the plan proposes when the drive issue could not be read: no start, and a note says why.
po_round=$(printf 'dispatch 11\tBeds\ndispatch 12 13\tSeeds | Tiers\nfix-pr 40\tFrost\nstop: proposal ready for approval\n')
eq "a look that read the drive issue keeps every start" "3" "$(plan_keep_looked "$po_round" yes | grep -vc '^stop')"
eq "the drive issue not read: no start at all, and it says why" "0 1" "$(plan_keep_looked "$po_round" no | grep -c '^dispatch') $(plan_keep_looked "$po_round" no | grep -c "work in flight could not be read")"
eq "the drive issue's lookup failing, or a page of it, is not read; none at all is read" "no no yes" "$(plan_drive_read_word lookup-failed '') $(plan_drive_read_word "$(printf '7\tx\t1\n')" "$(printf 'a\nb\n%s\n' "$DRIVE_UNREAD_MARK")") $(plan_drive_read_word '' '')"
# The whole plan, run as a look runs it with a limit: three ready issues, one asked for, the soft deadline already past. Every
# one of them is still placed (#3955): past the deadline only the comments of those not asked for go unread.
po_wt=$(mktemp -d); mkdir -p "$po_wt/bin"
printf '#!/bin/sh\ncase "$*" in *"${PO_FAIL:-no such call}"*) exit 1 ;; esac\nexit 0\n' > "$po_wt/bin/gh"; chmod +x "$po_wt/bin/gh"
printf 'issue\t11\tShow the bed map\tstate:ready\t2026-12-04T09:00:00Z\tb\tsrc/beds.ts\tsrc/beds.ts\nissue\t12\tSeed list\tstate:ready\t2026-12-04T09:00:00Z\tb\tsrc/seeds.ts\tsrc/seeds.ts\nissue\t13\tTier rows\tstate:ready\t2026-12-04T09:00:00Z\tb\tsrc/tiers.ts\tsrc/tiers.ts\n' > "$po_wt/facts.tsv"
po_out=$(cd "$po_wt" && PATH="$po_wt/bin:$PATH" RUSH_ISSUES=12 PLAN_SECONDS=150 PLAN_SOFT_SECONDS=0 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no timeout 120 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$po_wt/facts.tsv" 2>/dev/null)
eq "the whole plan past its soft deadline still places every ready issue: two start, the third waits only for the limit of agents" "1 2 1 0" "$(printf '%s\n' "$po_out" | grep -c '^[0-9]*\. *dispatch 12') $(printf '%s\n' "$po_out" | grep -c '^[0-9]*\. *dispatch ') $(printf '%s\n' "$po_out" | grep -c '^defer 1 unit') $(printf '%s\n' "$po_out" | grep -c 'not looked at')"
po_out2=$(cd "$po_wt" && PATH="$po_wt/bin:$PATH" PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no timeout 120 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$po_wt/facts.tsv" 2>/dev/null)
eq "the same plan with a limit not yet reached places them too, in any sh, dash's included" "0 yes" "$(printf '%s\n' "$po_out2" | grep -c 'were not looked at') $(printf '%s\n' "$po_out2" | grep -q 'dispatch' && echo yes)"
# Not known is not no (#3876): a list of open pull requests that could not be read starts nothing and says why in the line that
# reaches the person; an issue asked for whose own notes could not be read waits for the next look, never proposed whole.
po_out3=$(cd "$po_wt" && PATH="$po_wt/bin:$PATH" PO_FAIL='pulls?state=open' PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no timeout 120 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$po_wt/facts.tsv" 2>/dev/null)
eq "the open pull requests not read: no start, and the sized line says the work in flight could not be read" "0 1" "$(printf '%s\n' "$po_out3" | grep -c '^[0-9]*\. *dispatch') $(printf '%s\n' "$po_out3" | grep -c '^sized: the notes of the work in flight could not be read, so nothing starts this time')"
po_wt2=$(mktemp -d); mkdir -p "$po_wt2/bin"; cp "$po_wt/bin/gh" "$po_wt2/bin/"; cp "$po_wt/facts.tsv" "$po_wt2/"  # a fresh folder: no read of #12 kept from the looks above
po_out4=$(cd "$po_wt2" && PATH="$po_wt2/bin:$PATH" PO_FAIL='issues/12/comments' RUSH_ISSUES=12 PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no timeout 120 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$po_wt/facts.tsv" 2>/dev/null)
eq "an issue asked for whose notes could not be read is held, the others still start" "0 1 yes" "$(printf '%s\n' "$po_out4" | grep -c '^[0-9]*\. *dispatch 12') $(printf '%s\n' "$po_out4" | grep -c '^hold 12.*could not be read this look') $(printf '%s\n' "$po_out4" | grep -q '^[0-9]*\. *dispatch 1[13]' && echo yes)"
# #3876, #6136: a look that was given 150 seconds stops reading a minute before its end and publishes what it has, saying what it
# left; a plan run by hand with no bound never does.
eq "late at 90 of 150 seconds, not before, and never with no bound" "no yes no yes" "$(PLAN_SECONDS=150 plan_late_now 89) $(PLAN_SECONDS=150 plan_late_now 90) $(PLAN_SECONDS= plan_late_now 9999) $(PLAN_SECONDS= PLAN_LATE_SECONDS=5 plan_late_now 5)"
eq "the late line says what was not read, as a note the round file carries" "note: this look ran short of time, so it stopped reading GitHub partway and did not check whether finished changes are waiting to land, a release is due, or whether landed work has gone live" "$(plan_late_note)"
eq "the plan skips those reads when late and adds that line" "2 1 1" "$(grep -c '\[ "\$plan_late" = no \]; then' "$root/scripts/drive/plan.sh") $(grep -c 'add_release "\$round" "\$(plan_late_note)"' "$root/scripts/drive/plan.sh") $(grep -c '\[ "\$plan_late" = yes \] || round=\$(add_deploy' "$root/scripts/drive/plan.sh")"
pk_f=$(mktemp); : > "$pk_f"
plan_keep_last 'not published: the plan did not finish in 150 seconds' "$pk_f"
eq "a plan stopped for time is never kept as the last finished plan (#3722)" "" "$(cat "$pk_f")"
plan_keep_last "proposal for Thursday 2026-12-03, the owner's local day:
1. dispatch 12" "$pk_f"
eq "a plan that printed its proposal is kept" "1. dispatch 12" "$(tail -n 1 "$pk_f")"
rm -f "$pk_f"
eq "a look that falls back to the last plan says how old it is" "the plan ran out of time, so the last finished plan (7 minutes old) stands in for it and owed requests are still answered." "$(plan_last_line 430)"
eq "a plan that published and only then ran long keeps the published line: the round did reach the tab" "published: the round is on the Work tab." "$(plan_published_line 'published: the round is on the Work tab.' 124 180)"
# The chain the bound has to end, as ps gives it: PID, PPID, PGID. Only the
# bound's own group counts, and the deepest generation is ended first, because
# a shell still alive when its child goes can fork a fresh one.
pb_ps='      PID    PPID    PGID     WINPID TTY         UID    STIME COMMAND
      100      50     100       1000 ?            20 00:00:01 /usr/bin/timeout
      101     100     100       1001 ?            20 00:00:01 /usr/bin/sh
      102     101     100       1002 ?            20 00:00:01 /usr/bin/sh
      103     102     100       1003 ?            20 00:00:01 /usr/bin/sh
      200       1     200       2000 ?            20 00:00:01 /usr/bin/sh'
eq "every generation of the bound's group, deepest first, and nothing from another group" "103
102
101
100" "$(plan_bound_group "$pb_ps" 100)"
eq "a group that has gone leaves nothing to end" "" "$(plan_bound_group "$pb_ps" 999)"
# What a kill of the top of the chain leaves behind: msys gives an orphan a
# parent of 1 but keeps its group, so the rest of the chain is still found.
pb_orphans='      PID    PPID    PGID     WINPID TTY         UID    STIME COMMAND
      102       1     100       1002 ?            20 00:00:01 /usr/bin/sh
      103     102     100       1003 ?            20 00:00:01 /usr/bin/sh'
eq "an orphaned chain is still read as one group, deepest first (#1794, #3541)" "103
102" "$(plan_bound_group "$pb_orphans" 100)"
# End to end: a real chain of nested reads, bounded, and nothing of it left
# working afterwards. This is the case two sessions read as the plan
# re-executing itself: ending only the shell at the top left the rest forking.
pb_dir=$(mktemp -d)
pb_marker="$pb_dir/alive"
# No number of seconds decides this test (#4072): the bound is a long one, and the test fires it itself, as timeout's own timer
# would (SIGALRM), once the chain says it is deep enough by writing the marker. A busy machine makes the test slower, never red.
# The wait ends on its own only if the chain died without writing the marker, and then the checks below fail.
( pb_n=0; while { [ ! -s "$pb_marker" ] || [ ! -s "$pb_marker.bound" ]; } && [ "$pb_n" -lt 3000 ]; do pb_n=$((pb_n + 1)); sleep 0.1; done
  [ ! -s "$pb_marker.bound" ] || kill -ALRM "$(cat "$pb_marker.bound")" 2>/dev/null ) &
pb_watch=$!
plan_bound_run 600 "$pb_dir/plan.txt" "$root/tests/fixtures/plan-bound/nest.sh" "$pb_marker"; pb_rc=$?
wait "$pb_watch" 2>/dev/null
eq "the bound is reached and reported as such" "124" "$pb_rc"
eq "the chain really did get deep enough to be working when the bound fired" "yes" "$([ -s "$pb_marker" ] && echo yes || echo no)"
eq "the look has one line for the tick to report, naming the seconds" "not published: the plan did not finish in 600 seconds, so the Work tab still shows the last round it was given." "$(plan_published_line "$(cat "$pb_dir/plan.txt" 2>/dev/null)" "$pb_rc" 600)"
pb_at=$(cat "$pb_marker" 2>/dev/null)
sleep 4
eq "no generation of the chain is left working once the bound has been reached" "$pb_at" "$(cat "$pb_marker" 2>/dev/null)"

# A plan that does not finish names the step it was in and starts nothing from requests (#3614, #3619, #3641, #3645).
pu_dir=$(mktemp -d); printf 'plan: stage pull requests read, 90s in\n' > "$pu_dir/stage"
eq "the step a plan was in is read from the file it keeps" "pull requests read, 90s in" "$(plan_bound_stage_of "$pu_dir/stage")"
eq "no stage file says no step" "" "$(plan_bound_stage_of "$pu_dir/none")"
eq "a bound line names the step the time went in" 'not published: the plan did not finish in 180 seconds (it was in the step "ready issues placed, 160s in"), so the Work tab still shows the last round it was given.' "$(plan_published_line '' 124 180 'ready issues placed, 160s in')"
eq "a plan that stopped on its own bound is unfinished" "yes" "$(plan_unfinished 'stop: plan did not finish' 0)"
eq "so is one that ran past its stage bound" "yes" "$(plan_unfinished 'stop: the plan ran past its time bound (901s, after the stage "x"); nothing is proposed from a partial read' 0)"
eq "a plan that found nothing to propose is finished" "no" "$(plan_unfinished 'stop: nothing to propose' 0)"
printf '#!/bin/sh\necho "plan: stage digest read, 40s in" > "$PLAN_STAGE_FILE"\necho "stop: plan did not finish"\n' > "$pu_dir/plan.sh"
printf '#!/bin/sh\necho "5. start next"\n' > "$pu_dir/req.sh"; printf '#!/bin/sh\nexit 0\n' > "$pu_dir/none.sh"; mkdir -p "$pu_dir/bin"; printf '#!/bin/sh\nexit 1\n' > "$pu_dir/bin/gh"; chmod +x "$pu_dir/bin/gh"
pu_run() { (cd "$pu_dir" && WAKE_FIX_OWED="$pu_dir/none.sh" WAKE_FIX_MAIN_OWED="$pu_dir/none.sh" WAKE_FIX_SIDE="$pu_dir/none.sh" WAKE_CLAIM_STALE="$pu_dir/none.sh" WAKE_SPEND="$pu_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$pu_dir/plan.sh" WAKE_APPROVAL="$pu_dir/none.sh" WAKE_REQUESTS="$pu_dir/req.sh" PATH="$pu_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>&1 | grep -E '^(nothing|start):'); }
eq "an unfinished plan with requests owed starts no request and says it ran out of time" "nothing: nothing approved; this look ran out of time before its plan finished" "$(pu_run)"
printf '#!/bin/sh\necho "1. dispatch 7"\n' > "$pu_dir/appr.sh"
pu_run_approved() { (cd "$pu_dir" && WAKE_FIX_OWED="$pu_dir/none.sh" WAKE_FIX_MAIN_OWED="$pu_dir/none.sh" WAKE_FIX_SIDE="$pu_dir/none.sh" WAKE_CLAIM_STALE="$pu_dir/none.sh" WAKE_SPEND="$pu_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$pu_dir/plan.sh" WAKE_APPROVAL="$pu_dir/appr.sh" WAKE_REQUESTS="$pu_dir/none.sh" PATH="$pu_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>&1 | grep -E '^(nothing|start|ran out of time):'); }
eq "an unfinished plan still starts a goal an earlier look proposed and the builder approved (#5105)" 'ran out of time: the plan did not finish (it was in the step "digest read, 40s in"), so this look starts only what an earlier look already proposed; the next look plans again
start: 1 goal' "$(pu_run_approved)"
# A whole-board hold read is skipped once the plan reaches its soft deadline, and the look then counts as partial (#5231).
pb_slow_read() { sleep 2; echo read; }
eq "a hold read inside the soft deadline runs" "read" "$(PLAN_SECONDS=200 PLAN_T0=$(date +%s) SECONDS=10 plan_hold_read pb_slow_read)"
eq "a slow stand-in past the soft deadline is not started, and the look is late" "|yes" "$(PLAN_SECONDS=200 PLAN_T0=$(( $(date +%s) - 150 )) SECONDS=150 plan_hold_read pb_slow_read)|$(PLAN_SECONDS=200 PLAN_T0=$(( $(date +%s) - 150 )) SECONDS=150 plan_is_late_by_soft)"
eq "with no bound a hold read always runs" "read" "$(PLAN_SECONDS= plan_hold_read pb_slow_read)"
# #6136: a slow look keeps room to publish the round it planned, and a look that could not publish one says so.
eq "the reads stop up to twenty seconds earlier for the publish on a long bound, and no earlier on a short one" "90 60 70 20 |" "$(PLAN_SECONDS=150 plan_late_at) $(PLAN_SECONDS=100 plan_late_at) $(PLAN_SECONDS=120 plan_late_at | awk '{ print $1 + 10 }') $(PLAN_SECONDS=60 plan_late_at) $(PLAN_SECONDS=40 plan_late_at)|"
eq "the grace is what the look allows past the plan's bound less five, never under none" "25 0 0" "$(plan_publish_grace 180 150) $(plan_publish_grace 152 150) $(plan_publish_grace 2 2)"
pn_plan="proposal for Friday 2026-12-25, the owner's local day:
1. dispatch 12
not published: the publish did not finish in the 1 seconds the look had left, so this round was not published"
eq "a round made and not published, with none standing, is said so in the closing reason" "the plan was made but not published (the publish did not finish in the 1 seconds the look had left, so this round was not published), and no earlier round stands, so nothing starts" "$(plan_unpublished_why "$pn_plan" "no proposal on issue 9 yet")"
eq "a published round, a plan never made, and a look stopped for another reason keep their own words" "no proposal on issue 9 yet|no proposal on issue 9 yet|nothing approved" "$(plan_unpublished_why "$(printf '%s\n' "$pn_plan" | sed 's/^not published:.*/published: the round is on the Work tab/')" "no proposal on issue 9 yet")|$(plan_unpublished_why 'not published: the plan did not finish in 180 seconds' "no proposal on issue 9 yet")|$(plan_unpublished_why "$pn_plan" "nothing approved")"
printf '#!/bin/sh\necho "proposal for Friday:"\necho "1. dispatch 7"\necho "not published: the board said no"\n' > "$pu_dir/plan.sh"
printf '#!/bin/sh\necho "nothing: no proposal on issue 9 yet"\n' > "$pu_dir/appr.sh"
eq "the whole look closes on that line" "nothing: the plan was made but not published (the board said no), and no earlier round stands, so nothing starts" "$(pu_run_approved)"

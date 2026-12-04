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
eq "a plan's soft deadline is half of the bound its look gave it (#3714)" "75" "$(PLAN_SECONDS=150 plan_soft_deadline)"
eq "a plan run with no bound has no soft deadline" "" "$(env -u PLAN_SECONDS -u PLAN_SOFT_SECONDS sh -c '. "$1"; plan_soft_deadline' x "$root/scripts/drive/plan-bound-lib.sh")"
eq "PLAN_SOFT_SECONDS sets the soft deadline itself" "40" "$(PLAN_SECONDS=150 PLAN_SOFT_SECONDS=40 plan_soft_deadline)"
eq "before the deadline the plan is not short of time" "no" "$(plan_time_short 74 75)"
eq "at the deadline it is" "yes" "$(plan_time_short 75 75)"
eq "with no deadline it never is" "no" "$(plan_time_short 9999 '')"
eq "a plan that planned everything says nothing about what it left" "" "$(plan_cut_line 0)"
eq "a plan that left issues says how many wait for the next look" "left for the next look: 5 ready issues were not planned this look because it ran short of time; the rest of the round is published as it stands." "$(plan_cut_line 5)"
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
plan_bound_run 6 "$pb_dir/plan.txt" "$root/tests/fixtures/plan-bound/nest.sh" "$pb_marker"; pb_rc=$?
eq "the bound is reached and reported as such" "124" "$pb_rc"
eq "the chain really did get deep enough to be working when the bound fired" "yes" "$([ -s "$pb_marker" ] && echo yes || echo no)"
eq "the look has one line for the tick to report, naming the seconds" "not published: the plan did not finish in 6 seconds, so the Work tab still shows the last round it was given." "$(plan_published_line "$(cat "$pb_dir/plan.txt" 2>/dev/null)" "$pb_rc" 6)"
pb_at=$(cat "$pb_marker" 2>/dev/null)
sleep 4
eq "no generation of the chain is left working once the bound has been reached" "$pb_at" "$(cat "$pb_marker" 2>/dev/null)"


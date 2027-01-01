section 'the drive reads every open pull request from its own facts (drive)'
. "$root/hooks/scripts/board-checks-lib.sh"
. "$root/scripts/drive/plan-green-lib.sh"
. "$root/scripts/drive/stale-lib.sh"
gp_t=$(printf '\t')
# A green pull request's age comes from its head commit's own check runs, so a window of recent runs that lacks them changes nothing.
eq "the age is the whole minutes since the newest finished check run" "20" "$(head_green_minutes "$(printf 'completed\t1000\ncompleted\t1300\nin_progress\t2000\n')" 2500)"
eq "no finished check run: the age is not read, never 0" "" "$(head_green_minutes "$(printf 'in_progress\t\n')" 2500)"
eq "an empty read is no age" "" "$(head_green_minutes '' 2500)"
gp_round=$(printf 'merge-batch 41 42 45\nstop: proposal ready for approval\n')
eq "green pull requests whose runs are not among the latest runs still get the drain" "drain 41 42 45${gp_t}(green, for how long is not known; one drain lands them)" "$(landing_goals "$gp_round" "$(printf '41\t?\n42\t?\n45\t?\n')" 15 | grep '^drain')"
eq "one known age beside unknown ones: the drain still stands" "1" "$(landing_goals "$gp_round" "$(printf '41\t3\n42\t?\n45\t4\n')" 15 | grep -c '^drain')"
eq "a queue that just finished still holds an unknown age back" "landing 41 42 45: green; the queue lands them, and a drain is proposed if they sit 15 minutes" "$(landing_goals "$gp_round" "$(printf '41\t?\n42\t?\n45\t?\n')" 15 '' '' '' 2 | grep '^landing')"
eq "plan.sh reads each age from the head commit and never from a window of runs" "1 0" "$(grep -c 'green_ages "' "$root/scripts/drive/plan.sh") $(grep -c 'actions/runs?per_page=50' "$root/scripts/drive/plan.sh")"
# A rollup that reads pending after every check ended and one failed or was cancelled is red.
eq "all finished with a failure and a cancelled part: red" "yes" "$(settled_red "$(printf 'completed\tfailure\ncompleted\tcancelled\ncompleted\tsuccess\n')")"
eq "one still running: not settled" "no" "$(settled_red "$(printf 'completed\tfailure\nin_progress\t\n')")"
eq "all passed: not red" "no" "$(settled_red "$(printf 'completed\tsuccess\ncompleted\tskipped\n')")"
# A stopped run (jobs cancelled, no job failed) is never red (#3946); a failed part among the cancelled is, naming it.
eq "every job cancelled: stopped, not red" "no" "$(settled_red "$(printf 'completed\tcancelled\tchecks\ncompleted\tcancelled\ttests\n')")"
eq "a summary job failed beside a stopped job: only the stop reported" "no" "$(settled_red "$(printf 'completed\tfailure\tchecks passed\ncompleted\tcancelled\ttests\n')")"
eq "one part failed and the rest cancelled: red" "yes" "$(settled_red "$(printf 'completed\tfailure\ttests\ncompleted\tcancelled\tapp\ncompleted\tfailure\tchecks passed\n')")"
eq "a summary alone failed with nothing stopped: red" "yes" "$(settled_red "$(printf 'completed\tfailure\tchecks passed\ncompleted\tsuccess\ttests\n')")"
eq "fix-owed.sh skips a paused change" "1" "$(grep -c 'paused on purpose' "$root/scripts/drive/fix-owed.sh")"
# Every open pull request has exactly one line.
gp_snap=$(printf 'pr\t60\tWatering page\tpending\tmergeable\tapp\t0\tno\tno\tno\tnone\npr\t61\tSeed list\tgreen\tmergeable\tapp\t0\tyes\tno\tno\tnone\npr\t62\tBed map\tred\tmergeable\tapp\t0\tno\tno\tno\tnone\n')
gp_out=$(say_every_pr "$(propose_round "$gp_snap" 2 4 2)" "$gp_snap")
eq "a pull request whose checks are running gets a busy line" "busy 60${gp_t}Watering page${gp_t}its checks are still running" "$(printf '%s\n' "$gp_out" | grep '^busy 60')"
eq "a held one gets a hold line" "hold 61${gp_t}Seed list${gp_t}Its pull request is held for your read; nothing is sent to it" "$(printf '%s\n' "$gp_out" | grep '^hold 61')"
eq "a red one still gets its fix-pr, and exactly one line each" "1 1 1" "$(printf '%s\n' "$gp_out" | grep -c ' 60') $(printf '%s\n' "$gp_out" | grep -c ' 61') $(printf '%s\n' "$gp_out" | grep -c '^fix-pr 62')"
eq "a pull request already named is not said twice" "1" "$(say_every_pr "$(printf 'busy 60\tWatering page\tpushed\nstop: work is in flight\n')" "$gp_snap" | grep -c ' 60')"
eq "the extra lines come before the stop line" "stop: proposal ready for approval" "$(printf '%s\n' "$gp_out" | tail -n 1)"
eq "plan.sh says every pull request, and reads a settled red from the head commit" "1 1" "$(grep -c 'say_every_pr "' "$root/scripts/drive/plan.sh") $(grep -c 'checks_say "\$phj_lines"' "$root/scripts/drive/pr-read-lib.sh")"
# The board calls a change red when its jobs were only cancelled (#3876): its head commit's jobs are read once, and a red with
# nothing failed is waiting, never red; a pending rollup whose jobs all ended with one failed is red; queued jobs still run.
eq "the head commit's jobs in three words: cancelled only, one failed, queued, none" "no no waiting|yes no failed|no yes waiting|no no none" "$(checks_say "$(printf 'completed\tcancelled\ncompleted\tskipped\n')")|$(checks_say "$(printf 'completed\tcancelled\ncompleted\tfailure\n')")|$(checks_say "$(printf 'queued\t\nwaiting\t\n')")|$(checks_say '')"
. "$root/scripts/drive/round-lib.sh"; . "$root/scripts/drive/open-change-lib.sh"; . "$root/scripts/drive/pr-read-lib.sh"
pj_list=$(printf '70\tbeds\tabc\t\t\t5\t\n71\tseeds\tdef\tqueue:hold\t\t6\t\n' | tr '\t' '\037')
eq "each open pull request's row carries the service's state for its head and the board's checks word" "70|beds|abc|||5||clean|red|||/71|seeds|def|queue:hold||6|||green|||" "$(pr_rows_joined "$pj_list" "$(printf 'pull\t70\tabc\tclean\npull\t71\told\tdirty\n')" "$(printf 'pr\t70\tBeds\tred\tmergeable\tapp\npr\t71\tSeeds\tgreen\tmergeable\tapp\n')" | tr '\037\n' '|/' | sed 's,/$,,')"
# The reading itself, with a gh that answers from recorded job lists: the board says red for both, the queue cancelled 80's jobs
# to give a batch the machines, and 81 really failed. Only 81 is read red; 80 is waiting.
pj_dir=$(mktemp -d); mkdir -p "$pj_dir/bin"
cat > "$pj_dir/bin/gh" <<'PJGH'
#!/bin/sh
printf '%s\n' "$*" | cut -c1-100 >> "$PJ_CALLS"
case "$*" in
  *graphql*) [ -n "${PJ_ONE_READ:-}" ] || exit 1
    cat "$PJ_GQL" ;;
  *commits/sha80/check-runs*) printf 'completed\tcancelled\ncompleted\tcancelled\ncompleted\tskipped\n' ;;
  *commits/sha81/check-runs*) printf 'completed\tcancelled\ncompleted\tfailure\n' ;;
  *commits/sha82/check-runs*) printf 'completed\tsuccess\tchecks\ncompleted\tskipped\tweb\ncompleted\tsuccess\tCI passed\n' ;;
  *commits/sha83/check-runs*) printf 'completed\tfailure\tchecks\ncompleted\tfailure\tCI passed\n' ;;
  *commits/sha84/check-runs*) printf 'completed\tcancelled\tchecks\t91\ncompleted\tfailure\tCI passed\t91\n' ;;
  *pulls/8[0-4]*) n="$*"; n=${n#*pulls/}; n=${n%% *}; printf 'clean\tsha%s\n' "$n" ;;
  *"pulls?state=open"*) printf '80\037beds\037sha80\037\037\0375\037\n81\037seeds\037sha81\037\037\0376\037\n'
    [ -z "${PJ_MORE:-}" ] || printf '82\037tiers\037sha82\037\037\0377\037\n83\037frost\037sha83\037queue:paused\037\0378\037\n84\037hub\037sha84\037\037\0379\037\n' ;;
  *) exit 1 ;;
esac
PJGH
chmod +x "$pj_dir/bin/gh"
printf 'PR\t80\tsha80\tclean\t1700000000\nCK\03780\037sha80\037completed\037cancelled\037checks\037\nCK\03780\037sha80\037completed\037skipped\037web\037\nPR\t81\tsha81\tclean\t1700000000\nCK\03781\037sha81\037completed\037cancelled\037shell\037\nCK\03781\037sha81\037completed\037failure\037checks\037\n' > "$pj_dir/gql"
pj_run() { : > "$pj_dir/calls"; (cd "$pj_dir" && PJ_GQL="$pj_dir/gql" PJ_CALLS="$pj_dir/calls" PATH="$pj_dir/bin:$PATH" SIPNSHIP_HOME="$pj_dir/home" sh -c '
  root=$1; here=$root/scripts/drive; . "$root/hooks/scripts/lib.sh"; . "$root/hooks/scripts/board-checks-lib.sh"
  for f in drive-lib round-lib round-words-lib plan-read-lib plan-green-lib look-cache-lib claim-lib held-running-lib open-change-lib pr-read-lib; do . "$here/$f.sh"; done
  service_plan_reads() { :; }; main_finished_checks() { :; }
  tab=$(printf "\t"); us=$(printf "\037")
  snapshot=$(printf "pr\t80\tBeds\tred\tmergeable\tapp\npr\t81\tSeeds\tred\tmergeable\tapp\n${PJ_MORE:+pr\t82\tTiers\tred\tmergeable\tapp\npr\t83\tFrost\tred\tmergeable\tapp\npr\t84\tHub\tred\tmergeable\tapp\n}")
  read_open_pull_requests >/dev/null 2>&1; printf "%s\n" "$snapshot" | cut -f"${PJ_COLS:-2,4}" | tr "\t\n" ":," ' sh "$root"); }
eq "the board's red with only cancelled jobs is read as waiting; a real failure stays red" "80:pending,81:red," "$(pj_run)"
# #3876: every open pull request's merge state, head and jobs come from one read; only when that read fails is each asked alone.
eq "with the one read: the same answer, and no pull request asked alone for its state or its jobs" "80:pending,81:red,|0" "$(PJ_ONE_READ=1 pj_run)|$(grep -cE 'pulls/8|check-runs' "$pj_dir/calls")"
eq "with the one read failing: each asked alone, to the same answer" "80:pending,81:red,|4" "$(pj_run)|$(grep -cE 'pulls/8|check-runs' "$pj_dir/calls")"
# A red the board gives when every job passed comes from outside the jobs (a preview deploy's commit status): it stays red. A red
# change paused on purpose is waiting on that, never owed a fix.
eq "every job passed and the board says red: red; paused and failed: red but paused; a job list that could not be read: unread, never red" "82:red:no,83:red:paused,84:unread:no," "$(PJ_MORE=1 PJ_COLS=2,4,10 pj_run | tr ',' '\n' | grep '^8[234]:' | tr '\n' ',')"
eq "the round says so of an unread change in plain words" "busy 84${gp_t}Hub${gp_t}its checks could not be read this look; they are read again at the next" "$(say_every_pr 'stop: x' "$(printf 'pr\t84\tHub\tunread\tmergeable\tapp\t0\tno\tno\tno\tnone\n')" | grep '^busy 84')"
eq "the round says a paused red change waits on purpose, and sends nobody" "1 0" "$(propose_round "$(printf 'pr\t83\tFrost\tred\tmergeable\tapp\t1\tno\tno\tpaused\tnone\n')" 2 4 2 | grep -c '^busy 83.*paused on purpose') $(propose_round "$(printf 'pr\t83\tFrost\tred\tmergeable\tapp\t1\tno\tno\tpaused\tnone\n')" 2 4 2 | grep -c '^fix-pr 83')"
eq "checks_say tells passed from stopped; every job skipped keeps a red that comes from outside the jobs" "no no passed|no no waiting|no no passed" "$(checks_say "$(printf 'completed\tsuccess\tchecks\ncompleted\tskipped\tweb\n')")|$(checks_say "$(printf 'completed\tcancelled\tchecks\ncompleted\tfailure\tCI passed\n')")|$(checks_say "$(printf 'completed\tskipped\tweb\n')")"
# An issue of a running unit is not stale while its unit is at work.
gs_now=1793926800
gs_old=$(date -u -d "@$(( gs_now - 18000 ))" +%Y-%m-%dT%H:%M:%SZ)
gs_facts=$(printf 'issue\t1\tOne\tstate:in-progress\t%s\tb\nissue\t2\tTwo\tstate:in-progress\t%s\tb\nissue\t3\tThree\tstate:in-progress\t%s\tb\n' "$gs_old" "$gs_old" "$gs_old")
gs_units=$(printf '\t1 2 3\n')
eq "a bundle of three whose branch is named for the first and had a commit 20 minutes ago: none is stale" "0" "$(stale_lines "$gs_facts" '' "$(printf '%s\tissue-1-r48\n' "$(( gs_now - 1200 ))")" "$gs_now" 2 "$gs_units" | grep -c '^stale')"
eq "the same branch with no started round is the old reading: only the first is kept" "2 3" "$(stale_lines "$gs_facts" '' "$(printf '%s\tissue-1-r48\n' "$(( gs_now - 1200 ))")" "$gs_now" 2 '' | cut -f2 | tr '\n' ' ' | sed 's/ $//')"
eq "a bundle quiet for two hours with no pull request goes back to Ready whole" "1 2 3" "$(stale_lines "$gs_facts" '' '' "$gs_now" 2 "$gs_units" | cut -f2 | tr '\n' ' ' | sed 's/ $//')"
eq "a comment on one issue of the unit counts for all of them" "0" "$(stale_lines "$(printf 'issue\t1\tOne\tstate:in-progress\t%s\tb\nissue\t2\tTwo\tstate:in-progress\t%s\tb\n' "$gs_old" "$(date -u -d "@$(( gs_now - 600 ))" +%Y-%m-%dT%H:%M:%SZ)")" '' '' "$gs_now" 2 "$(printf '\t1 2\n')" | grep -c '^stale')"
# An open pull request that names the issue as a part, or is its unit's own, is the work in hand.
eq "a pull request that only says Part of no longer keeps it from going stale" "1" "$(stale_lines "$gs_facts" "$(printf '70\tno\t\t1\n')" '' "$gs_now" 2 | grep -c '	1	')"
eq "the unit's own pull request, named by the started round, keeps all its issues" "0" "$(stale_lines "$gs_facts" "$(printf '71\tno\t9\n')" '' "$gs_now" 2 "$(printf '71\t1 2 3\n')" | grep -c '^stale')"
eq "an issue of a unit whose pull request has merged goes back to Ready at once, though a closing note touched it a minute ago" "stale: #1 \"One\" was In progress, but its unit's pull request has merged or closed and did not name it, so nobody is on it; it is back to Ready." "$(stale_say "$(stale_lines "$(printf 'issue\t1\tOne\tstate:in-progress\t%s\tb\n' "$(date -u -d "@$(( gs_now - 60 ))" +%Y-%m-%dT%H:%M:%SZ)")" '' '' "$gs_now" 2 "$(printf '71\t1 2\n')" "$(( gs_now - 600 ))")" 2)"
eq "a unit pull request that is no longer open does not" "3" "$(stale_lines "$gs_facts" "$(printf '72\tno\t9\n')" '' "$gs_now" 2 "$(printf '71\t1 2 3\n')" | grep -c '^stale')"
eq "plan.sh hands the started round's units to the stale reading, the unit filter and the builder's-own filter" "7" "$(grep -c 'started_units "$drive_comments")' "$root/scripts/drive/plan.sh")"
# A running unit gets no ask about a held pull request that only mentions its issues; one held pull request gets one ask.
eq "a held pull request that only mentions the issue does not move it to waiting" "0" "$(stale_lines "$gs_facts" "$(printf '80\tyes\t\t1 2 3\n')" '' "$gs_now" 2 '' | grep -c 'waiting')"
eq "a held pull request that closes two issues asks once, on the first" "1" "$(stale_lines "$(printf 'issue\t1\tOne\tstate:in-progress\t%s\tb\nissue\t2\tTwo\tstate:in-progress\t%s\tb\n' "$gs_old" "$gs_old")" "$(printf '80\tyes\t1,2\n')" '' "$gs_now" 2 '' | grep -c 'waiting')"
eq "a unit started ten minutes ago is running, however old its issues' last touch" "0" "$(stale_lines "$gs_facts" '' '' "$gs_now" 2 "$gs_units" "$(( gs_now - 600 ))" | grep -c '^stale')"
eq "the same unit started three hours ago, nothing touched, goes back to Ready" "3" "$(stale_lines "$gs_facts" '' '' "$gs_now" 2 "$gs_units" "$(( gs_now - 10800 ))" | grep -c '^stale')"
eq "a held pull request that closes an issue of a unit started ten minutes ago asks nothing" "0" "$(stale_lines "$gs_facts" "$(printf '81\tyes\t1\n')" '' "$gs_now" 2 "$gs_units" "$(( gs_now - 600 ))" | grep -c 'waiting')"
# An issue a unit's merged change left out (#1789): the unit's other issues are back in Ready, no pull request is open, so nobody is on it, whatever touched it last.
gs_fresh=$(date -u -d "@$(( gs_now - 60 ))" +%Y-%m-%dT%H:%M:%SZ)
gs_left=$(printf 'issue\t1\tOne\tstate:ready\t%s\tb\nissue\t2\tTwo\tstate:ready\t%s\tb\nissue\t3\tThree\tstate:in-progress\t%s\tb\n' "$gs_fresh" "$gs_fresh" "$gs_fresh")
eq "the issue a unit's merged change left out is stale at once, though touched a minute ago" "stale: #3 \"Three\" was In progress, but its unit's pull request has merged or closed and did not name it, so nobody is on it; it is back to Ready." "$(stale_say "$(stale_lines "$gs_left" '' '' "$gs_now" 2 "$gs_units" "$(( gs_now - 1500 ))")" 2)"
eq "the same unit with no pull request recorded and no sibling gone is still running" "0" "$(stale_lines "$gs_facts" '' '' "$gs_now" 2 "$gs_units" "$(( gs_now - 1500 ))" | grep -c '^stale')"
eq "a unit started five minutes ago with siblings still Ready is not stale: the start may not have finished" "0" "$(stale_lines "$gs_left" '' '' "$gs_now" 2 "$gs_units" "$(( gs_now - 300 ))" | grep -c '^stale')"
eq "an open pull request naming it keeps it, whatever its siblings did" "0" "$(stale_lines "$gs_left" "$(printf '90\tno\t1,2\t3\n')" '' "$gs_now" 2 "$gs_units" "$(( gs_now - 1500 ))" | grep -c '^stale')"
eq "the started round's time is read from its comment" "1793751000" "$(started_at "$(printf '2026-11-04T00:10:00Z\tbot\tsipnship-proposal {"status":"started","units":[]}\n')")"
eq "no started round has no time" "" "$(started_at "$(printf '2026-11-04T00:10:00Z\tbot\tProposal\n')")"
# An ask already answered is not an open question.
eq "an answer after the ask means it is answered" "yes" "$(ask_answered '- q - a -')"
eq "a new ask after the answer is open again" "no" "$(ask_answered 'q a q')"
eq "an ask with no answer is open" "no" "$(ask_answered '- q -')"
eq "no ask and no answer is not answered" "no" "$(ask_answered '- -')"
. "$root/scripts/drive/comment-lib.sh"
eq "a setup step asking for a Checks permission is named, since a fine-grained token has none" "Checks" "$(unoffered_permission "$(printf 'Instructions: Give the drive its token.\n1. Open the token.\n2. Add Checks: Read.\n3. Save.')")"
eq "a step naming the Checks permission in words is named too" "Checks" "$(unoffered_permission "$(printf 'Instructions:\n1. Add the "Checks" permission with read access.')")"
eq "a step naming only permissions GitHub offers passes" "" "$(unoffered_permission "$(printf 'Instructions:\n1. Add Actions: Read.\n2. Add Administration: Read.')")"
eq "a comment that is not a setup step is left alone, whatever it says" "" "$(unoffered_permission "$(printf 'The drive reads check runs. Checks: Read is not needed.')")"
cm_ck=$(mktemp)
printf 'Instructions: Update the token.\n1. Add Checks: Read.\n' > "$cm_ck"
eq "the drive's comment script refuses to post such a step, in the builder's words" "yes" "$(comment_refusal "$cm_ck" | grep -q 'does not offer on a fine-grained token' && echo yes)"
# Instructions say why first and never leave a command without words (Maya's rooftop-garden app).
cm_ip=$(mktemp -d); mkdir -p "$cm_ip/scripts/ci"; cp "$root/templates/scripts/ci/ask-lib.sh" "$cm_ip/scripts/ci/"
eq "Instructions with no opening sentence are refused, with the reason in plain words" "yes" "$(cd "$cm_ip" && comment_refusal "$fx/ask-plain/instructions-no-reason.md" | grep -q 'no plain sentence saying what this turns on' && echo yes)"
eq "Instructions that hold only a name in code, with no words of their own, are refused" "yes" "$(cd "$cm_ip" && comment_refusal "$fx/ask-plain/instructions-bare-command.md" | grep -q 'command with no words of its own' && echo yes)"
eq "Instructions with an opening sentence and a worded command are posted" "" "$(cd "$cm_ip" && comment_refusal "$fx/ask/instructions.md")"
eq "an ask that hands the builder a command is refused when posted, with what to do instead" "yes yes" "$(cd "$cm_ip" && comment_refusal "$fx/ask-plain/instructions-command-block.md" | grep -q "Look for what you can already run" && echo yes) $(cd "$cm_ip" && comment_refusal "$fx/ask-plain/instructions-page-only.md" | grep -q . || echo yes)"
# An ask with choices is read by the deployed service as a builder who is not yet technical would, before it is
# posted (#1752); an Instructions comment keeps its own rule above and is never sent to the service.
cm_pl=$(mktemp -d); mkdir -p "$cm_pl/bin"
cat > "$cm_pl/bin/curl" <<'FAKECURL'
#!/bin/sh
cat > /dev/null
printf '%s\n' "$*" >> "$CM_PL_LOG"
printf '%s' "$CM_PL_REPLY"
FAKECURL
chmod +x "$cm_pl/bin/curl"
cm_pl_run() {
  : > "$cm_pl/log"; CM_PL_LOG="$cm_pl/log"
  ( mkdir -p "$cm_pl/repo/scripts/ci" && cp "$root/templates/scripts/ci/ask-lib.sh" "$cm_pl/repo/scripts/ci/" && : > "$cm_pl/repo/scripts/ci/service-auth.sh" && cd "$cm_pl/repo" || exit 1
    PATH="$cm_pl/bin:$PATH"
    QUEUE_SERVICE_AUTH_LOADED=1
    service_sign_in() { if [ "$CM_PL_SIGNED_IN" = yes ]; then sv_token=t; sv_id=77; return 0; fi; return 1; }
    git() { if [ "$*" = "remote get-url origin" ]; then echo "https://github.com/maya/rooftop.git"; else command git "$@"; fi; }
    export CM_PL_LOG CM_PL_REPLY
    . "$root/scripts/drive/comment-lib.sh"
    comment_refusal "$cm_pl/body.md"
  )
}
cp "$fx/ask/one-recommended.md" "$cm_pl/body.md"
eq "not signed in to the service: nothing is refused, the drive posts as it always did" "" "$(CM_PL_SIGNED_IN=no cm_pl_run)"
eq "not signed in: no call reached the service at all" "0" "$(CM_PL_SIGNED_IN=no cm_pl_run >/dev/null; wc -l < "$cm_pl/log" | tr -d ' ')"
eq "signed in and the model says it reads plainly: nothing is refused" "" "$(CM_PL_SIGNED_IN=yes CM_PL_REPLY='{"passes":true}' cm_pl_run)"
eq "signed in and the model returns it: refused, in the model's own words" "yes" "$(CM_PL_SIGNED_IN=yes CM_PL_REPLY='{"passes":false,"unclear":["Beds-red is the agents own word, not Mayas"]}' cm_pl_run | grep -q 'Beds-red is the agents own word' && echo yes)"
cp "$fx/ask/instructions.md" "$cm_pl/body.md"
eq "an Instructions comment is never sent to the service, whatever it would have said" "0" "$(CM_PL_SIGNED_IN=yes CM_PL_REPLY='{"passes":false,"unclear":["should never be seen"]}' cm_pl_run >/dev/null; wc -l < "$cm_pl/log" | tr -d ' ')"
eq "a long command in its own block is still a command the builder would type" "command" "$(printf 'Instructions: Start the hub\n\nThis starts the soil sensors so the frost alert can warn you tonight.\n\n1. Run this in a terminal in your project folder, which connects every bed to the hub:\n\n```\nnpx sensor-hub install --bed herbs --network rooftop --alert frost --notify phone --retries 5 --quiet\n```\n\n2. To tell it worked, open the herb bed page and look for Connected.\n' | ask_check)"
eq "a back-to-Ready note after the ask means no question is open" "yes" "$(ask_answered '- q r')"
eq "an ask after a back-to-Ready note is open again" "no" "$(ask_answered 'q r q')"
eq "plan reads the back-to-Ready note in the answered reading" "1" "$(grep -c 'Bb\]ack to Ready' "$root/scripts/drive/ask-gate-lib.sh")"
eq "an answered issue's mark-waiting line is dropped, the others stay" "mark-waiting 8	Pick the planter" "$(drop_waiting_goals "$(printf 'mark-waiting 7\tWatering plan (a question to the owner is open)\nmark-waiting 8\tPick the planter\n')" "7" | sed 's/ (a question.*//')"
eq "a unit's issues are listed one a line" "1 2 3" "$(unit_issues "$gs_units" | tr '\n' ' ' | sed 's/ $//')"
eq "a unit's issue gets no mark-waiting" "" "$(drop_waiting_goals "$(printf 'mark-waiting 2\tTwo (a question to the owner is open)\n')" "$(unit_issues "$gs_units")" | sed '/^$/d')"
eq "a held pull request whose question was answered is said, and the drive leaves the hold" "held: #80 is held for the builder, and the question on #7 has been answered. An answer that lets it land lifts the hold by itself; this one did not, so it stays held until the builder lets it land. The drive does not change the hold." "$(held_answered_say 80 7)"
eq "a Left: note that asks nothing is a closing note" "yes" "$(closing_note "$(printf 'Pull request #5 builds the tip.\n\nLeft: the planter sizes. Not changed, because it alters the garden layout.')")"
eq "a note that also asks a question is a question" "no" "$(closing_note "$(printf 'Left: the planter sizes.\n\nShould the sizes follow the bed?')")"
eq "a Left: note followed by numbered choices is an ask" "no" "$(closing_note "$(printf 'Left: one thing.\n1. Yes. Recommended.\n2. No.')")"
eq "a comment with no Left: line is no closing note" "no" "$(closing_note 'Pull request #5 landed.')"
eq "plan.sh reads closing notes before the ask gate" "1" "$(grep -c 'closing_notes_for "\$extra"' "$root/scripts/drive/plan.sh")"
eq "plan.sh drops answered and unit-owned questions before the ask gate" "1 1 1" "$(grep -c 'answered_for "\$extra"' "$root/scripts/drive/plan.sh") $(grep -c 'unit_issues "\$(started_units' "$root/scripts/drive/plan.sh") $(grep -c 'held_answered_lines "\$pull_links"' "$root/scripts/drive/plan.sh")"
# What the drive reads of a thread, one letter a comment on as many lines as there are comments (#1798).
eq "an issue whose ask has an answer after it, read a letter a line, is answered" "7" "$(gh() { printf -- '-\nq\na\n-\n'; }; answered_for "$(printf 'mark-waiting 7\tWatering plan (a question to the owner is open)\n')")"
eq "an issue whose ask has a note returning it to Ready after it is answered" "7" "$(gh() { printf 'q\nr\n'; }; answered_for "$(printf 'mark-waiting 7\tWatering plan (a question to the owner is open)\n')")"
eq "an ask with nothing after it is not answered" "" "$(gh() { printf -- '-\nq\n-\n'; }; answered_for "$(printf 'mark-waiting 7\tWatering plan (a question to the owner is open)\n')")"
eq "a new ask after the answer is open again" "" "$(gh() { printf 'q\na\nq\n'; }; answered_for "$(printf 'mark-waiting 7\tWatering plan (a question to the owner is open)\n')")"
eq "the answered reading takes every page of a long thread" "1" "$(grep -c 'gh api --paginate .*issues/\$an_n/comments' "$root/scripts/drive/ask-gate-lib.sh")"
eq "a note that says the earlier asks were left by mistake, or returns the issue to Ready, ends them" "yes" "$(grep -q 'Rr]eturned to Ready|left by mistake' "$root/scripts/drive/ask-gate-lib.sh" && echo yes)"
eq "a pull request held for the builder's read closes issues that carry no open question" "12
14" "$(held_closing_issues "$(printf '80\tyes\t12,14\n81\tno\t15\n82\tyes\t\n')")"
eq "plan.sh drops what a held pull request closes before the ask gate" "1" "$(grep -c 'held_closing_issues "\$pull_links"' "$root/scripts/drive/plan.sh")"
eq "the skill says an answer's hold is the service's and a held line stays the builder's" "1" "$(grep -c 'you never do' "$root/skills/project-drive/SKILL.md")"

# A cancelled job with a step that failed reads red in the brief's own reading (#3970), from the recorded job lists the
# service's reading is proved with; a run whose jobs were all stopped still reads as no red. The fake gh answers as gh's
# own filter would: the run's cancelled jobs that have a failed step, "RUN<TAB>NAME".
rr_fix="$root/../packages/core/test/fixtures/run-reading"
gh() { FIX="$rr_fix/$RR_CASE.json" node -e 'for (const j of JSON.parse(require("fs").readFileSync(process.env.FIX, "utf8")).jobs) if (j.conclusion === "cancelled" && (j.steps || []).some((s) => s.conclusion === "failure")) console.log("71\t" + j.name)'; }
rr_lines=$(printf 'completed\tsuccess\tlint\t71\ncompleted\tcancelled\ttests (compost)\t71\ncompleted\tcancelled\tCI passed\t71\n')
RR_CASE=cancelled-after-a-failed-step; eq "a cancelled job with a failed step: the brief counts the change red" "FAILURE" "$(rollup_of "$rr_lines")"
RR_CASE=every-job-stopped; eq "every job stopped, none with a failed step: not red" "PENDING" "$(rollup_of "$rr_lines")"
eq "a commit with no cancelled job pays for no extra read" "SUCCESS|FAILURE" "$(gh() { echo read >&2; exit 1; }; rollup_of "$(printf 'completed\tsuccess\tlint\t71\n')")|$(rollup_of "$(printf 'completed\tfailure\ttests\t71\ncompleted\tcancelled\tapp\t71\n')")"
gh() { exit 1; }
eq "a job list that cannot be read is never red on a guess" "PENDING" "$(rollup_of "$rr_lines")"
unset -f gh
# The drive's look reads the same recorded lists: the failed step's job named, the all-stopped run owed nothing.
gh() { FIX="$rr_fix/$RR_CASE.json" node -e 'for (const j of JSON.parse(require("fs").readFileSync(process.env.FIX, "utf8")).jobs) if (j.conclusion === "cancelled" && (j.steps || []).some((s) => s.conclusion === "failure")) console.log("71\t" + j.name)'; }
RR_CASE=cancelled-after-a-failed-step; eq "the drive's look: a cancelled job with a failed step is red and owed a fix" "yes failed" "$(settled_red "$(check_lines_steps "$rr_lines")") $(checks_say "$(check_lines_steps "$rr_lines")" | cut -d' ' -f3)"
RR_CASE=every-job-stopped; eq "the drive's look: every job stopped is owed nothing" "no waiting" "$(settled_red "$(check_lines_steps "$rr_lines")") $(checks_say "$(check_lines_steps "$rr_lines")" | cut -d' ' -f3)"
unset -f gh

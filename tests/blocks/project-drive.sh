section 'project drive'
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/auto-lib.sh"
. "$root/scripts/drive/round-lib.sh"
snap=$(cat "$fx/drive-snapshot.tsv")
eq "a full proposal, in order" "merge-batch 41 42 45 46
fix-pr 47	Broken build
ask-owner 13	Set the price of the plan
dispatch 12	Add the exporter
defer 2 ready issue(s): the limit on agents is reached this round
fix-main 77
audit Open issues with no State label: #33
restart-queue
stop: proposal ready for approval" "$(propose_round "$snap" 2 4)"
eq "two green PRs merge one by one" "merge 41
merge 42
stop: proposal ready for approval" "$(propose_round 'pr	41	A	green	mergeable	app
pr	42	B	green	mergeable	app' 2 4)"
eq "three green but only two app PRs merge one by one" "merge 41
merge 42
merge 46
stop: proposal ready for approval" "$(propose_round 'pr	41	A	green	mergeable	app
pr	42	B	green	mergeable	app
pr	46	Docs	green	mergeable	other' 2 4)"
eq "more runners, more starts, within the agent budget" "dispatch 12	Add the exporter
dispatch 14	Fix the date format
dispatch 15	Rework the search
stop: proposal ready for approval" "$(propose_round 'issue	12	Add the exporter	ready	no
issue	14	Fix the date format	ready	no
issue	15	Rework the search	ready	no' 4 3)"
eq "a red pull request held for the builder gets no fixer" "stop: nothing to propose" "$(propose_round 'pr	61	Water the beds on a schedule	red	mergeable	app	1	yes	no' 2 4)"
eq "a red pull request that is not held still gets one" "fix-pr 61	Water the beds on a schedule" "$(propose_round 'pr	61	Water the beds on a schedule	red	mergeable	app	1	no	no' 2 4 | sed -n 1p)"
eq "nothing to propose stops" "stop: nothing to propose" "$(propose_round 'queue	none' 2 4)"
eq "only owner waits stops with the reason" "stop: everything left waits on a person" "$(propose_round 'issue	30	Logo	waiting-on-owner	no' 2 4)"
eq "work in flight stops with the reason" "stop: work is in flight; nothing to propose until it lands" "$(propose_round 'pr	48	Running	pending	mergeable	app
issue	20	Billing	in-progress	no' 2 4)"
eq "a conflicting green PR is not merged; main is merged into it" "merge-main 49	Old
stop: proposal ready for approval" "$(propose_round 'pr	49	Old	green	conflicting	app' 2 4)"
eq "a conflicting PR the queue holds waits" "stop: work is in flight; nothing to propose until it lands" "$(propose_round 'pr	49	Old	green	conflicting	app	0	yes' 2 4)"
eq "proposal numbered, defer and stop unnumbered" "$(cat "$fx/drive-proposal.txt")" "$(number_proposal "$(propose_round "$snap" 2 4)")"
numbered=$(cat "$fx/drive-proposal.txt")
eq "approve a list" "merge-batch 41 42 45 46
dispatch 12	Add the exporter" "$(approved_goals "$numbered" '1, 4')"
eq "approve all" "7" "$(approved_goals "$numbered" 'all' | wc -l | tr -d ' ')"
eq "approve all but some" "merge-batch 41 42 45 46
dispatch 12	Add the exporter
fix-main 77
audit Open issues with no State label: #33
restart-queue" "$(approved_goals "$numbered" 'All but 2 3')"
eq "approve none" "" "$(approved_goals "$numbered" 'none')"
eq "a reply that names nothing approves nothing" "" "$(approved_goals "$numbered" 'looks good')"
eq "queue stale: old and unfinished" "yes" "$(queue_is_stale 1000000 1010000 'merging PR 41')"
eq "queue not stale: old but finished" "no" "$(queue_is_stale 1000000 1010000 'queue done')"
eq "queue not stale: recent" "no" "$(queue_is_stale 1000000 1003000 'merging PR 41')"
eq "queue not stale: no log" "no" "$(queue_is_stale '' 1000000 '')"
eq "wake: median plus a minute, less time spent" "460" "$(wake_after "$(printf '600\n700\n600\n')" 1000 1200)"
eq "wake: past the median floors at 60" "60" "$(wake_after "$(printf '600\n700\n600\n')" 1000 5000)"
eq "wake: no runs, nothing" "" "$(wake_after '' 1000 1200)"
eq "wake: no pending run, nothing" "" "$(wake_after "$(printf '600\n')" '' 1200)"
eq "wake: runs of other workflows are ignored" "600
700" "$(run_durations "$(printf 'completed\t0\t600\tci.yml\tpull_request\tb\ncompleted\t0\t5\tstate.yml\tpull_request\tb\ncompleted\t0\t900\tci.yml\tpush\tmain\ncompleted\t0\t700\tci.yml\tpull_request\tc\n')" ci.yml pull_request)"
eq "wake: capped at 1800" "1800" "$(wake_after "$(printf '3000\n3000\n')" 1000 1000)"
eq "owner decision found" "prices" "$(owner_decision_hit 'Set the Prices for the yearly plan' 'prices
policy')"
eq "owner decision absent" "" "$(owner_decision_hit 'Fix the date parser' 'prices
policy')"
. "$root/scripts/drive/owner-lib.sh"
eq "the sentence an owner-decision phrase matched in" "Page B prices it as a hosted agent" "$(owner_decision_context 'Cost tab. Page B prices it as a hosted agent. Nothing else.' prices)"
eq "no phrase, no sentence" "" "$(owner_decision_context 'Fix the date parser' prices)"
od_note=$(mktemp)
printf '1522\tonly the verb\n1600\n' > "$od_note"
eq "an issue the drive judged needs no ask is declined, one never judged is not" "yes no" "$(owner_decision_declined 1522 "$od_note") $(owner_decision_declined 1523 "$od_note")"
eq "a missing note declines nothing" "no" "$(owner_decision_declined 7 "$od_note.none")"
eq "the ask-owner line carries what matched" "ask-owner 13	Set the price of the plan	matched \"prices\" in: Set the prices" "$(propose_round "$(printf 'issue\t13\tSet the price of the plan\tready\tyes\tmatched "prices" in: Set the prices\n')" 2 4 2 | grep '^ask-owner')"
od_snap=$( . "$root/scripts/drive/snapshot-rows-lib.sh"; od_dir=$(mktemp -d); mkdir -p "$od_dir/.scratch/drive"; cd "$od_dir" || exit 1; od_row=$(printf 'issue\t1600\tSet the prices for the plan\tstate:ready\t\t\t\t'); od_a=$(snapshot_rows "$od_row" '' prices | cut -f5); printf '1600\n' > .scratch/drive/no-ask.txt; printf '%s %s' "$(snapshot_rows "$od_row" '' prices | cut -f5)" "$od_a")
eq "the snapshot asks nobody where the note declines it, and asks otherwise" "no yes" "$od_snap"
od_t1="Spec the cost page"; od_b1="Page B prices it as a hosted agent. Nothing else is open."
eq "a phrase in passing asks nobody" "" "$(owner_decision_open "$od_t1" "$od_b1" prices)"
eq "the phrase as a whole word in the title is a decision" "prices" "$(owner_decision_open "Set the prices for the plan" "Nothing." prices)"
eq "the verb in a title is not the word" "" "$(owner_decision_open "Page B prices a hosted agent" "Nothing." price)"
eq "a marked question holds the decision" "prices" "$(owner_decision_open "$od_t1" "Background. Should we change the prices? More text." prices)"
eq "a decision line holds the decision" "prices" "$(owner_decision_open "$od_t1" "Background. Decision: the prices for the yearly plan." prices)"
eq "an answer already on the issue ends the ask" "" "$(owner_decision_open "Set the prices for the plan" "Builder answer: ten dollars." prices)"
eq "the snapshot says no for a passing mention" "no" "$(owner_issue_fields 1654 "$od_t1" "$od_b1" prices)"
eq "the snapshot says yes for a titled decision" "yes" "$(owner_issue_fields 1655 "Set the prices for the plan" "Nothing." prices | cut -f1)"
# An empty phrase never loops (#1937), and a plan that does not finish is stopped with one plain line.
eq "an empty owner phrase is never found and never loops" "no" "$(timeout 20 sh -c '. "$0/scripts/drive/owner-lib.sh"; if owner_phrase_in_open "Pick the planter? Yes." "" body || owner_phrase_in_open "Pick the planter" "" title; then echo yes; else echo no; fi' "$root")"
od_bound=$(mktemp -d); mkdir -p "$od_bound/bin"; printf '#!/bin/sh\nsleep 30\n' > "$od_bound/bin/gh"; chmod +x "$od_bound/bin/gh"
eq "a plan that does not finish is stopped with one plain line" "stop: plan did not finish" "$(cd "$od_bound" && PATH="$od_bound/bin:$PATH" PLAN_SECONDS=2 timeout 60 sh "$root/scripts/drive/plan.sh" 2>/dev/null | grep '^stop:')"
# #3876: and it ends with timeout's own word, so the look reads it as stopped and keeps the last finished plan, never as a
# plan that finished proposing nothing (which dropped every approved start).
eq "a plan stopped at its own bound ends as stopped, as the look reads it" "124 yes" "$(cd "$od_bound" && PATH="$od_bound/bin:$PATH" PLAN_SECONDS=2 timeout 60 sh "$root/scripts/drive/plan.sh" >/dev/null 2>&1; od_rc=$?; . "$root/scripts/drive/plan-bound-lib.sh"; echo "$od_rc $(plan_bound_stopped "$od_rc")")"
# The floor a look keeps for itself (#2863): the hook that refuses a single gh call never sees the many a
# look's own process makes once it has started, so the look checks the same floor before it reads anything.
bf_clock=$(date -d @1760001540 '+%I:%M %p' 2>/dev/null | sed 's/^0//'); [ -n "$bf_clock" ] || bf_clock=09:19Z
eq "under the GraphQL floor, the floor waits" "GitHub's hourly budget is nearly spent; your drive is waiting until $bf_clock (in 23 min) before it reads again." "$(budget_floor_wait "312	5000	1760001540	3469	5000	1760001540" 1760000200)"
eq "under the REST floor too" "GitHub's hourly budget is nearly spent; your drive is waiting until $bf_clock (in 23 min) before it reads again." "$(budget_floor_wait "4120	5000	1760001540	90	5000	1760001540" 1760000200)"
eq "plenty of either, nothing" "" "$(budget_floor_wait "4120	5000	1760000000	3469	5000	1760000000" 1760000000)"
eq "no reading taken, never block on what could not be read" "" "$(budget_floor_wait '' 1760000200)"
eq "a custom floor is honoured" "GitHub's hourly budget is nearly spent; your drive is waiting until $bf_clock (in 23 min) before it reads again." "$(budget_floor_wait "600	5000	1760001540	3469	5000	1760001540" 1760000200 700)"
eq "the plan keeps that floor before its board read, and the wake check reads the same word" "1 yes" "$(awk '/budget_floor_stop "\$\(budget_read_logged/ { a = NR } /^  facts=\$\(sh "\$here/ { if (!b) b = NR } END { print (a && b && a < b) ? 1 : 0 }' "$root/scripts/drive/plan.sh") $(grep -q 'nearly spent' "$root/scripts/drive/wake-check.sh" && echo yes)"
eq "the drive, the wake check and claim.sh take a token of their own where the owner set one, as the queue does" "1 1 1" "$(grep -c 'SIPNSHIP_DRIVE_TOKEN' "$root/scripts/drive/plan.sh") $(grep -c 'SIPNSHIP_DRIVE_TOKEN' "$root/scripts/drive/wake-check.sh") $(grep -c 'SIPNSHIP_DRIVE_TOKEN' "$root/scripts/drive/claim.sh")"
pf_dir=$(mktemp -d); mkdir -p "$pf_dir/.scratch" "$pf_dir/bin"
printf '#!/bin/sh\necho called >> "%s/gh-calls"\n' "$pf_dir" > "$pf_dir/bin/gh"; chmod +x "$pf_dir/bin/gh"
printf '%s\t90\t5000\t1760001540\t4000\t5000\t1760001540\n' "$(date +%s)" > "$pf_dir/.scratch/gh-budget.txt"
pf_out=$(cd "$pf_dir" && PATH="$pf_dir/bin:$PATH" timeout 30 sh "$root/scripts/drive/plan.sh" --fast 2>&1)
eq "a look below the floor says so and stops before the board read" "yes" "$(printf '%s\n' "$pf_out" | grep -q 'nearly spent' && echo yes || echo no)"
eq "...and makes no gh call at all, since the board's own read is the one it skipped" "no" "$([ -f "$pf_dir/gh-calls" ] && echo yes || echo no)"
eq "...and still says not published, so the Work tab is not left silent about why" "1" "$(printf '%s\n' "$pf_out" | grep -c '^not published: ')"
# spend-send.sh: this machine's own count, by kind, posted once to the service, never a gate (#2863).
ss_dir=$(mktemp -d); mkdir -p "$ss_dir/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/curl.log"\n' "$ss_dir" > "$ss_dir/bin/curl"; chmod +x "$ss_dir/bin/curl"
ss_log="$ss_dir/gh-budget-history.txt"
printf 'C\t1000\tdrive\nC\t1001\tdrive\nC\t1002\tchecks\nC\t1003\n' > "$ss_log"
ss_run() { (cd "$ss_dir" && SIPNSHIP_BUDGET_LOG="$ss_log" SIPNSHIP_REPO_TOKEN=tok123 SIPNSHIP_REPO_ID=4242 PATH="$ss_dir/bin:$PATH" sh "$root/scripts/drive/spend-send.sh" "$@") }
ss_run
eq "it posts one send per kind this machine saw" "3" "$(wc -l < "$ss_dir/curl.log" | tr -d ' ')"
eq "each send names the repository and the kind it counted" "yes" "$(grep -q '{"caller":"drive","calls":2}' "$ss_dir/curl.log" && grep -q "/v1/repos/4242/spend/github" "$ss_dir/curl.log" && echo yes)"
: > "$ss_dir/curl.log"; ss_run
eq "a second run with nothing new since the last send sends nothing" "0" "$(wc -l < "$ss_dir/curl.log" | tr -d ' ')"
: > "$ss_dir/curl.log"; rm -f "$ss_log.sent"; ss_at=$(date +%s)
printf 'R\t%s\t4000\t5000\t%s\nG\t%s\t700\t5000\t%s\nG\t1000\t9\t5000\t1100\n' "$ss_at" "$((ss_at + 1800))" "$ss_at" "$((ss_at + 1800))" > "$ss_log"
ss_run
eq "the hour's budget readings go in one send, the old ones left behind" "1 yes yes no" "$(wc -l < "$ss_dir/curl.log" | tr -d ' ') $(grep -q "\"of\":\"rest\",\"at\":$ss_at,\"left\":4000" "$ss_dir/curl.log" && echo yes || echo no) $(grep -q '"of":"graphql"' "$ss_dir/curl.log" && echo yes || echo no) $(grep -q '"left":9,' "$ss_dir/curl.log" && echo yes || echo no)"
ss_dir2=$(mktemp -d); mkdir -p "$ss_dir2/bin"
printf '#!/bin/sh\necho called >> "%s/curl.log"\n' "$ss_dir2" > "$ss_dir2/bin/curl"; chmod +x "$ss_dir2/bin/curl"
# Unset here too (ACTIONS_ID_TOKEN_REQUEST_URL is set when this suite itself runs inside a workflow job):
# this case is for no identity at all, which service_sign_in's own OIDC branch would otherwise try first.
ss_rc=$(cd "$ss_dir2" && unset ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN; SIPNSHIP_HOME="$ss_dir2/no-such-home" SIPNSHIP_BUDGET_LOG="$ss_log" PATH="$ss_dir2/bin:$PATH" sh "$root/scripts/drive/spend-send.sh" >/dev/null 2>&1; echo $?)
eq "with no identity to sign in under, it exits quietly and sends nothing: never a gate on the tick" "0 no" "$ss_rc $([ -f "$ss_dir2/curl.log" ] && echo yes || echo no)"
eq "the wake check posts this machine's own count, and never blocks on it" "1" "$(grep -c 'look_step "sending the call counts" 15 "\${WAKE_SPEND:-\$here/spend-send.sh}" >/dev/null 2>&1 || true' "$root/scripts/drive/wake-check.sh")"
eq "report trimmed per section" "Merged:
#1
#2
(and 1 more)
Blocked:
#9 on the owner" "$(trim_report 'Merged:
#1
#2
#3
Blocked:
#9 on the owner' 2)"


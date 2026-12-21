section 'session brief'
. "$root/hooks/scripts/session-brief-lib.sh"
. "$root/hooks/scripts/session-brief-fast.sh"
. "$root/hooks/scripts/subscribed-lib.sh"
fx="$root/tests/fixtures"
eq "json_number reads a number" "40" "$(json_number '{"maxLines": 40, "x": "y"}' maxLines)"
eq "json_number missing key" "" "$(json_number '{"x": 1}' maxLines)"
eq "the brief says when the permission file is missing" "Waits on the owner: the agent is not allowed to grant itself permissions, so .claude/settings.json is yours to add. Run node console/cli.js permissions in a terminal." "$(permissions_line "$fx/permissions/none.json")"
eq "the brief says nothing when the permission file is there" "" "$(permissions_line "$fx/permissions/settings-present.json")"
eq "a refused deploy names the cause, the wizard and the command" "The agent is not allowed to start a deploy here, so nothing was deployed. Add the permission file with node console/cli.js permissions, or run this one command yourself: gh workflow run deploy.yml --ref main" "$(deploy_refused_message main)"
eq "pr line, green" "#41 Add retries to the client (mergeable, CI green)" "$(pr_line "$(sed -n 1p "$fx/pr-list.tsv")")"
eq "pr line, conflicts and a failure" "#42 Fix the date parser (has conflicts, CI 1 failed)" "$(pr_line "$(sed -n 2p "$fx/pr-list.tsv")")"
eq "pr line, pending" "#45 Rename the status page (mergeability unknown, CI 2 pending)" "$(pr_line "$(sed -n 3p "$fx/pr-list.tsv")")"
eq "pr line, no CI" "#47 Docs only (mergeable, no CI yet)" "$(pr_line "$(sed -n 4p "$fx/pr-list.tsv")")"
eq "today names the zone" "Today: Friday 2026-10-09, 22:00 PDT. Dates in this repository are America/Los_Angeles days; gh and runner timestamps are UTC, convert before writing one." "$(today_line 'Friday 2026-10-09, 22:00 PDT' America/Los_Angeles)"
eq "today without a zone says local" "Today: Friday 2026-10-09, 22:00 PDT. Dates in this repository are the owner's local day; gh and runner timestamps are UTC, convert before writing one." "$(today_line 'Friday 2026-10-09, 22:00 PDT' TIMEZONE)"
eq "a Windows path becomes Claude Code's project slug" "C--Users-me-Documents-GitHub-repo" "$(project_slug 'C:\Users\me\Documents\GitHub\repo')"
eq "a Unix path becomes the slug too" "-Users-me-repo" "$(project_slug '/Users/me/repo')"
eq "log written an hour ago is recent" "yes" "$(log_is_recent 1000000 1003600)"
eq "log written three hours ago is not" "no" "$(log_is_recent 1000000 1010800)"
eq "log with a bad time is not" "no" "$(log_is_recent '' 1000000)"
eq "a due held step's wake line is repeated, without its time, once" "Wake: #188 waited for #176, which has landed; session garden-4 takes the step now: push the fix" "$(brief_wake_lines "$(printf '21:40 round 1: nothing green\n21:41 Wake: #188 waited for #176, which has landed; session garden-4 takes the step now: push the fix\n21:58 Wake: #188 waited for #176, which has landed; session garden-4 takes the step now: push the fix\n21:59 queue done')")"
eq "no wake line, nothing" "" "$(brief_wake_lines "$(printf '21:40 queue done')")"
eq "gh pr view is GraphQL" "gh pr view" "$(gh_graphql_reason 'gh pr view 12 --json state')"
eq "gh issue create too" "gh issue create" "$(gh_graphql_reason 'cd x && gh issue create --title t')"
eq "gh api graphql too" "gh api graphql" "$(gh_graphql_reason 'gh api graphql -f query=q')"
eq "gh api on a REST path is not" "" "$(gh_graphql_reason 'gh api repos/{owner}/{repo}/pulls/12 --jq .state')"
eq "gh run and git are not" "" "$(gh_graphql_reason 'gh run list; git push; gh auth status')"
eq "a cached budget younger than a minute is read" "4120	5000	1760000000	3469	5000	1760000000" "$(budget_cached '1759999950	4120	5000	1760000000	3469	5000	1760000000' 1760000000)"
eq "a stale cache is not" "" "$(budget_cached '1759999900	4120	5000	1760000000	3469	5000	1760000000' 1760000000)"
eq "an empty cache is not" "" "$(budget_cached '' 1760000000)"
eq "the budget is one line" "GraphQL 4,120 of 5,000 left, resets 09:19Z (in 23 min); REST 3,469 of 5,000 left, resets 09:19Z (in 23 min)." "$(budget_line "4120	5000	1760001540	3469	5000	1760001540" 1760000200)"
bh_log=$(mktemp)
printf 'R\t1000\t4000\t5000\t4600\nR\t2000\t900\t5000\t4600\nC\t1500\tchecks\nC\t1600\nR\t3000\t0\t5000\t4600\nC\t4000\n' > "$bh_log"
eq "who spends the REST hour: the drop beside the agents' own reads, and the gap against GitHub's own count named as a number (#3434)" "REST spent this hour: about 4,000 of 5,000; this machine's agents made 2 of those reads (agent 1, checks 1), so about 3,998 is the app and whatever is not counted here." "$(budget_spend_line "$bh_log" 3500)"
bh_log2=$(mktemp)
printf 'R\t1000\t10\t5000\t4600\nR\t2000\t5\t5000\t4600\nC\t1500\tagent\nC\t1600\tagent\nC\t1700\tagent\nC\t1800\tagent\nC\t1900\tagent\n' > "$bh_log2"
eq "every point of the drop is already named: nothing else to explain" "REST spent this hour: about 5 of 5,000; this machine's agents made 5 of those reads (agent 5), so nothing else is the app and whatever is not counted here." "$(budget_spend_line "$bh_log2" 3500)"
eq "check polling is a caller of its own" "checks" "$(gh_script_caller 'sh scripts/pr-checks.sh 41')"
eq "the merge queue is a caller of its own" "queue" "$(gh_script_caller 'sh scripts/ci/merge-queue.sh --drain')"
eq "the drive's scripts are a caller of their own" "drive" "$(gh_script_caller 'sh /plugin/scripts/drive/claim.sh 12 check tok')"
eq "the wake check is a caller of its own, named apart from the rest of the drive" "wake" "$(gh_script_caller 'sh /plugin/scripts/drive/wake-check.sh')"
eq "the board's reads are the coordinator's" "coordinator" "$(gh_script_caller 'sh "$CLAUDE_PLUGIN_ROOT/hooks/scripts/board-now.sh"')"
eq "any other command is nobody's here" "" "$(gh_script_caller 'git status')"
eq "no spend sentence while REST is plentiful" "" "$(budget_spend_line "$bh_log" 3500 0)"
eq "the audit names the hour REST reached zero" "1" "$(NOW=4000 SIPNSHIP_BUDGET_LOG=$bh_log sh "$root/templates/scripts/ci/rest-zero-audit.sh" | grep -c 'reached zero.*3 of them reads made by this machine.s agents (agent 2, checks 1)')"
eq "the audit says nothing when REST never reached zero" "" "$(NOW=5000 SIPNSHIP_BUDGET_LOG=$bh_log SINCE_HOURS=0 sh "$root/templates/scripts/ci/rest-zero-audit.sh")"
# Every caller counted, not only the service (#2863): this machine's own tally summed by kind, for the
# drive's own send to the service (spend-send.sh) to post beside the app's own count.
eq "every caller is counted, summed by kind" "agent	2
checks	1" "$(budget_spend_by_kind "$bh_log" 0 | sort)"
eq "since cuts out what was already sent" "agent	1" "$(budget_spend_by_kind "$bh_log" 1600 | sort)"
eq "a missing file counts nothing" "" "$(budget_spend_by_kind "$bh_log.none" 0)"
# The wake check and a model look are the drive's: under names of their own the service counted them as an unnamed caller (#3700).
bh_log3=$(mktemp)
printf 'C\t100\twake\nC\t101\tdrive\twake\nN\t102\tdrive-look\t40\nC\t103\tdrive\n' > "$bh_log3"
eq "every name sent is one the service knows, so none reads as other callers" "drive	1
drive: look	40
drive: wake	2" "$(budget_spend_by_kind "$bh_log3" 0 | sort)"
# issue-open.sh passes each label as one argument, spaces and all.
io_dir=$(mktemp -d)
mkdir -p "$io_dir/bin"
# The fake gh lists the project's labels in the spaced form, and files.
printf '#!/bin/sh\ncase "$*" in *labels?per_page*) printf "bug\\nstate: ready\\nstate: in progress\\n"; exit 0 ;; esac\nfor a in "$@"; do printf "[%%s]\\n" "$a"; done > "%s/args"\nprintf "7\\thttps://example/7\\n"\n' "$io_dir" > "$io_dir/bin/gh"
chmod +x "$io_dir/bin/gh"
printf 'Touches: scripts/issue-open.sh\nbody\n' > "$io_dir/body.md"
io_out=$(PATH="$io_dir/bin:$PATH" sh "$root/templates/scripts/issue-open.sh" "A title" "$io_dir/body.md" "state: ready" bug 2>&1)
eq "a label with a space is filed as one label" "Filed issue #7: https://example/7 | [labels[]=state: ready] [labels[]=bug]" "$io_out | $(grep '^\[labels' "$io_dir/args" | tr '\n' ' ' | sed 's/ $//')"
io_out=$(ISSUE_OPEN_CLAIM=tok PATH="$io_dir/bin:$PATH" sh "$root/templates/scripts/issue-open.sh" "A title" "$io_dir/body.md" state:in-progress 2>&1)
io_ref=$(PATH="$io_dir/bin:$PATH" sh "$root/templates/scripts/issue-open.sh" "A title" "$io_dir/body.md" state:in-progress 2>&1); io_rc=$?
eq "a new issue is not filed In progress without a claim" "2 yes" "$io_rc $(printf %s "$io_ref" | grep -q "filed Ready" && echo yes)"
eq "a state label typed compact is filed in the project's spaced form" "[labels[]=state: in progress]" "$(grep '^\[labels' "$io_dir/args" | tr '\n' ' ' | sed 's/ $//')"
# #3196: a ready issue naming no files sat for hours, unseen, because the plan's hold for it reached nobody
# until a person pressed Start now by hand; the filing script now refuses such a body outright.
printf 'No files named here\nbody\n' > "$io_dir/body-no-touches.md"
io_out=$(PATH="$io_dir/bin:$PATH" sh "$root/templates/scripts/issue-open.sh" "A title" "$io_dir/body-no-touches.md" state:ready 2>&1); io_rc=$?
eq "a body with no Touches line is refused, naming the line to add" "2 yes" "$io_rc $(printf %s "$io_out" | grep -q 'Touches: PATH PATH' && echo yes)"
printf '  Touches: scripts/issue-open.sh\nbody\n' > "$io_dir/body-touches-indented.md"
io_out=$(PATH="$io_dir/bin:$PATH" sh "$root/templates/scripts/issue-open.sh" "A title" "$io_dir/body-touches-indented.md" state:ready 2>&1)
eq "a Touches line indented like the plan reads it still passes" "Filed issue #7: https://example/7" "$io_out"
io_out=$(ISSUE_OPEN_TOUCHES_LATER=1 PATH="$io_dir/bin:$PATH" sh "$root/templates/scripts/issue-open.sh" "A title" "$io_dir/body-no-touches.md" state:ready 2>&1)
eq "feedback from the dashboard may file with no Touches line yet" "Filed issue #7: https://example/7" "$io_out"
# #3439: an issue an agent opens is opened by the app where the project is connected, and by the
# builder's own sign-in, with one line saying so, where the service cannot be reached.
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/curl-args"\ncat > /dev/null 2>&1 || true\nif [ "$FAKE_CURL" = down ]; then exit 7; fi\nprintf "{\\"number\\":55,\\"url\\":\\"https://github.com/maya/rooftop-garden/%%s/55\\"}\\n201" "$FAKE_KIND"\n' "$io_dir" > "$io_dir/bin/curl"
chmod +x "$io_dir/bin/curl"
io_app() { rm -f "$io_dir/curl-args" "$io_dir/args"; PATH="$io_dir/bin:$PATH" SIPNSHIP_REPO_TOKEN=sns_repo_test SIPNSHIP_REPO_ID=7 SIPNSHIP_AGENT="the build agent" FAKE_KIND=issues "$@" 2>&1; }
io_out=$(io_app sh "$root/templates/scripts/issue-open.sh" "Add watering plan" "$io_dir/body.md" state:ready bug)
eq "a connected project's issue is opened through the service, not under the builder" "Filed issue #55: https://github.com/maya/rooftop-garden/issues/55 | no gh call | yes" "$io_out | $([ -f "$io_dir/args" ] && echo a gh call || echo no gh call) | $(grep -q '/v1/repos/7/thing-open' "$io_dir/curl-args" && echo yes)"
printf '#!/bin/sh\nexit 7\n' > "$io_dir/bin/curl"
io_out=$(io_app sh "$root/templates/scripts/issue-open.sh" "Add watering plan" "$io_dir/body.md" "state: ready")
eq "an issue falls back to the builder's sign-in when the service cannot be reached, and says so" "The service could not open this issue (it could not be reached), so it is filed with your own sign-in instead. Filed issue #7: https://example/7" "$(printf %s "$io_out" | tr '\n' ' ' | sed 's/ $//')"
io_out=$(PATH="$io_dir/bin:$PATH" SIPNSHIP_REPO_TOKEN= SIPNSHIP_REPO_ID= sh "$root/templates/scripts/issue-open.sh" "Add watering plan" "$io_dir/body.md" state:ready 2>&1)
printf '#!/bin/sh\ncat > /dev/null 2>&1 || true\nprintf "{\\"code\\":\\"open_refused\\",\\"say\\":\\"GitHub did not let SipNShip open this.\\"}\\n403"\n' > "$io_dir/bin/curl"
io_out=$(io_app sh "$root/templates/scripts/issue-open.sh" "Add watering plan" "$io_dir/body.md" state:ready)
eq "a refusal says the status and the service's own sentence" "The service could not open this issue (it answered 403: GitHub did not let SipNShip open this), so it is filed with your own sign-in instead." "$(printf '%s\n' "$io_out" | head -n 1)"
printf '#!/bin/sh\nprintf "\\n000"\nexit 28\n' > "$io_dir/bin/curl"
# The look for it reads GitHub's list of recent issues: the stand-in answers that call with one made a moment ago.
cp "$io_dir/bin/gh" "$io_dir/gh.plain"
printf '#!/bin/sh\ncase "$*" in\n  *labels?per_page*) printf "bug\\nstate: ready\\n"; exit 0 ;;\n  *state=all*) node -e '"'"'console.log(JSON.stringify([{ number: 7, title: "Add watering plan", html_url: "https://example/7", created_at: new Date().toISOString() }]))'"'"'; exit 0 ;;\nesac\nfor a in "$@"; do printf "[%%s]\\n" "$a"; done > "%s/args"\nprintf "7\\thttps://example/7\\n"\n' "$io_dir" > "$io_dir/bin/gh"
io_out=$(SIPNSHIP_SETTLE=0 io_app sh "$root/templates/scripts/issue-open.sh" "Add watering plan" "$io_dir/body.md" state:ready)
cp "$io_dir/gh.plain" "$io_dir/bin/gh"
eq "after a timeout an issue the service did open is found, never filed twice" "Filed issue #7: https://example/7 | no create" "$io_out | $(grep -qxF '[POST]' "$io_dir/args" && echo created || echo no create)"
eq "a project with no service sign-in files as before, silently" "Filed issue #7: https://example/7" "$io_out"
eq "a low budget says what to do" "GraphQL 312 of 5,000 left, resets 09:19Z (in 23 min); REST 3,469 of 5,000 left, resets 09:19Z (in 23 min). Low: use the REST forms (scripts/issue-open.sh, pr-open.sh, pr-checks.sh, gh api) and wait for the reset; never retry before it." "$(budget_line "312	5000	1760001540	3469	5000	1760001540" 1760000200)"
eq "an escaped backtick in a body does not cut the command before its labels" "" "$(state_label_reason 'gh api repos/o/r/issues -f title="x" -f body="run \`node a.mjs\` (once)" -f "labels[]=state:in-progress" --jq .number; W=C:/w; git worktree add -q -b b $W origin/main')"
eq "nor an escaped semicolon outside quotes" "" "$(state_label_reason 'gh api repos/o/r/issues -f title=x -f body=a\;b -f labels[]=state:ready')"
eq "a real command substitution in double quotes is still seen" "rm" "$(split_commands 'echo "$(rm -rf x)"' | awk '{print $1}' | grep -x rm)"
eq "a budget getting low says so early" "GraphQL 1,200 of 5,000 left, resets 09:19Z (in 23 min); REST 3,469 of 5,000 left, resets 09:19Z (in 23 min). Getting low: switch to the REST forms now (scripts/issue-open.sh, pr-open.sh, pr-checks.sh, gh api); gh pr, gh issue and gh project spend these points." "$(budget_line "1200	5000	1760001540	3469	5000	1760001540" 1760000200)"
eq "every fetch of main goes through the retry" "0 3" "$(grep -c '^[[:space:]]*git fetch -q origin "\$base"\( "pull\|$\)' "$mq_all") $(grep -c 'fetch_base' "$mq_all" | awk '{print ($1 >= 3) ? 3 : $1}')"
eq "a round that could not fetch main puts its pull requests back" "1" "$(grep -c 'case " \$untried " in' "$mq_all")"
eq "the queue waits only on the REST budget it spends" "1" "$(grep -c "rate_limit --jq '.resources.core |" "$mq_all")"
eq "no record, no line" "" "$(budget_line '' 1760000200)"
eq "under the floor is low" "yes" "$(budget_low "312	5000	1760001540	3469	5000	1760001540")"
eq "at the floor is not" "no" "$(budget_low "500	5000	1760001540	3469	5000	1760001540")"
eq "an unknown budget is not low" "no" "$(budget_low '')"
eq "a REST read is named" "gh api repos/OWNER/REPO/issues/7" "$(gh_rest_read_reason 'gh api repos/{owner}/{repo}/issues/7 --jq .title')"
eq "a REST write is never named" "" "$(gh_rest_read_reason 'gh api -X POST repos/{owner}/{repo}/issues/7/comments -F body=@.scratch/b.md')"
eq "a body flag is a write" "" "$(gh_rest_read_reason 'gh api repos/{owner}/{repo}/issues/7/comments -f body=hi')"
eq "the free reading of the budget is never named" "" "$(gh_rest_read_reason 'gh api rate_limit --jq .resources')"
eq "graphql is the other guard's" "" "$(gh_rest_read_reason 'gh api graphql -f query=x')"
eq "REST under the floor is low" "yes" "$(budget_rest_low "4000	5000	1760001540	90	5000	1760001540")"
eq "REST at the floor is not" "no" "$(budget_rest_low "4000	5000	1760001540	150	5000	1760001540")"
eq "an unknown REST budget is not low" "no" "$(budget_rest_low '')"
# #2672: an agent without hooks asks the script before a read; under the REST floor it says no, as the hook does.
rb_dir=$(mktemp -d); git init -q "$rb_dir"; mkdir -p "$rb_dir/.scratch"
printf '%s\t4000\t5000\t1760001540\t90\t5000\t1760001540\n' "$(date +%s)" > "$rb_dir/.scratch/gh-budget.txt"
eq "a REST count under the floor is refused by the check" "1" "$(cd "$rb_dir" && sh "$root/templates/scripts/gh-budget.sh" --check-rest >/dev/null 2>&1; echo $?)"
eq "a custom REST floor lets it through" "0" "$(cd "$rb_dir" && GH_REST_BUDGET_MIN=50 sh "$root/templates/scripts/gh-budget.sh" --check-rest >/dev/null 2>&1; echo $?)"
printf '%s\t4000\t5000\t1760001540\t900\t5000\t1760001540\n' "$(date +%s)" > "$rb_dir/.scratch/gh-budget.txt"
eq "plenty of REST left passes the check" "0" "$(cd "$rb_dir" && sh "$root/templates/scripts/gh-budget.sh" --check-rest >/dev/null 2>&1; echo $?)"
eq "a low REST budget says when it returns" "REST 90 of 5,000 left, back at 09:19Z (in 23 min)." "$(budget_rest_line "4000	5000	1760001540	90	5000	1760001540" 1760000200 | sed 's/5000/5,000/')"
eq "a REST issue without its State label is named" "gh api .../issues" "$(state_label_reason 'gh api -X POST repos/{owner}/{repo}/issues -f title="Fix" -F body=@.scratch/b.md')"
eq "a REST issue with labels[]=state: passes" "" "$(state_label_reason "gh api -X POST repos/{owner}/{repo}/issues -f title='Fix' -f 'labels[]=state:ready'")"
eq "a REST issue from --input passes" "" "$(state_label_reason 'gh api -X POST repos/{owner}/{repo}/issues --input .scratch/issue.json')"
eq "a REST read of an issue is not a create" "" "$(state_label_reason 'gh api repos/{owner}/{repo}/issues/12 --jq .title')"
eq "a comment on an issue is not a create" "" "$(state_label_reason 'gh api -X POST repos/{owner}/{repo}/issues/12/comments -f body=hi')"
eq "a low API budget is one line" "GitHub API budget: 312 of 5000 left; resets in 41 minute(s). Poll slowly (30s or more) and run one queue at a time." "$(rate_line "312	5000	3460" 1000)"
eq "no API budget says so" "GitHub API budget: none left of 5000; resets in 10 minute(s). Do not poll; run the queue with --drain after that." "$(rate_line "0	5000	1600" 1000)"
eq "a healthy API budget is silent" "" "$(rate_line "4800	5000	1600" 1000)"
eq "an unknown API budget is silent" "" "$(rate_line '' 1000)"
eq "newest handoff, ignoring other notes" "/mem/handoff-2026-10-02.md" "$(newest_handoff "$(cat "$fx/handoff-listing.tsv")")"
eq "no handoff files, nothing" "" "$(newest_handoff "$(printf '1\t/mem/notes.md\n')")"
. "$root/hooks/scripts/session-brief-handoff.sh"
eq "a UTC stamp becomes epoch seconds" "1793836800" "$(iso_epoch 2026-11-05T00:00:00Z)"
eq "not a stamp, nothing" "" "$(iso_epoch yesterday)"
eq "a red change untouched for 30 minutes has nobody on it; a recent or green one does not" "Red with nobody on it: #43 Seed catalog import (red, untouched 50 min); #44 Bed layout (red, untouched 120 min). The agent that built it has finished, and the queue does not re-run a failure from the change itself. Send an agent to fix it, or say it is set aside." "$(unattended_red_lines "$(cat "$fx/red-unattended-facts.tsv")" 1793836800 30)"
eq "no red change, no line" "" "$(unattended_red_lines "$(cat "$fx/board-facts-dated.tsv")" 1793836800 30)"
eq "the brief names a red change as a stall at ten minutes" "Red with nobody on it: #42 Watering schedule screen (red, untouched 20 min); #43 Seed catalog import (red, untouched 65 min); #44 Bed layout (red, untouched 135 min). The agent that built it has finished, and the queue does not re-run a failure from the change itself. Send an agent to fix it, or say it is set aside." "$(unattended_red_lines "$(cat "$fx/red-unattended-facts.tsv")" 1793837700 10)"
eq "five minutes is not yet a stall" "Red with nobody on it: #43 Seed catalog import (red, untouched 50 min); #44 Bed layout (red, untouched 120 min). The agent that built it has finished, and the queue does not re-run a failure from the change itself. Send an agent to fix it, or say it is set aside." "$(unattended_red_lines "$(cat "$fx/red-unattended-facts.tsv")" 1793836800 10)"
eq "the brief reads it at ten minutes" "1" "$(grep -c 'unattended_red_lines "\$facts" "\$(date +%s)" 10)' "$root/hooks/scripts/session-brief-network.sh")"
eq "the handoff comment line says when, how long ago and where" "Last handoff, on the drive issue: written Thursday 4:00 PM (2 h ago). Read it first: https://github.com/maya/rooftop/issues/3#issuecomment-1" "$(handoff_comment_line "$(cat "$fx/handoff-comment-row.tsv")" 1793926800 'Thursday 4:00 PM')"
eq "no handoff comment, no line" "" "$(handoff_comment_line '' 1793926800 'x')"
eq "handoff head skips front matter" "The batch queue PR is open and waiting on one full run.
Next: merge it, then run the serial queue for #45, which conflicted." "$(handoff_head "$(cat "$fx/handoff-2026-10-02.md")" 2)"
eq "trim within the limit" "a
b" "$(trim_section 'a
b' 5)"
eq "trim past the limit says how many" "a
b
(and 2 more)" "$(trim_section 'a
b
c
d' 2)"
eq "a clear prints the short form" "main inprogress" "$(brief_sections clear)"
eq "a startup prints everything" "main prs queue inprogress leftover screens handoff owner proposal" "$(brief_sections startup)"
facts=$(cat "$fx/board-facts.tsv")
eq "pr lines from the one-call facts" "#41 Add retries (mergeable, CI green)
#42 Fix the parser (has conflicts, CI red)
#45 Rename the page (mergeability unknown, CI running)
#47 Docs only (mergeable, no CI yet)" "$(pr_brief_lines "$facts" 10)"
eq "pr lines past the limit are counted" "#41 Add retries (mergeable, CI green)
(and 3 more)" "$(pr_brief_lines "$facts" 1)"
eq "state from labels, either spelling" "in-progress in-progress none" "$(printf '%s %s %s' "$(state_of_labels 'task,state:in-progress')" "$(state_of_labels 'state: in progress')" "$(state_of_labels 'bug,task')")"
eq "issues grouped by state, long lists counted" "Issues: 57 open. 3 ready, 2 in progress, 1 waiting on owner, 1 parked, 1 no state (first 8 read)
In progress:
#20 Billing
#21 Search
Owner actions waiting:
#30 Choose the logo
Ready:
#12 Add the exporter
#13 Set the price of the plan
#77 main is red" "$(issues_summary "$facts")"
eq "no issues, no summary" "" "$(issues_summary 'pr	1	x	NONE	MERGEABLE	b	')"
eq "leftover work from one local listing" "Leftover work: 2 of 4 local branches have commits not on main.
retries (3)
rename (1)" "$(leftover_summary "$(printf 'main\t0 0\nretries\t3 12\nparser\t0 4\nrename\t1 0\n')" 5)"
eq "nothing ahead, nothing said" "" "$(leftover_summary "$(printf 'main\t0 0\nparser\t0 4\n')" 5)"
porcelain=$(cat "$fx/worktrees.porcelain")
eq "worktrees counted with their folders, the agent runtime's apart" "Worktrees: 2 besides the main checkout, in 1 folder, and 2 made by Claude Code for dispatched agents in .claude/worktrees." "$(worktree_summary "$porcelain")"
wt_many=$(printf 'worktree /repo\nbranch refs/heads/main\n'; i=1; while [ $i -le 12 ]; do printf '\nworktree /repo-wt/water-%s\nbranch refs/heads/water-%s\n' "$i" "$i"; i=$((i + 1)); done)
eq "a backlog of worktrees is named with the one command that clears the ended ones" "Worktrees: 12 besides the main checkout, in 1 folder. That is a backlog: worktrees go when their pull request ends, and the ended ones clear with: sh scripts/worktrees.sh prune --apply" "$(worktree_summary "$wt_many")"
eq "a few worktrees are no backlog" "Worktrees: 2 besides the main checkout, in 1 folder, and 2 made by Claude Code for dispatched agents in .claude/worktrees." "$(worktree_summary "$porcelain")"
eq "only the main checkout, nothing said" "" "$(worktree_summary 'worktree /repo
branch refs/heads/main')"
eq "a cached line read under a minute ago" "as of just now" "$(cache_age 1000 1030)"
eq "a cached line minutes old" "as of 12 min ago" "$(cache_age 1000 1720)"
eq "a cached line hours old" "as of 3 h ago" "$(cache_age 0 10800)"
eq "a cached line days old" "as of 3 days ago" "$(cache_age 0 259200)"
eq "no stamp, no age" "" "$(cache_age '' 1000)"
eq "no stamp, a read is due" "yes" "$(cache_due '' 1000)"
eq "a stamp under five minutes old is not due" "no" "$(cache_due 1000 1100)"
eq "a stamp five minutes old is due" "yes" "$(cache_due 1000 1300)"
eq "the age goes after a line's label" "Deploys (as of 4 min ago): main has changes waiting 90 minutes." "$(with_age 'Deploys: main has changes waiting 90 minutes.' 'as of 4 min ago')"
eq "a line with no label takes the age at its end" "the watering screen is late (as of 4 min ago)" "$(with_age 'the watering screen is late' 'as of 4 min ago')"
eq "no cached text, nothing" "" "$(with_age '' 'as of 4 min ago')"
od_dir=$(mktemp -d)
mkdir -p "$od_dir/t/scripts/ci" "$od_dir/p/scripts/ci"
printf 'a\nb\n' > "$od_dir/t/scripts/ci/same.sh"; printf 'a\r\nb\r\n\n' > "$od_dir/p/scripts/ci/same.sh"
printf 'old\n' > "$od_dir/t/scripts/ci/moved.sh"; printf 'new\n' > "$od_dir/p/scripts/ci/moved.sh"
printf 'x\n' > "$od_dir/t/scripts/ci/gone.sh"
eq "template drift in one pass: a Windows checkout is the same, a change is old, an absent file is missing" "1	1" "$(cd "$od_dir/p" && owned_drift "$(printf 'scripts/ci/same.sh\nscripts/ci/moved.sh\nscripts/ci/gone.sh\n')" "$od_dir/t")"


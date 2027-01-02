# specs/030-plugin-wake: the plugin's own connection. The cases run in console/test/wake.test.js
# (node); each block runs its own cases by name, and checks the hook that starts the connection.
section 'a press wakes the drive on the builder machine'
. "$root/tests/node-cases-lib.sh"
node_cases "a wake runs one look, a second waits behind it, nothing approved spends no model, a handled wake and another repository's are no-ops, a refused token is said once, the connection moves itself to a newer release at its own quiet moment, a restart never ends an older copy mid-look, and a lock naming a gone process says the look was lost and is taken again (#3492)" "$root/console/test/wake.test.js" 'one message|one look|no model|headless|already handled|runner wake|lock|hears a wake|refused token|once per repository|growing|verdict|listener|neither a listener|status says|cannot move|mid-look|does not carry its mark'
node_cases "an older copy of the listener or the connection never keeps the newer one out: the newer ends it where it may, names it where it may not, says which release it runs, and starts through its own task when elevated (#3390)" "$root/console/test/older-copy.test.js" 'older copy'
node_cases "after a computer restart, a process number kept on disk that another program now holds stops neither the project's connection, the listener's own start, nor a look, and that program is never ended (#7283)" "$root/console/test/restart.test.js" 'after a restart'
node_cases "the project's own lock tells a look in progress from one left behind, and finds a lock naming a process that has gone (#3492)" "$root/console/test/wake-lock.test.js" 'readLock|lockedBy|takeOverLost'
node_cases "a coding agent signed out is told apart from other failures, said in its own name, not tried again in a loop, and cleared by the next good look (#3466)" "$root/console/test/wake-signed-out.test.js" 'signed out'
node_cases "a look says started only for the goals still working when it ends, and a press that started nothing is not counted as taken (#3404)" "$root/console/test/wake.test.js" 'still working|ended with it|names the ones|keeps the check|started nothing|agents finished'
node_cases "the agent's sign-in is read before a look starts: a signed-out look starts no agent, says so, and stays said until the sign-in is back (#7378)" "$root/console/test/wake-sign-in.test.js" 'signed out|signed in again'
node_cases "a connected project beside a listened one joins the listener by itself, and a listener that went with the agent app is started again by the session's connection (#7361)" "$root/console/test/listen-neighbours.test.js" 'joins by itself|gains no project|ten minutes|closed and opened'
sc_dir=$(mktemp -d "${TMPDIR:-/tmp}/sc-XXXXXX"); mkdir -p "$sc_dir/p"
printf '3404\n3396\n' > "$sc_dir/goals.txt"
printf '#!/bin/sh\ncase "$1" in 3404) echo "taken: a live claim is held";; *) echo free;; esac\n' > "$sc_dir/claim.sh"
sc_git="$sc_dir/p"; git init -q "$sc_git" 2>/dev/null; git -C "$sc_git" -c user.name=t -c user.email=t@t commit -q --allow-empty -m x 2>/dev/null
git -C "$sc_git" worktree add -q "$sc_dir/wt" -b issue-3404-x 2>/dev/null
sc_out=$(cd "$sc_git" && STARTED_GOALS="$sc_dir/goals.txt" STARTED_CLAIM="$sc_dir/claim.sh" sh "$root/scripts/drive/started-check.sh")
eq "an issue with a claim and a worktree is live, one with neither is named" "live 3404|not live 3396: no claim is held on it|started-check: 1 of 2" "$(printf '%s' "$sc_out" | tr '\n' '|' | sed 's/|$//')"
# A claim and a worktree stay behind when the agent has ended, so a start needs a sign of its agent (#5486). The fake
# gh gives the issue's comments as the --jq filter leaves them; STARTED_NOW stands an hour later.
mkdir -p "$sc_dir/bin"; printf '#!/bin/sh\ncat "%s" 2>/dev/null\n' "$sc_dir/comments" > "$sc_dir/bin/gh"; chmod +x "$sc_dir/bin/gh"
printf '3404\n' > "$sc_dir/one.txt"; sc_now=$(date +%s); sc_later=$((sc_now + 3600))
sc_at() { (cd "$sc_git" && PATH="$sc_dir/bin:$PATH" CLAIM_HOLD_OFF=1 STARTED_NOW="$1" STARTED_GOALS="$sc_dir/one.txt" STARTED_CLAIM="$sc_dir/claim.sh" sh "$root/scripts/drive/started-check.sh" | head -n 1); }
: > "$sc_dir/comments"
eq "an agent just started, its worktree new, is live" "live 3404" "$(sc_at "$sc_now")"
eq "a claim and a worktree with a silent agent is not live" "not live 3404: nothing has been heard from its agent for 15 minutes" "$(sc_at "$sc_later")"
printf '%s\tClaim: a\n' "$((sc_later - 60))" > "$sc_dir/comments"
eq "an agent that claimed a minute ago is live" "live 3404" "$(sc_at "$sc_later")"
printf '%s\tClaim: a\n%s\tClaim released: a\n' "$((sc_later - 120))" "$((sc_later - 60))" > "$sc_dir/comments"
eq "an agent that left is not live" "not live 3404: its agent has left" "$(sc_at "$sc_later")"
: > "$sc_dir/comments"; printf 'x\n' > "$sc_dir/wt/bed.txt"; touch -t "$(date -d "@$((sc_later - 60))" +%Y%m%d%H%M.%S 2>/dev/null || date -r "$((sc_later - 60))" +%Y%m%d%H%M.%S)" "$sc_dir/wt/bed.txt"
eq "work changed in its worktree lately is a sign of it" "live 3404" "$(sc_at "$sc_later")"
eq "no goals left, nothing is said" "" "$(cd "$sc_git" && STARTED_GOALS="$sc_dir/none.txt" sh "$root/scripts/drive/started-check.sh")"
# An agent that finished has released its claim, and its work still counts (#6825).
printf '3396\n' > "$sc_dir/one.txt"
git -C "$sc_git" worktree add -q "$sc_dir/wt2" -b issue-3396-x 2>/dev/null
eq "an agent that left having only made its branch is named as before" "not live 3396: no claim is held on it" "$(sc_at "$sc_now")"
git -C "$sc_dir/wt2" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "Plant the herb bed" 2>/dev/null
eq "an agent that committed and released its claim is done" "done 3396" "$(sc_at "$sc_now")"
eq "a commit from before the look is not its work" "not live 3396: no claim is held on it" "$(STARTED_SINCE=$sc_later; export STARTED_SINCE; sc_at "$sc_now")"
printf '3404\n' > "$sc_dir/one.txt"
git -C "$sc_git" update-ref -m "update by push" refs/remotes/origin/issue-3404-x HEAD
printf '%s\tClaim: a\n%s\tClaim released: a\n' "$((sc_later - 120))" "$((sc_later - 60))" > "$sc_dir/comments"
eq "an agent that pushed its work and left is done" "done 3404" "$(sc_at "$sc_later")"
printf 'done\n' > "$sc_dir/comments"; printf '3500\n' > "$sc_dir/one.txt"
eq "an issue closed or waiting on the builder was worked, with no branch left" "done 3500" "$(sc_at "$sc_now")"
qc_dir=$(mktemp -d "${TMPDIR:-/tmp}/qc-XXXXXX"); mkdir -p "$qc_dir/bin"
printf '#!/bin/sh\necho real "$@"\n' > "$qc_dir/bin/gh"; chmod +x "$qc_dir/bin/gh"
qc_out=$(PATH="$qc_dir/bin:$PATH" SIPNSHIP_BUDGET_LOG="$qc_dir/log" sh -c ". '$root/templates/scripts/ci/queue/gh-count.sh'; queue_count_gh_begin '$qc_dir/q'; gh api repos/x/y/pulls; gh api rate_limit; gh pr list; gh --version")
eq "the queue's gh counts each call that reaches GitHub as the queue's, and passes every call on (#3396)" "2 4" "$(grep -c "^C.*queue$" "$qc_dir/log") $(printf '%s\n' "$qc_out" | grep -c '^real')"
qw_out=$(PATH="$qc_dir/bin:$PATH" SIPNSHIP_BUDGET_LOG="$qc_dir/log2" sh -c ". '$root/templates/scripts/ci/queue/gh-count.sh'; queue_count_gh_begin '$qc_dir/w' wake; gh api repos/x/y/pulls; gh pr list")
eq "a caller named wake is counted as wake, not as the queue (#3407)" "2 0" "$(grep -c "^C.*wake$" "$qc_dir/log2") $(grep -c "queue$" "$qc_dir/log2")"
rf_dir=$(mktemp -d "${TMPDIR:-/tmp}/rf-XXXXXX"); mkdir -p "$rf_dir/bin"
printf '#!/bin/sh\ncase "$2" in rate_limit) echo 9999999999;; *) echo "API rate limit exceeded" >&2; echo hit >> "$RF_HITS"; exit 1;; esac\n' > "$rf_dir/bin/gh"; chmod +x "$rf_dir/bin/gh"
rf_run() { PATH="$rf_dir/bin:$PATH" RF_HITS="$rf_dir/hits" SIPNSHIP_BUDGET_LOG="$rf_dir/log" sh -c ". '$root/templates/scripts/ci/queue/gh-count.sh'; queue_count_gh_begin '$rf_dir/q' wake; gh api repos/x/y/pulls; gh api repos/x/y/issues; gh pr list" 2>&1; }
rf_out=$(rf_run)
eq "a call refused for the rate limit writes the reset GitHub names, and later callers wait without calling (#3572)" "1 9999999999 2" "$(wc -l < "$rf_dir/hits" | tr -d ' ') $(cat "$rf_dir/gh-refused-until.txt") $(printf '%s\n' "$rf_out" | grep -c 'waiting until')"
eq "a second caller on the machine reads the mark and never calls" "1" "$(rf_run >/dev/null; wc -l < "$rf_dir/hits" | tr -d ' ')"
printf '1000\n' > "$rf_dir/gh-refused-until.txt"; rm -f "$rf_dir/hits"
eq "a mark whose reset has passed is ignored" "yes" "$(rf_run >/dev/null; [ -s "$rf_dir/hits" ] && echo yes || echo no)"
. "$root/hooks/scripts/budget-rest-lib.sh"
rf_hist=$(SIPNSHIP_BUDGET_LOG="$rf_dir/h2/log" sh -c ". '$root/hooks/scripts/budget-rest-lib.sh'; budget_refusal_mark 2000; budget_refusal_mark 1500; budget_refusal_until 1000; budget_refusal_until 2000; echo end")
eq "the lib's mark keeps the later reset, and reads nothing once the reset has passed" "2000 end" "$(printf '%s' "$rf_hist" | tr '\n' ' ' | sed 's/ $//')"
rf_gate=$(cd "$rf_dir" && mkdir -p g && cd g && printf '2000\n' > "$rf_dir/h2/gh-refused-until.txt" && SIPNSHIP_BUDGET_LOG="$rf_dir/h2/log" LOOK_GATE_NOW=1000 sh "$root/scripts/drive/look-gate.sh" check)
eq "the drive's look gate skips while a refusal stands, in one line" "skip: GitHub has refused this hour's calls" "$(printf '%s' "$rf_gate" | cut -c1-42)"
eq "the checks script and the board read count their own calls by name, each in the shipped copy (#3412)" "1 1 1" "$(grep -c 'queue_count_gh_begin "$pc_cdir" checks' "$root/templates/scripts/pr-checks.sh") $(grep -c 'queue_count_gh_begin "$bn_cdir" coordinator' "$root/hooks/scripts/board-now.sh") $(cmp -s "$root/templates/scripts/pr-checks.sh" "$root/../scripts/pr-checks.sh" && echo 1 || echo 0)"
pc2_dir=$(mktemp -d "${TMPDIR:-/tmp}/pc2-XXXXXX"); mkdir -p "$pc2_dir/bin" "$pc2_dir/scripts/ci/queue"
printf '#!/bin/sh\ncase "$2" in repos/*/pulls/*) echo abc123;; esac\nexit 0\n' > "$pc2_dir/bin/gh"; chmod +x "$pc2_dir/bin/gh"
cp "$root/templates/scripts/pr-checks.sh" "$root/templates/scripts/pr-lib.sh" "$pc2_dir/scripts/"; cp "$root/templates/scripts/ci/batch-lib.sh" "$pc2_dir/scripts/ci/"; cp "$root/templates/scripts/ci/queue/"* "$pc2_dir/scripts/ci/queue/"
(cd "$pc2_dir" && PATH="$pc2_dir/bin:$PATH" SIPNSHIP_BUDGET_LOG="$pc2_dir/log" sh scripts/pr-checks.sh 7 >/dev/null 2>&1)
eq "a run of the checks script leaves its calls in the tally as checks, more than one" "1" "$([ "$(grep -c '^C.*checks$' "$pc2_dir/log")" -ge 2 ] && echo 1 || echo 0)"
pw_hooks="$root/hooks/hooks.json"
eq "the connection is started at a session's start and kept at each turn's end" "2" "$(grep -c 'wake-start.sh' "$pw_hooks")"
pw_home=$(mktemp -d)
eq "a machine with no token starts nothing and says nothing" "0:" "$(printf '{"hook_event_name":"SessionStart","cwd":"%s"}' "$root" | SIPNSHIP_HOME="$pw_home" CLAUDE_PROJECT_DIR= sh "$root/hooks/scripts/wake-start.sh"; printf '%s:' "$?")$(ls "$pw_home")"
rm -rf "$pw_home"


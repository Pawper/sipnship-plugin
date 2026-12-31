section 'the API budget and one queue at a time'
eq "plenty left, no wait" "0" "$(rate_wait "4000	2000" 1000)"
eq "under the floor, wait until the reset" "600" "$(rate_wait "120	1600" 1000)"
eq "under the floor but the window has reset" "0" "$(rate_wait "120	900" 1000)"
eq "a custom floor" "0" "$(rate_wait "120	1600" 1000 100)"
eq "unknown budget, no wait" "0" "$(rate_wait '' 1000)"
eq "a reset a second away waits one second" "1" "$(rate_wait "0	1001" 1000)"
# #2513: a wait long enough to outlast the reset is never slept through while the drain holds its
# lock; a drain once did that for up to an hour, and nothing else could run (a scheduled trigger, or
# the one a landing or a push would send) until it woke, so a green change sat for two hours. A short
# wait still sleeps it out as before.
rg_now=$(date +%s)
rg1_out=$( ( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/rate-lib.sh"; flaky_dir=/tmp; log_file=/dev/null; rate_budget() { printf '100\t%s\n' "$((rg_now + 100))"; }; sleep() { echo "slept $1"; }; rate_guard ); echo "RC=$?")
eq "a short wait still sleeps it out, for the seconds rate_wait says" "yes
0" "$(printf '%s' "$rg1_out" | grep -Eq '^slept (99|100)$' && echo yes || echo no; printf '%s' "$rg1_out" | sed -n 's/^RC=//p')"
rg2_out=$( ( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/rate-lib.sh"; flaky_dir=/tmp; log_file=/dev/null; rate_budget() { printf '100\t%s\n' "$((rg_now + 1000))"; }; sleep() { echo "SLEPT-WRONGLY $1"; }; rate_guard ); echo "RC=$?")
eq "a wait past the cap ends the drain instead of sleeping through it, naming when it resumes" "yes
no
0" "$(printf '%s' "$rg2_out" | grep -qi 'ending this drain now' && echo yes || echo no; printf '%s' "$rg2_out" | grep -q 'SLEPT-WRONGLY' && echo yes || echo no; printf '%s' "$rg2_out" | sed -n 's/^RC=//p')"
eq "the cap is a setting, QUEUE_RATE_SLEEP_MAX, not a fixed number, in both the low-budget and the zero-budget guard" "2" "$(grep -c 'QUEUE_RATE_SLEEP_MAX:-300' "$root/templates/scripts/ci/queue/rate-lib.sh")"
eq "the project's copy of the budget guard is the plugin's shipped one" "same same" "$(cmp -s "$root/templates/scripts/ci/queue/state.sh" "$root/../scripts/ci/queue/state.sh" 2>/dev/null && echo same || { [ -f "$root/../scripts/ci/queue/state.sh" ] || echo same; }) $(cmp -s "$root/templates/scripts/ci/queue/rate-lib.sh" "$root/../scripts/ci/queue/rate-lib.sh" 2>/dev/null && echo same || { [ -f "$root/../scripts/ci/queue/rate-lib.sh" ] || echo same; })"
eq "a 403 for the rate limit is named" "yes" "$(rate_limit_hit 'HTTP 403: API rate limit exceeded for user ID 1 (https://api.github.com/repos/x/y/actions/runs)')"
eq "a secondary limit too" "yes" "$(rate_limit_hit 'You have exceeded a secondary rate limit')"
eq "another error is not" "no" "$(rate_limit_hit 'HTTP 404: Not Found')"
eq "no error is not" "no" "$(rate_limit_hit '')"
eq "a running drain refuses a second queue" "a --drain started 12 minute(s) ago is still running (pid 4242)" "$(queue_lock_reason "4242	1000	--drain" 1720 yes)"
eq "a running queue's status" "running: a --drain started 12 minute(s) ago is still running (pid 4242); last line: 10:02 merged #51" "$(queue_status "a --drain started 12 minute(s) ago is still running (pid 4242)" "10:02 merged #51")"
eq "an idle queue's status" "idle; last line: 10:05 queue done (exit 0); lock released" "$(queue_status "" "10:05 queue done (exit 0); lock released")"
eq "idle with no log yet" "idle" "$(queue_status "" "")"
eq "the queue's last word goes to the log after the lock" "yes" "$(grep -q 'queue done (exit \$qe_rc); lock released' "$mq_all" && grep -c 'echo "queue done' "$mq_all" | awk '{ print ($1 == 1) ? "yes" : "no: " $1 }')"
ql_say() { ( . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh"; . "$root/templates/scripts/ci/queue/landed.sh"; flaky_dir=$(mktemp -d); log_file=$flaky_dir/log; have_lock=yes; mode=serial; unlock() { :; }; publish_now() { :; }; landed_mark 48; trap queue_exit EXIT; exit "$1" ) 2>/dev/null | tail -n 1; }
eq "a run's last line names what it landed, and also when it ends with a failure (#6912)" "queue done; landed #48|queue stopped (exit 1); landed #48" "$(ql_say 0)|$(ql_say 1)"
eq "prose in a quoted body is not a merge" "" "$(batch_merge_reason "printf 'Run merge-queue.sh 1 2 3 4 5 or --force' > .scratch/issue.md && gh api repos/{owner}/{repo}/issues -f title=t -F body=@.scratch/issue.md")"
eq "the real invocation beside the prose still counts" "3" "$(batch_merge_reason "echo 'merge-queue.sh is fine' && sh scripts/ci/merge-queue.sh 1 2 3")"
eq "a quoted gh pr merge is prose" "" "$(direct_merge_reason "printf 'never run gh pr merge 12' >> notes.md")"
eq "the pull request template shows both parity forms" "2" "$(grep -c '^Parity: ' "$root/templates/.github/pull_request_template.md")"
eq "CI diffs a pull request from current main, the merge ref's first parent" "1 1" "$(grep -c "BASE: \${{ github.event_name == 'pull_request' && 'HEAD^1' || github.event.before }}" "$root/templates/.github/workflows/ci.yml") $(grep -c 'first=$(git rev-parse "$head^1")' "$root/templates/scripts/ci/design-check-shell.sh")"
gen_cfg_t='# built output
packages/core/*
rebuild: ./gradlew :core:jsPackage
'
eq "the generated globs" "packages/core/*" "$(generated_globs "$gen_cfg_t")"
eq "the rebuild command" "./gradlew :core:jsPackage" "$(rebuild_command "$gen_cfg_t")"
eq "a conflict only in generated files" "yes" "$(generated_only "$(printf 'packages/core/index.js\npackages/core/types.d.ts')" "$gen_cfg_t")"
eq "a conflict that reaches source is not" "no" "$(generated_only "$(printf 'packages/core/index.js\nandroid/core/src/Core.kt')" "$gen_cfg_t")"
eq "no list, never generated-only" "no" "$(generated_only 'packages/core/index.js' '# nothing listed')"
eq "no files, not generated-only" "no" "$(generated_only '' "$gen_cfg_t")"
eq "the drop line says when a rebuild would have done" "conflicts with main in packages/core/index.js; generated only: a rebuild on the batch would resolve this; resolve it on the branch, then queue it again" "$(conflict_line 'packages/core/index.js' generated)"
eq "the conflict comment too" "1" "$(conflict_notice 'packages/core/index.js' main generated | grep -c 'generated build output')"
eq "a plain conflict comment says nothing of it" "0" "$(conflict_notice 'src/a.ts' main | grep -c 'generated build output')"
eq "the batch takes either side of generated files and rebuilds" "1 1" "$(grep -c 'merge -q --no-ff --no-edit -X theirs' "$mq_all") $(grep -c 'rb=$(rebuild_command "$gen_cfg")' "$mq_all")"
eq "a lock whose process is gone is free" "" "$(queue_lock_reason "4242	1000	--drain" 1720 no)"
eq "a lock older than three hours is free" "" "$(queue_lock_reason "4242	1000	--batch" 20000 yes)"
eq "no lock is free" "" "$(queue_lock_reason '' 1720 yes)"
eq "a Queue drain in progress on GitHub refuses a local queue" "the Queue drain on GitHub started 12 minute(s) ago is still running (run 77)" "$(remote_drain_reason "77	in_progress	1000" 1720)"
eq "a queued Queue drain says queued" "the Queue drain on GitHub started 3 minute(s) ago is queued (run 78)" "$(remote_drain_reason "78	queued	1540" 1720)"
eq "no Queue drain runs is free" "" "$(remote_drain_reason '' 1720)"
eq "a drain inside its budget does its full end" "no" "$(drain_over_budget 1000 1600 25)"
eq "a drain at its budget leaves the slow end to the next" "yes" "$(drain_over_budget 1000 2500 25)"
eq "a drain past its budget leaves the slow end to the next" "yes" "$(drain_over_budget 1000 3040 25)"
qd_wf="$root/templates/.github/workflows/queue-drain.yml"
eq "a red or cancelled pull request run starts no drain, on either job" "2" "$(grep -c "workflow_run.conclusion == 'success'" "$qd_wf")"
eq "the lock asks GitHub only outside Actions" "1 1" "$(grep -c 'queue-drain.yml/runs?per_page=5' "$mq_all") $(grep -c '\[ -z "\$why" \] && \[ -z "\${GITHUB_ACTIONS:-}" \]' "$mq_all")"

# One queue per repository: a lock ref on GitHub that every queue sees, in two checkouts of the rooftop-garden app.
rl=$(mktemp -d); mkdir -p "$rl/bin" "$rl/a" "$rl/b"
( cd "$rl/a" && git init -q . && git -c user.email=maya@example.com -c user.name=Maya commit -q --allow-empty -m "plant the beds" && git update-ref refs/remotes/origin/main HEAD ) >/dev/null 2>&1
( cd "$rl/b" && git init -q . && git -c user.email=maya@example.com -c user.name=Maya commit -q --allow-empty -m "plant the beds" && git update-ref refs/remotes/origin/main HEAD ) >/dev/null 2>&1
cat > "$rl/bin/gh" <<'GH'
#!/bin/sh
msg=""; for a in "$@"; do case "$a" in message=*) msg=${a#message=} ;; sha=*) rsha=${a#sha=} ;; esac; done
case "$*" in
  *"-X POST"*"git/commits"*) s="c$$$(date +%s)$RANDOM"; printf '%s' "$msg" > "$RL_DIR/commit-$s"; echo "$s" ;;
  *"-X POST"*"git/refs"*"ref=refs/queue/owed"*) echo "$rsha" > "$RL_DIR/owed" ;;
  *"-X POST"*"git/refs"*) if [ -f "$RL_DIR/ref" ]; then echo "HTTP 422: Reference already exists" >&2; exit 1; fi; echo "$rsha" > "$RL_DIR/ref" ;;
  *"-X PATCH"*"git/refs/queue/lock"*) [ -f "$RL_DIR/ref" ] || exit 1; echo "$rsha" > "$RL_DIR/ref" ;;
  *"-X DELETE"*"git/refs/queue/lock"*) rm -f "$RL_DIR/ref" ;;
  *"-X DELETE"*"git/refs/queue/owed"*) rm -f "$RL_DIR/owed" ;;
  *"git/ref/queue/owed"*) [ -f "$RL_DIR/owed" ] && cat "$RL_DIR/owed" || exit 1 ;;
  *"-X POST"*"dispatches"*) echo "dispatch $*" >> "$RL_DIR/said" ;;
  *"-X POST"*"/comments"*) for a in "$@"; do case "$a" in body=@*) echo "comment $(cat "${a#body=@}" 2>/dev/null)" >> "$RL_DIR/said" ;; body=*) echo "comment ${a#body=}" >> "$RL_DIR/said" ;; esac; done ;;
  *"issues?labels=queue"*) echo 7 ;;
  *"actions/runs/"*) echo "${RL_RUN_STATUS:-in_progress}" ;;
  *"git/ref/queue/lock"*) [ -f "$RL_DIR/ref" ] && cat "$RL_DIR/ref" || exit 1 ;;
  *"git/commits/"*) cat "$RL_DIR/commit-${1##*/}" 2>/dev/null || for a in "$@"; do case "$a" in */git/commits/*) cat "$RL_DIR/commit-${a##*/}" ;; esac; done ;;
esac
exit 0
GH
chmod +x "$rl/bin/gh"
cat > "$rl/take.sh" <<RLS
#!/bin/sh
here="$root/templates/scripts/ci"
. "\$here/lib.sh"
for rl_f in "\$here"/queue/rules-*.sh; do . "\$rl_f"; done
. "\$here/queue/state.sh"; . "\$here/queue/lock.sh"
tab=\$(printf '\t'); flaky_dir="\$PWD/q"; mkdir -p "\$flaky_dir"; log_file="\$flaky_dir/log"; gh_err="\$flaky_dir/gh.err"; lock_file="\$flaky_dir/lock"
have_lock=no; base=main; mode=\${TAKE_MODE:-drain}; QUEUE_LOCKED=""
take_lock
echo "took the lock"
trap - EXIT
RLS
rl_take() { ( cd "$rl/$1" && PATH="$rl/bin:$PATH" RL_DIR="$rl" GITHUB_ACTIONS= QUEUE_LOCK_BEAT=0 sh "$rl/take.sh" 2>&1 ); }
rl_a=$(rl_take a)
eq "the first drain takes the lock" "took the lock" "$rl_a"
eq "the lock is one ref, held by a commit that names the drain" "1 1" "$(ls "$rl"/commit-* | wc -l | tr -d ' ') $(grep -c 'queue lock: --drain pid' "$rl"/commit-*)"
rl_b=$(rl_take b)
eq "a second drain in another checkout is refused, naming the first" "yes" "$(case "$rl_b" in "Another queue is running: a --drain started 0 minute(s) ago is still running (pid "*") on "*". Your request is kept: "*"a drain starts the moment that queue ends"*) echo yes ;; *) echo "no: $rl_b" ;; esac)"
eq "and never takes the lock, nor its own file lock" "no" "$([ -f "$rl/b/q/lock" ] && echo yes || echo no)"
# A drain GitHub starts because a CI run ended finds the queue that waited for that run: it ends as passed, with one plain line.

rl_gh=$( cd "$rl/b"; PATH="$rl/bin:$PATH" RL_DIR="$rl" GITHUB_ACTIONS=true GITHUB_EVENT_NAME=workflow_run sh "$rl/take.sh" 2>&1; echo "exit $?" )
eq "a drain GitHub started for a finished run ends passed, with one plain line naming the drain" "yes" "$(case "$rl_gh" in "Another queue is already at work (a drain started 0 minute(s) ago is still running"*"); nothing for this run to do. Your request is kept: "*"exit 0") echo yes ;; *) echo "no: $rl_gh" ;; esac)"
eq "and that line holds no flag and no process number" "no" "$(case "$rl_gh" in *"--"*|*"pid"*) echo yes ;; *) echo no ;; esac)"
# A queue run that meets a landing of one change ends quietly too, whatever started it (a drain asked for, the drive's run).
rl2=$(mktemp -d); mkdir -p "$rl2/a" "$rl2/b"
( cd "$rl2/a" && git init -q . && git -c user.email=maya@example.com -c user.name=Maya commit -q --allow-empty -m "plant the beds" && git update-ref refs/remotes/origin/main HEAD ) >/dev/null 2>&1
( cd "$rl2/b" && git init -q . && git -c user.email=maya@example.com -c user.name=Maya commit -q --allow-empty -m "plant the beds" && git update-ref refs/remotes/origin/main HEAD ) >/dev/null 2>&1
( cd "$rl2/a" && PATH="$rl/bin:$PATH" RL_DIR="$rl2" GITHUB_ACTIONS= QUEUE_LOCK_BEAT=0 TAKE_MODE=serial sh "$rl/take.sh" >/dev/null 2>&1 )
rl_sr=$( cd "$rl2/b"; PATH="$rl/bin:$PATH" RL_DIR="$rl2" GITHUB_ACTIONS=true GITHUB_EVENT_NAME=workflow_dispatch sh "$rl/take.sh" 2>&1; echo "exit $?" )
eq "a queue run on GitHub that meets a landing of one change ends 0 with one plain line" "yes" "$(case "$rl_sr" in "Another queue is already at work (a landing of one change started 0 minute(s) ago is still running"*"); nothing for this run to do. Your request is kept: "*"exit 0") echo yes ;; *) echo "no: $rl_sr" ;; esac)"
eq "and the line holds no flag and no process number" "no" "$(case "$rl_sr" in *"--"*|*"pid"*) echo yes ;; *) echo no ;; esac)"
rl_srh=$( cd "$rl2/b"; PATH="$rl/bin:$PATH" RL_DIR="$rl2" GITHUB_ACTIONS= sh "$rl/take.sh" 2>&1; echo "exit $?" )
eq "the same landing met by a drain run by hand still ends with exit 1" "exit 1" "$(printf '%s' "$rl_srh" | tail -n 1)"
rm -rf "$rl2"
rl_hand=$( cd "$rl/b"; PATH="$rl/bin:$PATH" RL_DIR="$rl" GITHUB_ACTIONS= sh "$rl/take.sh" 2>&1; echo "exit $?" )
eq "the same refusal in a drain run by hand still ends with exit 1" "exit 1" "$(printf '%s' "$rl_hand" | tail -n 1)"
# The same checkout's drain that died leaves a lock nobody holds: it is taken over.
rl_a2=$(rl_take a)
eq "a lock whose process is gone, in the checkout that wrote it, is taken over" "yes" "$(case "$rl_a2" in *"Taking over a queue lock on GitHub whose holder is gone"*"took the lock") echo yes ;; *) echo "no: $rl_a2" ;; esac)"
# An old lock from another machine is stale after three hours.
rl_old=$(printf 'queue lock: --batch pid 4242 host GARDEN-PC run - dir 1 at 1000')
printf '%s' "$rl_old" > "$rl/commit-old"; echo old > "$rl/ref"
eq "a lock older than three hours is taken over, whoever held it" "yes" "$(rl_b=$(rl_take b); case "$rl_b" in *"Taking over"*"took the lock") echo yes ;; *) echo "no: $rl_b" ;; esac)"
eq "the holder's words read as the file lock's do" "a --drain started 12 minute(s) ago is still running (pid 4242) on GARDEN-PC, Queue drain run 77" "$(. "$root/templates/scripts/ci/queue/rules-drain.sh"; . "$root/templates/scripts/ci/queue/lock.sh"; remote_lock_reason "$(remote_lock_message drain 4242 GARDEN-PC 77 1 1000)" 1720 yes)"
eq "a finished Queue drain run is no holder" "" "$(. "$root/templates/scripts/ci/queue/rules-drain.sh"; . "$root/templates/scripts/ci/queue/lock.sh"; remote_lock_reason "$(remote_lock_message drain 4242 GARDEN-PC 77 1 1000)" 1720 no)"
rm -f "$rl/owed"
eq "the lock is released only by the queue that holds it" "gone kept" "$(cd "$rl/a" && . "$root/templates/scripts/ci/queue/state.sh"; . "$root/templates/scripts/ci/queue/main-run.sh" && . "$root/templates/scripts/ci/queue/lock.sh" && PATH="$rl/bin:$PATH" RL_DIR="$rl" && export PATH RL_DIR && { echo mine > "$rl/ref"; remote_lock_sha=mine; remote_lock_release; [ -f "$rl/ref" ] && printf 'kept' || printf 'gone'; echo theirs > "$rl/ref"; remote_lock_sha=mine; remote_lock_release; printf ' '; [ -f "$rl/ref" ] && printf 'kept' || printf 'gone'; })"
eq "the merge queue and its unlock load and release it" "1 1 1" "$(grep -c 'queue/lock.sh' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'remote_lock_take' "$root/templates/scripts/ci/queue/state.sh") $(grep -c 'remote_lock_release' "$root/templates/scripts/ci/queue/state.sh")"
# A lock a crash left behind ends at the drain's own bound, not three hours later.
rl_msg=$(. "$root/templates/scripts/ci/queue/lock.sh"; remote_lock_message drain 4242 GARDEN-PC - 1 1000)
eq "another machine's lock still blocks inside the drain's bound plus a margin" "yes" "$(. "$root/templates/scripts/ci/queue/rules-drain.sh"; . "$root/templates/scripts/ci/queue/lock.sh"; [ -n "$(remote_lock_reason "$rl_msg" $((1000 + 100 * 60)) yes)" ] && echo yes || echo no)"
eq "and ends past it (ninety minutes and thirty more by default)" "yes" "$(. "$root/templates/scripts/ci/queue/rules-drain.sh"; . "$root/templates/scripts/ci/queue/lock.sh"; [ -z "$(remote_lock_reason "$rl_msg" $((1000 + 130 * 60)) yes)" ] && echo yes || echo no)"
eq "a drain bounded at twenty-five minutes leaves a lock for under an hour" "yes" "$(. "$root/templates/scripts/ci/queue/rules-drain.sh"; . "$root/templates/scripts/ci/queue/lock.sh"; QUEUE_DRAIN_MINUTES=25; [ -z "$(remote_lock_reason "$rl_msg" $((1000 + 60 * 60)) yes)" ] && echo yes || echo no)"
rl_run=$(. "$root/templates/scripts/ci/queue/lock.sh"; remote_lock_message drain 4242 GARDEN-PC 77 1 1000)
eq "a lock held by a GitHub run that has completed is dead" "no" "$(. "$root/templates/scripts/ci/queue/lock.sh"; PATH="$rl/bin:$PATH" RL_DIR="$rl" RL_RUN_STATUS=completed remote_lock_alive "$rl_run")"
eq "a lock held by a GitHub run still going is alive" "yes" "$(. "$root/templates/scripts/ci/queue/lock.sh"; PATH="$rl/bin:$PATH" RL_DIR="$rl" RL_RUN_STATUS=in_progress remote_lock_alive "$rl_run")"
eq "the refusal names the bound, not three hours" "0" "$(grep -c 'after three hours' "$root/templates/scripts/ci/queue/lock.sh")"
# A holder outside GitHub's runs beats: its lock is renewed while it lives, and
# one whose beat stopped is taken over within a minute, whatever the lock's age.
. "$root/templates/scripts/ci/queue/lock.sh"
rl_beat=$(remote_lock_message drain 4242 GARDEN-PC - 1 1000 1000)
eq "a lock that beats says when it last did" "queue lock: --drain pid 4242 host GARDEN-PC run - dir 1 at 1000 beat 1000" "$rl_beat"
eq "a holder that beat half a minute ago is alive" "yes" "$([ -n "$(. "$root/templates/scripts/ci/queue/rules-drain.sh"; remote_lock_reason "$rl_beat" 1030 yes)" ] && echo yes || echo no)"
eq "a holder whose beat stopped over a minute ago is gone, though its lock is young" "" "$(. "$root/templates/scripts/ci/queue/rules-drain.sh"; remote_lock_reason "$rl_beat" 1061 yes)"
eq "a run on GitHub writes no beat: its own status says when it ends" "" "$(remote_lock_field "$(remote_lock_message drain 4242 GARDEN-PC 77 1 1000)" beat)"
rm -f "$rl/ref" "$rl/owed" "$rl/said" "$rl"/commit-*; rm -rf "$rl/a/q" "$rl/b/q"
cat > "$rl/hold.sh" <<RLH
#!/bin/sh
here="$root/templates/scripts/ci"
. "\$here/lib.sh"
for rl_f in "\$here"/queue/rules-*.sh; do . "\$rl_f"; done
. "\$here/queue/state.sh"; . "\$here/queue/lock.sh"
tab=\$(printf '\t'); flaky_dir="\$PWD/q"; mkdir -p "\$flaky_dir"; log_file="\$flaky_dir/log"; gh_err="\$flaky_dir/gh.err"; lock_file="\$flaky_dir/lock"
have_lock=no; base=main; mode=\${TAKE_MODE:-drain}; QUEUE_LOCKED=""
take_lock
trap - EXIT
if [ -n "\${RL_GO:-}" ]; then rl_i=0; while [ ! -f "\$RL_GO" ] && [ "\$rl_i" -lt 60 ]; do sleep 1; rl_i=\$((rl_i + 1)); done; else sleep "\${RL_HOLD:-3}"; fi
[ -n "\${RL_RELEASE:-}" ] && { remote_lock_release; echo released; }
exit 0
RLH
rl_hold() { ( cd "$rl/$1" && PATH="$rl/bin:$PATH" RL_DIR="$rl" GITHUB_ACTIONS= GITHUB_RUN_ID= QUEUE_LOCK_BEAT=1 sh "$rl/hold.sh" >/dev/null 2>&1 ); }
rl_first=""
RL_HOLD=3 rl_hold a
eq "a holder that lives renews its lock: each beat is a new commit naming the time" "yes" "$(n=$(grep -l ' beat ' "$rl"/commit-* 2>/dev/null | wc -l | tr -d ' '); [ "$n" -ge 2 ] && echo yes || echo "no: $n beats")"
sleep 3
rl_dead=$(cd "$rl/b" && PATH="$rl/bin:$PATH" RL_DIR="$rl" GITHUB_ACTIONS= QUEUE_LOCK_BEAT=0 QUEUE_LOCK_BEAT_STALE=2 sh "$rl/take.sh" 2>&1)
eq "a holder that died is taken over at once, not after the drain's bound" "yes" "$(case "$rl_dead" in *"Taking over a queue lock on GitHub whose holder is gone"*"took the lock") echo yes ;; *) echo "no: $rl_dead" ;; esac)"
eq "the takeover is said on the Queue tab" "1" "$(grep -c 'stopped without finishing; this one took its place' "$rl/b/q/notice.tsv")"
eq "and on the Merge queue issue, once" "1" "$(grep -c '^comment A queue run (--drain' "$rl/said")"
# A queue turned away is kept: it leaves its ask, and the holder starts the next drain as it lets go.
rm -f "$rl/ref" "$rl/owed" "$rl/said"; rm -rf "$rl/a/q" "$rl/b/q"
mkdir -p "$rl/a/.github/workflows" && : > "$rl/a/.github/workflows/queue-drain.yml"
rm -f "$rl/go"
( RL_GO="$rl/go" RL_RELEASE=yes; export RL_GO RL_RELEASE; rl_hold a ) &
rl_hp=$!
rl_i=0; while [ ! -f "$rl/ref" ] && [ "$rl_i" -lt 60 ]; do sleep 1; rl_i=$((rl_i + 1)); done
rl_kept=$(cd "$rl/b" && PATH="$rl/bin:$PATH" RL_DIR="$rl" GITHUB_ACTIONS= QUEUE_LOCK_BEAT=0 prs=48 sh "$rl/take.sh" 2>&1)
eq "a queue turned away hears its request is kept" "1" "$(printf '%s\n' "$rl_kept" | grep -c 'Your request is kept: .*a drain starts the moment that queue ends')"
eq "and leaves its ask on GitHub" "yes" "$([ -f "$rl/owed" ] && echo yes || echo no)"
: > "$rl/go"
wait "$rl_hp" 2>/dev/null
eq "the holder, letting go, starts the next drain and clears the ask" "1 no" "$(grep -c '^dispatch .*queue-drain.yml/dispatches' "$rl/said" 2>/dev/null) $([ -f "$rl/owed" ] && echo yes || echo no)"
eq "a GitHub drain turned away by a queue in a terminal leaves its ask too" "1" "$(grep -c 'remote_lock_owe' "$root/templates/scripts/ci/queue/lock.sh" | awk '{ print ($1 >= 2) ? 1 : 0 }')"
eq "a local queue turned away by a running drain on GitHub leaves its ask" "1" "$(grep -c 'remote_lock_owe; queue_busy_say "$why"' "$root/templates/scripts/ci/queue/state.sh")"
# Asking for one lands one (#6912): with others green, --serial takes only what it was given, and names the others.
sb_out=$(. "$root/templates/scripts/ci/queue/serial.sh"; say() { printf 'say %s\n' "$*"; }; queue_notice() { printf 'notice %s\n' "$*"; }; sh() { printf 'run %s\n' "$*"; }; gitb() { :; }; ready_others() { printf '50 51 '; }; serial_one() { printf 'one %s\n' "$1"; }; serial_unproven_batch() { :; }; main_gate_now() { :; }; deploy_if_due() { :; }; prs=48; base=main; because=""; QUEUE_IN_DRAIN=""; log_file=/dev/null; queue_serial)
eq "asking for one lands one, however many others are green" "one 48 0" "$(printf '%s\n' "$sb_out" | grep '^one ') $(printf '%s\n' "$sb_out" | grep -c '^run ')"
eq "and the others are named in the log and on the Queue tab as left where they are" "2" "$(printf '%s\n' "$sb_out" | grep -c 'Landing only #48, as asked. Also green and left where they are: #50 #51; a drain (--drain) lands them.')"
eq "the Queue tab's sentence leads with the queue's notice" "1" "$(grep -c 'notice.tsv' "$root/templates/scripts/ci/publish-state.sh")"
# A batch whose member landed meanwhile is closed, never merged a second time.
bm_dir=$(mktemp -d); mkdir -p "$bm_dir/bin"
cat > "$bm_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"pulls/41"*) echo "open false" ;;
  *"pulls/42"*) echo "closed true" ;;
  *) : ;;
esac
GH
chmod +x "$bm_dir/bin/gh"
eq "a batch whose members are all open goes on" "0" "$(. "$root/templates/scripts/ci/queue/lock.sh"; close_pr() { echo "closed $1"; }; PATH="$bm_dir/bin:$PATH"; batch_members_open 9 "$(printf '41\tbeds\n')"; echo $?)"
eq "the batch checks its members just before it merges" "1" "$(grep -c 'wait_quiet_main batch; batch_members_open' "$root/templates/scripts/ci/queue/batch.sh")"
eq "a batch closed before its merge says so on each member, so the drain can give the reason" "$(printf '#41 left for later: the batch was closed before it could be merged, because a pull request in it changed meanwhile; it is built into the next batch\n#42 left for later: the batch was closed before it could be merged, because a pull request in it changed meanwhile; it is built into the next batch')" "$(. "$root/templates/scripts/ci/queue/rules-batch.sh"; batch_closed_lines "$(printf '41\tbeds\n42\twater\n')")"
eq "the batch gives those lines before it ends" "1" "$(grep -c 'batch_members_open "\$batch_pr" "\$carried" || { batch_closed_lines' "$root/templates/scripts/ci/queue/batch.sh")"
eq "the drain reads a pull request's labels and body with a separator that is not whitespace, so no labels never hides a hold line" "1 0" "$(grep -cF 'printf '"'"'\037'"'"')" read -r h_num h_labels h_body' "$root/templates/scripts/ci/queue/held.sh") $(grep -cF 'IFS="$tab" read -r h_num' "$root/templates/scripts/ci/queue/held.sh")"
rm -f "$rl/ref"; ( cd "$rl/b" && git update-ref -d refs/remotes/origin/main )
eq "a queue with nothing to anchor the lock on goes on with its own lock" "yes" "$(rl_c=$(rl_take b); case "$rl_c" in *"going on with this machine's lock alone"*"took the lock") echo yes ;; *) echo "no: $rl_c" ;; esac)"
eq "a batch with a member that landed is closed and not merged" "$(printf "closed 9
rc 1")" "$(. "$root/templates/scripts/ci/queue/lock.sh"; close_pr() { echo "closed $1"; }; PATH="$bm_dir/bin:$PATH"; batch_members_open 9 "$(printf '41\tbeds\n42\twater\n')"; echo "rc $?")"


# Sourced by run.sh's "check-runs and mergeable_state through REST" block, after the rush tests: the three ways to
# rush (queue/rules-rush.sh, queue/rush-levels.sh). Every helper is called the way the queue calls it, x=$(f ...) or
# as a step, inside a subshell with set -e on, and the subshell's own exit status is checked: a helper that ended
# non-zero on an ordinary empty answer once stopped every batch. GitHub is a stub that writes down each call and
# answers a 5xx (a non-zero end) for any call matching a line of fail.txt (reads) or wfail.txt (writes), so "nothing
# rushed costs nothing" is counted, and every read and write the rush makes is also tried failing.
rv_q=${RV_Q:-"$root/templates/scripts/ci/queue"}
rv_src() { . "$rv_q/rules-rush.sh"; . "$rv_q/rush.sh"; . "$rv_q/rush-levels.sh"; }
rv_dir=$(mktemp -d)
rv_failing() { [ -s "$2" ] || return 1; while IFS= read -r rv_p; do [ -n "$rv_p" ] || continue; case "$1" in *"$rv_p"*) return 0 ;; esac; done < "$2"; return 1; }
# The stub: one canned answer a call. PR 48 and 52 are rushed in the cases below, PR 51 an ordinary change in its
# checks, 900 the batch's own pull request. A change's branch is branch-N and its head shaN.
rv_stub() {
  flaky_dir=$rv_dir/q; mkdir -p "$flaky_dir"; base=main; tab=$(printf '\t')
  gh() {
    printf '%s\n' "$*" >> "$rv_dir/gh.calls"
    if rv_failing "$*" "$rv_dir/fail.txt"; then echo "HTTP 502: Bad Gateway" >&2; return 1; fi
    case "$*" in
      *matching-refs/queue/paused-*) { cat "$rv_dir/refs.txt" 2>/dev/null || true; } | cut -f1 | grep 'paused-' || true ;;
      *matching-refs/queue/*) cat "$rv_dir/refs.txt" 2>/dev/null || true ;;
      *actions/runners*) cat "$rv_dir/runners" 2>/dev/null || printf '1\tgarden-1\tonline\tself-hosted\ttrue\n2\tgarden-2\toffline\tself-hosted\tfalse\n' ;; # id, name, status, labels, busy: what build_runners asks GitHub for
      *"commits/main "*) echo base-sha ;;
      *commits/sha48/check-runs*) cat "$rv_dir/queued48" 2>/dev/null || true ;;
      *commits/sha900/check-runs*) cat "$rv_dir/queued900" 2>/dev/null || true ;;
      *workflows/deploy.yml/runs*) cat "$rv_dir/deploy" 2>/dev/null || true ;;
      *"runs?status=in_progress"*) cat "$rv_dir/running" 2>/dev/null || printf '701\tin_progress\tpull_request\tbranch-51\t51\tsha51\n702\tin_progress\tpull_request\tbranch-48\t48\tsha48\n' ;;
      *"pulls?state=open"*) : ;;
      *"/pulls/"*"head.ref"*) rv_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); printf '%s\tbranch-%s\tsha%s\n' "$(cat "$rv_dir/state-$rv_n" 2>/dev/null || echo open)" "$rv_n" "$rv_n" ;;
      *"/pulls/48 "*) echo sha48 ;;
      *"/pulls/51 "*) echo sha51 ;;
      *"/pulls/900 "*) echo sha900 ;;
      *"runs?branch=branch-51"*) printf '701\tsha51\tcompleted\tcancelled\n' ;;
      *"runs?branch=branch-48"*) printf '702\tsha48\tcompleted\tcancelled\n' ;;
    esac
    return 0
  }
  gh_write() { printf '%s\n' "$*" >> "$rv_dir/write.calls"; if rv_failing "$*" "$rv_dir/wfail.txt"; then return 1; fi; return 0; }
  say() { printf '%s\n' "$*" >> "$rv_dir/said"; }
  iso_utc() { echo 2026-12-03T20:00:00Z; }
  gitb() { echo "main-sha	refs/heads/main"; }
}
rv_reset() { rm -rf "$rv_dir/q" "$rv_dir"/*.calls "$rv_dir/said" "$rv_dir/refs.txt" "$rv_dir/queued48" "$rv_dir/queued900" "$rv_dir/fail.txt" "$rv_dir/wfail.txt" "$rv_dir/runners" "$rv_dir/deploy" "$rv_dir/running" "$rv_dir"/state-*; mkdir -p "$rv_dir/q"; }
rv_count() { awk 'END { print NR + 0 }' "$rv_dir/$1" 2>/dev/null || echo 0; }
rv_has() { [ -f "$rv_dir/$2" ] || { echo 0; return 0; }; grep -c -F -- "$1" "$rv_dir/$2" || true; }
# rv_run CODE: CODE inside a subshell with set -e, the queue's way; prints the subshell's exit status. Never on the left of || or &&, where a shell ignores set -e.
rv_run() { (set -e; rv_src; rv_stub; QUEUE_DRAIN_DEADLINE=${RV_DRAIN:-1}; eval "$1") >/dev/null 2>"$rv_dir/stderr"; echo "$?"; }
rv_old() { echo $(( $(date +%s) - ${1:-120} )); }
# The pure rules, each on empty input under set -e.
eq "every rule ends 0 on empty input, under set -e" "survived 0 go resume" "$( (set -e; a=$(rush_next_order "" ""); b=$(rush_count ""); c=$(rush_front "" ""); d=$(rush_only_of "" ""); e=$(rush_group_step "" "" "" ""); f=$(rush_paused_rows ""); g=$(rush_resume_step "" "" "" ""); echo "survived$a$c$d$f $b $e $g") 2>&1)"
eq "Land next requests in the order asked, each once, an answered one left out" "52 60" "$(set -e; x=$(rush_next_order "$(printf '91\tland-next\t52\tmaya\t\n92\tland-now\t48\tmaya\t\n93\tland-next\t60\tmaya\t\n94\tland-next\t52\tmaya\t\n95\tland-next\t61\tmaya\t')" "95"); echo $x)"
eq "rush_count counts numbers, on one line or several" "0 2 3" "$(set -e; echo "$(rush_count "") $(rush_count "48 52") $(rush_count "$(printf '48\n52\n60')")")"
eq "Land next goes to the front of the pick, in the order asked; the rest keep theirs" "52 48 50 53" "$(set -e; x=$(rush_front "$(printf '50\n48\n52\n53')" "52 48 70"); echo $x)"
eq "nothing rushed: the pick as it was" "50 48 52" "$(set -e; x=$(rush_front "$(printf '50\n48\n52')" ""); echo $x)"
eq "a rushed change not in the pick is not added to it" "50 48" "$(set -e; x=$(rush_front "$(printf '50\n48')" "70"); echo $x)"
rv_ten=$(printf '%s\n' 51 52 53 54 55 56 57 58 59 60)
eq "ten changes that all touch the same shared file, one rushed: it goes first and all ten stay in the pick" "57 51 52 53 54 55 56 58 59 60" "$(set -e; x=$(rush_front "$rv_ten" "57"); echo $x)"
eq "and with none rushed, the ten keep their order" "51 52 53 54 55 56 57 58 59 60" "$(set -e; x=$(rush_front "$rv_ten" ""); echo $x)"
eq "Land now on several keeps only the rushed ones, in the order asked" "52 48" "$(set -e; x=$(rush_only_of "$(printf '50\n48\n52')" "52 48"); echo $x)"
rv_open=$(printf '48\tfalse\tMERGEABLE\tgreen\tmain\n52\tfalse\tMERGEABLE\tpending\tmain\n60\tfalse\tCONFLICTING\tpending\tmain\n')
eq "Land now on one change never waits for another" "go" "$(set -e; rush_group_step "$rv_open" "48" 1000 1100)"
eq "Land now on several waits while one of them is still in its checks" "wait" "$(set -e; rush_group_step "$rv_open" "48 52" 1000 1100)"
eq "and not past the bound: then the green ones go" "go" "$(set -e; rush_group_step "$rv_open" "48 52" 1000 3000 20)"
eq "a clash is not waited for" "go" "$(set -e; rush_group_step "$rv_open" "48 60" 1000 1100)"
eq "a pause's ref names the change, the run, the time and the rushed change" "queue/paused-51-701-1700-for-48" "$(rush_paused_ref 51 701 1700 48)"
eq "the refs read back as pause rows; anything else is left out" "51	701	1700	-	48" "$(rush_paused_rows "$(printf 'refs/queue/paused-51-701-1700-for-48\nrefs/queue/lock\nrefs/queue/paused-x')")"
eq "a rushed change waiting for a machine pauses" "pause" "$(rush_resume_step "" "" "" "48	whose checks wait")"
eq "a Land now, a Land next or a rushed deploy still standing keeps the pauses" "keep keep keep" "$(echo "$(rush_resume_step 48 "" "" "") $(rush_resume_step "" 52 "" "") $(rush_resume_step "" "" deploy "")")"
eq "nothing rushed left: start them again" "resume" "$(rush_resume_step "" "" "" "")"
eq "the new rules end 0 on empty input, under set -e" "survived 0 0 hold" "$( (set -e; a=$(rush_since_rows ""); b=$(rush_waiting_count "" 0); c=$(rush_idle_count ""); d=$(rush_deploy_step "" "" ""); echo "survived$a $b $c $d") 2>&1)"
eq "the pause refs carry the paused head they point at" "51	701	1700	sha51	48" "$(rush_paused_rows "$(printf 'refs/queue/paused-51-701-1700-for-48\tsha51')")"
eq "the first-asked marks read back, the earliest for each change" "48	1500
52	1600" "$(rush_since_rows "$(printf 'refs/queue/rush-since-48-1700\tx\nrefs/queue/rush-since-48-1500\tx\nrefs/queue/rush-since-52-1600\tx\nrefs/queue/lock\tx')")"
eq "a check run queued for a moment is not waiting for a machine; one queued past a minute is" "0 1" "$(rush_waiting_count "$(printf 'queued\t1990\nin_progress\t1000')" 2000) $(rush_waiting_count "$(printf 'queued\t1900\nqueued\t\n')" 2000)"
eq "an online machine with no job is idle; a busy or offline one is not" "1" "$(rush_idle_count "$(printf 'g1\tonline\ttrue\ng2\toffline\tfalse\ng3\tonline\tfalse')")"
eq "a deploy queued past a minute waits for a machine; once running or behind another deploy it pauses no one" "wait hold end hold hold" "$(echo $(rush_deploy_step queued 1000 1100) $(rush_deploy_step queued 1080 1100) $(rush_deploy_step in_progress 1000 9000) $(rush_deploy_step pending 1000 9000) $(rush_deploy_step waiting 1000 9000))"

# Nothing rushed: no call at all, beyond one read of the queue's refs a drain.
rv_reset
eq "nothing rushed: two ticks end 0 under set -e" "0" "$(RV_DRAIN=111 rv_run 'x=$(rush_tick "" ""); rush_tick "" ""; y=$(rush_next_need "")')"
eq "nothing rushed costs one read a drain and no write" "1 0" "$(rv_count gh.calls) $(rv_count write.calls)"

# Land next whose checks have waited past a minute with no machine free: the others pause, said and remembered.
rv_reset; printf 'queued\t%s\n' "$(rv_old 120)" > "$rv_dir/queued48"
eq "a Land next change whose checks wait: the tick ends 0 under set -e" "0" "$(RV_DRAIN=222 rv_run 'rush_tick "" "48"')"
eq "the ordinary change's run is cancelled, and the rushed one's is not" "1 0" "$(rv_has 'runs/701/cancel' write.calls) $(rv_has 'runs/702/cancel' write.calls)"
eq "the pause is remembered on GitHub, for the rushed change, pointing at the paused head" "1" "$(grep -c 'git/refs -f ref=refs/queue/paused-51-701-[0-9]*-for-48 -f sha=sha51' "$rv_dir/write.calls")"
eq "the rushed change's first-asked mark is kept on GitHub too" "1" "$(grep -c 'git/refs -f ref=refs/queue/rush-since-48-[0-9]* -f sha=base-sha' "$rv_dir/write.calls")"
eq "and said in the queue's log, for which rushed change" "rush: paused #51's checks (run 701) for the rushed change #48, whose checks wait for a machine; they start again by themselves once it has landed." "$(grep '^rush: paused' "$rv_dir/said")"
eq "and shown as paused: rush.paused names it, its head and the rushed change" "51 sha51 48" "$(awk -F'\t' '{ print $1, $4, $5 }' "$rv_dir/q/rush.paused")"
eq "the drain's retry and attention leave a paused change out" "48" "$(rv_src; rv_stub; rush_unpaused "$(printf '51\tfalse\tMERGEABLE\tcancelled\tmain\n48\tfalse\tMERGEABLE\tpending\tmain')" | cut -f1)"
# Still standing, no longer waiting: kept paused, nothing more cancelled, nothing started.
rm -f "$rv_dir/queued48" "$rv_dir/write.calls"
eq "while it still stands, the tick ends 0" "0" "$(RV_DRAIN=222 rv_run 'rush_tick "" "48"')"
eq "while it still stands, the pause is kept and nothing is started" "0" "$(rv_count write.calls)"
# Landed: started again, said for which rushed change, and the ref goes.
printf 'refs/queue/paused-51-701-1700-for-48\tsha51\n' > "$rv_dir/refs.txt"
eq "once it has landed, the tick ends 0" "0" "$(RV_DRAIN=222 rv_run 'rush_tick "" ""')"
eq "the paused checks start again, the pause's ref and the rushed change's mark go" "1 1 1" "$(rv_has 'runs/701/rerun-failed-jobs' write.calls) $(rv_has '-X DELETE repos/{owner}/{repo}/git/refs/queue/paused-51-701-1700-for-48' write.calls) $(grep -c 'DELETE repos/{owner}/{repo}/git/refs/queue/rush-since-48-' "$rv_dir/write.calls")"
eq "the restart is said for which rushed change" "rush: started #51's paused checks again; #48, the rushed change they were paused for, has landed or let go." "$(grep '^rush: started' "$rv_dir/said")"

# A run that ended early: the next one, on a fresh machine, reads the pause back from GitHub and starts it again.
rv_reset; printf 'refs/queue/paused-51-701-1700-for-48\tsha51\n' > "$rv_dir/refs.txt"
eq "a fresh run with a remembered pause ends 0" "0" "$(RV_DRAIN=333 rv_run 'x=$(rush_tick "" "")')"
eq "a pause left by a run that ended early is started again by the next run" "1 1" "$(rv_has 'runs/701/rerun-failed-jobs' write.calls) $(rv_has 'git/refs/queue/paused-51-701' write.calls)"
eq "a drain is owed while a pause is remembered" "1" "$(grep -c 'matching-refs/queue/paused-' "$rv_q/due.sh")"
rv_reset; echo 'matching-refs/queue/' > "$rv_dir/fail.txt"
eq "a failed read of the queue's refs ends 0 and is tried again at the next tick" "0 2" "$(RV_DRAIN=334 rv_run 'rush_tick "" ""; rush_tick "" ""') $(rv_has 'matching-refs/queue/' gh.calls)"

# A Land next in a batch whose run waits for a machine pauses the rest too.
rv_reset; printf 'queued\t%s\n' "$(rv_old 300)" > "$rv_dir/queued900"; printf '48\n50\n' > "$rv_dir/q/batch.members"; printf 'stage\trunning\npr\t900\n' > "$rv_dir/q/batch.state"
eq "a batch carrying a Land next change, waiting for a machine, is what it waits for" "48	whose batch (#900) waits for a machine" "$(set -e; rv_src; rv_stub; x=$(rush_next_need "48"); echo "$x")"

# 1. A change paused for someone else's rush, then rushed itself: its own checks start again, before anything pauses.
rv_reset; printf '48\t702\t1700\tsha48\t60\n' > "$rv_dir/q/rush.paused"; printf '702\n' > "$rv_dir/q/rush.cancelled"
printf 'refs/queue/paused-48-702-1700-for-60\tsha48\n' > "$rv_dir/refs.txt"; printf '92\tland-now\t48\tmaya\n' > "$rv_dir/q/rush.asked"
eq "a paused change pressed Land now: the tick ends 0" "0" "$(RV_DRAIN=401 rv_run 'rush_tick "48" ""')"
eq "its own checks start again and its pause goes, row and ref" "1 1 0" "$(rv_has 'runs/702/rerun-failed-jobs' write.calls) $(rv_has 'DELETE repos/{owner}/{repo}/git/refs/queue/paused-48-702' write.calls) $(grep -c '^48	' "$rv_dir/q/rush.paused")"
eq "and it is never cancelled again while rushed" "0" "$(rv_has 'runs/702/cancel' write.calls)"
printf '48\t702\t1700\tsha48\t60\n' > "$rv_dir/q/rush.paused"; printf '48\n' > "$rv_dir/q/rush.list"
eq "a paused change that is rushed stays in the drain's sight; an ordinary paused one does not" "48" "$(rv_src; rv_stub; printf '51\t701\t1700\tsha51\t60\n' >> "$flaky_dir/rush.paused"; rush_unpaused "$(printf '51\tfalse\tMERGEABLE\tcancelled\tmain\n48\tfalse\tMERGEABLE\tcancelled\tmain')" | cut -f1)"

# 2. A rushed deploy waiting for a machine pauses ordinary changes, never the other rushed ones.
rv_reset; printf '92\tland-now\t60\tmaya\n93\tland-next\t52\tmaya\n' > "$rv_dir/q/rush.asked"
printf 'queued\t%s\n' "$(rv_old 120)" > "$rv_dir/deploy"
printf '701\tin_progress\tpull_request\tbranch-51\t51\tsha51\n703\tin_progress\tpull_request\tbranch-52\t52\tsha52\n704\tin_progress\tpull_request\tbranch-60\t60\tsha60\n' > "$rv_dir/running"
rv_land2() { round_land() { :; }; requests_closed() { echo landed; }; requests_answer() { :; }; deploy_if_due() { deploy_started=$(date +%s); }; QUEUE_RUSH_DEPLOY_LOOK=0; }
eq "a rushed landing whose deploy waits ends 0" "0" "$(rv_run 'rv_land2; rush_deploy_after main-sha 48')"
eq "only the ordinary change is paused for the deploy, never the other rushed ones" "1 0 0" "$(rv_has 'runs/701/cancel' write.calls) $(rv_has 'runs/703/cancel' write.calls) $(rv_has 'runs/704/cancel' write.calls)"

# 3. A failed read of the requests is not "nothing rushed": the tick leaves every pause and ref as it was.
rv_reset; printf '51\t701\t1700\tsha51\t48\n' > "$rv_dir/q/rush.paused"; printf 'refs/queue/paused-51-701-1700-for-48\tsha51\n' > "$rv_dir/refs.txt"; echo 'issues/7/comments' > "$rv_dir/fail.txt"
rv_req() { . "$rv_q/requests.sh"; . "$rv_q/answer.sh"; requests_road_set() { req_road=issue; req_issue=7; }; rule_issues_file() { :; }; }
eq "a tick whose read of the requests fails ends 0" "0" "$(rv_run 'rv_req; requests_tick_body batch')"
eq "it says so in a flag, and starts, deletes and cancels nothing" "yes 0 1" "$([ -f "$rv_dir/q/requests.unread" ] && echo yes) $(rv_count write.calls) $(grep -c . "$rv_dir/q/rush.paused")"
rm -f "$rv_dir/fail.txt"
eq "a good read after it clears the flag" "0 no" "$(rv_run 'rv_req; requests_road_set; x=$(requests_open)') $([ -f "$rv_dir/q/requests.unread" ] && echo yes || echo no)"

# 4 and 5. The bound counts from the request, survives a resume and a fresh run, and an overdue change pauses no one.
rv_reset; printf 'queued\t%s\n' "$(rv_old 120)" > "$rv_dir/queued48"; rv_old 4000 > "$rv_dir/q/rush-since-48"
eq "an overdue Land next change: the tick ends 0" "0" "$(RV_DRAIN=501 rv_run 'rush_tick "" "48"')"
eq "an overdue rushed change pauses no one, and that is said once" "0 1" "$(rv_has '/cancel' write.calls) $(grep -c 'has not landed within 60 minutes of being asked for' "$rv_dir/said")"
rm -f "$rv_dir/q/rush-since-48"; printf 'refs/queue/rush-since-48-%s\tbase-sha\n' "$(rv_old 4000)" > "$rv_dir/refs.txt"
eq "on a fresh run the mark is read back from GitHub: still overdue, still no pause" "0 0" "$(RV_DRAIN=502 rv_run 'rush_tick "" "48"') $(rv_has '/cancel' write.calls)"
eq "Land now on several gathers from the first request, read back on a fresh run" "loaded go" "$(set -e; rv_src; rv_stub; printf '48\n52\n' > "$flaky_dir/rush.list"; RV=$(rv_old 2000); printf 'refs/queue/rush-since-48-%s\n' "$RV" > "$rv_dir/refs.txt"; rm -f "$flaky_dir/rush.refs-read" "$flaky_dir"/rush-since-*; QUEUE_DRAIN_DEADLINE=503; rush_paused_load; [ "$(cat "$flaky_dir/rush-since-48")" = "$RV" ] && printf 'loaded '; rush_group_step "$(printf '48\tfalse\tMERGEABLE\tgreen\tmain\n52\tfalse\tMERGEABLE\tpending\tmain')" "48 52" "$(cat "$flaky_dir/rush-since-48")" "$(date +%s)" 20)"

# 6. The batch's own run is never paused, and a failed read of the open pull requests pauses nothing.
rv_reset; printf 'queued\t%s\n' "$(rv_old 120)" > "$rv_dir/queued48"; printf 'pr\t900\n' > "$rv_dir/q/batch.state"
printf '701\tin_progress\tpull_request\tbranch-51\t51\tsha51\n709\tin_progress\tpull_request\tbatch-day\t900\tsha900\n' > "$rv_dir/running"
eq "a pause beside a running batch ends 0" "0" "$(RV_DRAIN=601 rv_run 'rush_tick "" "48"')"
eq "the batch's own run is kept even when its body does not mark it" "1 0" "$(rv_has 'runs/701/cancel' write.calls) $(rv_has 'runs/709/cancel' write.calls)"
rv_reset; printf 'queued\t%s\n' "$(rv_old 120)" > "$rv_dir/queued48"; echo 'pulls?state=open' > "$rv_dir/fail.txt"
eq "a failed read of the open pull requests ends 0" "0" "$(RV_DRAIN=602 rv_run 'rush_tick "" "48"')"
eq "and pauses nothing that tick, saying so" "0 1" "$(rv_has '/cancel' write.calls) $(grep -c 'could not be read, so nothing is paused' "$rv_dir/said")"

# 7. Land next pauses only for a real wait: a run queued past a minute with no machine free; a deploy only while queued.
rv_reset; printf 'queued\t%s\n' "$(rv_old 10)" > "$rv_dir/queued48"
eq "a run queued for a moment: nothing to pause for" "" "$(set -e; rv_src; rv_stub; x=$(rush_next_need "48"); echo "$x")"
printf 'queued\t%s\n' "$(rv_old 120)" > "$rv_dir/queued48"; printf '1\tgarden-1\tonline\tself-hosted\tfalse\n' > "$rv_dir/runners"
eq "a free machine takes the job by itself: nothing to pause for" "" "$(set -e; rv_src; rv_stub; x=$(rush_next_need "48"); echo "$x")"
eq "the machine reader the rush asks is loaded with the queue's helpers" "build_runners" "$(command -v build_runners)"
printf '1\tgarden-1\tonline\tself-hosted\ttrue\n9\tgarden-signoff\tonline\tself-hosted,signoff\tfalse\n' > "$rv_dir/runners"
eq "the sign-off place idle beside a busy build machine is no free machine: the wait still pauses" "48" "$(set -e; rv_src; rv_stub; signoff_marks() { echo signoff; }; x=$(rush_next_need "48"); echo "$x" | cut -f1)"
echo 'actions/runners' > "$rv_dir/fail.txt"
eq "machines that cannot be read: the wait alone decides, and the read ends 0" "48" "$(set -e; rv_src; rv_stub; x=$(rush_next_need "48"); echo "$x" | cut -f1)"
rv_reset; printf '48\t%s\n' "$(rv_old 120)" > "$rv_dir/q/rush.deploy"; printf 'in_progress\t%s\n' "$(rv_old 100)" > "$rv_dir/deploy"
eq "a deploy that has a machine keeps nothing paused: its record goes" "|" "$(set -e; rv_src; rv_stub; x=$(rush_deploy_waiting); printf '%s|%s' "$x" "$(cat "$flaky_dir/rush.deploy")")"
printf '48\t%s\n' "$(rv_old 120)" > "$rv_dir/q/rush.deploy"; printf 'pending\t%s\n' "$(rv_old 100)" > "$rv_dir/deploy"
eq "a deploy pending behind another is not waiting for a machine" "|48" "$(set -e; rv_src; rv_stub; x=$(rush_deploy_waiting); printf '%s|%s' "$x" "$(cut -f1 "$flaky_dir/rush.deploy")")"
echo 'deploy.yml/runs' > "$rv_dir/fail.txt"
eq "a failed read of the deploy ends 0, pauses no one and keeps its record" "|48" "$(set -e; rv_src; rv_stub; x=$(rush_deploy_waiting); printf '%s|%s' "$x" "$(cut -f1 "$flaky_dir/rush.deploy")")"

# 8. A restart that fails keeps its pause and its ref for the next tick; only what started again loses them.
for rv_f in 'head.ref' 'runs?branch=branch-51'; do
  rv_reset; printf '51\t701\t1700\tsha51\t48\n' > "$rv_dir/q/rush.paused"; printf 'refs/queue/paused-51-701-1700-for-48\tsha51\n' > "$rv_dir/refs.txt"; echo "$rv_f" > "$rv_dir/fail.txt"
  eq "a failed read ($rv_f) in the restart ends 0" "0" "$(rv_run 'rush_resume')"
  eq "and keeps the pause and its ref ($rv_f)" "1 0" "$(grep -c . "$rv_dir/q/rush.paused") $(rv_has 'DELETE' write.calls)"
done
rv_reset; printf '51\t701\t1700\tsha51\t48\n' > "$rv_dir/q/rush.paused"; printf 'refs/queue/paused-51-701-1700-for-48\tsha51\n' > "$rv_dir/refs.txt"; echo 'rerun-failed-jobs' > "$rv_dir/wfail.txt"
eq "a re-run GitHub refuses ends 0" "0" "$(rv_run 'rush_resume')"
eq "and keeps the pause and its ref, saying it tries again" "1 0 1" "$(grep -c . "$rv_dir/q/rush.paused") $(rv_has 'DELETE' write.calls) $(grep -c 'tries again at its next tick' "$rv_dir/said")"
rm -f "$rv_dir/wfail.txt"
eq "the next tick starts it again and only then lets the ref go" "0 1 0" "$(rv_run 'rush_resume') $(rv_has 'DELETE repos/{owner}/{repo}/git/refs/queue/paused-51-701' write.calls) $(grep -c . "$rv_dir/q/rush.paused")"
rv_reset; printf '51\t701\t1700\tsha51\t48\n53\t705\t1701\tsha53\t48\n' > "$rv_dir/q/rush.paused"; printf 'refs/queue/paused-51-701-1700-for-48\tsha51\nrefs/queue/paused-53-705-1701-for-48\tsha53\n' > "$rv_dir/refs.txt"; echo merged > "$rv_dir/state-53"
echo 'pulls/51 ' > "$rv_dir/fail.txt"
eq "one change unreadable, one merged: ends 0" "0" "$(rv_run 'rush_resume')"
eq "only the merged one's ref goes; the unreadable one is kept" "0 1 51" "$(rv_has 'paused-51-701' write.calls) $(rv_has 'paused-53-705' write.calls) $(cut -f1 "$rv_dir/q/rush.paused")"
echo 'matching-refs/queue/paused-' > "$rv_dir/fail.txt"; rm -f "$rv_dir/q/rush.paused"; printf '51\t701\t1700\tsha51\t48\n' > "$rv_dir/q/rush.paused"
eq "a failed read of the refs while clearing ends 0 and deletes nothing" "0 0" "$(rv_run 'rush_paused_clear 51') $(rv_has 'DELETE repos/{owner}/{repo}/git/refs/queue/paused-51' write.calls)"
rv_reset; printf '51\t701\t1700\tsha-old\t48\n' > "$rv_dir/q/rush.paused"
eq "a change with a new push since its pause is not re-run: its own fresh run stands" "0 0 0" "$(rv_run 'rush_resume') $(rv_has 'rerun-failed-jobs' write.calls) $(grep -c . "$rv_dir/q/rush.paused")"

# 9. The queue's own steps always load where its folder is known, and the Queue tab shows a new push as not paused.
eq "a queue missing its rush steps stops at once, saying which file, rather than at every round" "stopped" "$( (here=$rv_dir/nowhere; . "$rv_q/rush.sh"; echo loaded) 2>/dev/null || echo stopped)"
eq "with them, every rush step is there" "yes" "$( (here=${rv_q%/queue}; . "$rv_q/rush.sh"; command -v rush_round_pick >/dev/null && command -v rush_since_sync >/dev/null && echo yes) 2>/dev/null)"
eval "$(grep '^rush_paused_pr()' "${rv_q%/queue}/publish-state.sh")"
printf '51\t701\t1700\tsha51\t48\n' > "$rv_dir/q/rush.paused"
eq "the Queue tab: paused on the paused head, not after a new push" "paused not" "$(echo $(flaky_dir=$rv_dir/q; rush_paused_pr 51 sha51 && echo paused; rush_paused_pr 51 sha-new || echo not))"
eq "the Queue tab passes each change's head" "1" "$(grep -c 'rush_paused_pr "\$n" "\$(printf' "${rv_q%/queue}/publish-state.sh")"

# The round: Land next to the front, Land now on several as one batch of only them, nothing rushed unchanged.
rv_reset; mkdir -p "$rv_dir/q"
eq "nothing rushed: the round's pick is untouched and nothing is said" "50 48 52|" "$(set -e; rv_src; rv_stub; pick=$(printf '50\n48\n52'); rush_now=""; rush_round_pick; echo "$(echo $pick)|$QUEUE_RUSH_ONLY$(cat "$rv_dir/said" 2>/dev/null)")"
printf '91\tland-next\t52\tmaya\n' > "$rv_dir/q/rush.asked"
eq "Land next: at the front of this landing, with the rest still in it" "52 50 48" "$(set -e; rv_src; rv_stub; pick=$(printf '50\n48\n52'); rush_now=""; rush_round_pick; echo $pick)"
printf '92\tland-now\t48\tmaya\n93\tland-now\t52\tmaya\n' > "$rv_dir/q/rush.asked"; printf '48\n52\n' > "$rv_dir/q/rush.list"
# Each rushed change is read again (the round's own rows hold only the green ones by then): 52's checks are the stub's.
rv_pr() { pr_field() { echo "sha$1"; }; mergeable_word() { echo MERGEABLE; }; pr_rollup() { case "$1" in sha52) cat "$rv_dir/roll52" ;; *) echo green ;; esac; }; }
echo green > "$rv_dir/roll52"
eq "Land now on several: only them, together, and the batch takes no one else" "48 52|yes" "$(set -e; rv_src; rv_stub; rv_pr; pick=$(printf '48\n50\n52'); rush_now="48 52 "; rush_round_pick; echo "$(echo $pick)|$QUEUE_RUSH_ONLY")"
echo pending > "$rv_dir/roll52"
eq "Land now on several waits, landing nothing, while one is still in its checks" "|" "$(set -e; rv_src; rv_stub; rv_pr; date +%s > "$flaky_dir/rush-since-48"; pick=$(printf '48\n50'); rush_now="48 "; rush_round_pick; echo "$pick|$QUEUE_RUSH_ONLY")"
eq "and says so once, in plain words" "1" "$(grep -c 'one is still in its checks, and they land together, as one batch of only them, once it passes' "$rv_dir/said")"
printf '48\n' > "$rv_dir/q/rush.list"
eq "Land now on one: that one alone, as before" "48|" "$(set -e; rv_src; rv_stub; pick=$(printf '50\n48'); rush_now="48 "; rush_round_pick; echo "$pick|$QUEUE_RUSH_ONLY")"

# A rushed landing is answered and deployed at once; an ordinary one is not.
rv_reset; mkdir -p "$rv_dir/q"; printf '91\tland-next\t48\tmaya\n' > "$rv_dir/q/rush.asked"
rv_land() { rv_src; rv_stub; round_land() { :; }; requests_closed() { echo landed; }; requests_answer() { printf 'answer %s %s %s %s\n' "$@" >> "$rv_dir/said"; }; deploy_if_due() { printf 'deploy rush=%s\n' "$QUEUE_DEPLOY_RUSH" >> "$rv_dir/said"; deploy_started=$(date +%s); }; QUEUE_RUSH_DEPLOY_LOOK=0; }
eq "a rushed landing ends 0 under set -e" "survived" "$( (set -e; rv_land; rush_round_land 2 "$(printf '48\n50')"; echo survived) 2>&1 | tail -n 1)"
eq "its request is answered landed, and its deploy is asked for with the gate's waits lifted" "answer 91 land-next 48 landed|deploy rush=48" "$(sed -n 1,2p "$rv_dir/said" | tr '\n' '|' | sed 's/|$//')"
eq "the deploy is remembered for the pause and the drain's end" "48 main-sha" "$(cut -f1 "$rv_dir/q/rush.deploy") $(cat "$rv_dir/q/rush.deployed")"
rv_reset; mkdir -p "$rv_dir/q"
eq "an ordinary landing deploys as before: nothing is asked here" "" "$( (set -e; rv_land; rush_round_land 2 "$(printf '50\n53')") 2>&1; cat "$rv_dir/said" 2>/dev/null)"
eq "the gate lets a rushed landing through, and the drain's end does not start it twice" "1 1" "$(grep -c 'if \[ -n "\${QUEUE_DEPLOY_RUSH:-}" \]; then gate=' "$rv_q/deploy.sh") $(grep -c 'deploy_rush_refusal "\$d_end" "\$d_rushed" "\$(deploy_runs_for "\$d_end")"' "$rv_q/deploy.sh")"
eq "the drain picks and lands through the rush levels, and a rush-only batch gathers no one" "1 1 1" "$(grep -c '^    rush_round_pick ' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'rush_round_land "\$n" "\$pick"' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'QUEUE_RUSH_ONLY:-}" \] || return 0' "$rv_q/gather.sh")"
eq "Land next and Land now on several land nothing at the tick; the round lands them" "2" "$(sed -n '/serial-now)/,/fi ;;/p' "$rv_q/requests.sh" | grep -c '^              :$')"
eq "unsticking waits while checks are paused for a rushed change, so it never restarts them early" "1" "$(grep -c '&& \[ -z "$(awk .*\$6 != "batch".*rush.paused" 2>/dev/null)" \] || return 0' "$rv_q/choose.sh")"

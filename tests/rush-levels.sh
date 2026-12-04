# Sourced by run.sh's "check-runs and mergeable_state through REST" block, after the rush tests: the three ways to
# rush (queue/rules-rush.sh, queue/rush-levels.sh). Every helper is called the way the queue calls it, x=$(f ...)
# inside a subshell with set -e on: a helper that ended non-zero on an ordinary empty answer once stopped every
# batch. GitHub is a stub that writes down each call, so "nothing rushed costs nothing" is counted, not assumed.
rv_q="$root/templates/scripts/ci/queue"
rv_src() { . "$rv_q/rush.sh"; . "$rv_q/rush-levels.sh"; }
rv_dir=$(mktemp -d)
# The stub: one canned answer a call, every call written down. PR 48 is rushed, PR 51 an ordinary change in its checks.
rv_stub() {
  flaky_dir=$rv_dir/q; mkdir -p "$flaky_dir"; base=main; tab=$(printf '\t')
  gh() {
    printf '%s\n' "$*" >> "$rv_dir/gh.calls"
    case "$*" in
      *matching-refs/queue/paused-*) cat "$rv_dir/refs.txt" 2>/dev/null || true ;;
      *"/pulls/48 "*) echo sha48 ;;
      *"/pulls/900 "*) echo sha900 ;;
      *commits/sha48/check-runs*) cat "$rv_dir/queued48" 2>/dev/null || echo 0 ;;
      *commits/sha900/check-runs*) cat "$rv_dir/queued900" 2>/dev/null || echo 0 ;;
      *"runs?status=in_progress"*) printf '701\tin_progress\tpull_request\tfrost-alert\t51\tsha51\n702\tin_progress\tpull_request\tseed-swap\t48\tsha48\n' ;;
      *"/pulls/51 "*) printf 'open\tfrost-alert\tsha51\n' ;;
      *"runs?branch=frost-alert"*) printf '701\tsha51\tcompleted\tcancelled\n' ;;
    esac
    return 0
  }
  gh_write() { printf '%s\n' "$*" >> "$rv_dir/write.calls"; return 0; }
  say() { printf '%s\n' "$*" >> "$rv_dir/said"; }
  iso_utc() { echo 2026-12-03T20:00:00Z; }
  gitb() { echo "main-sha	refs/heads/main"; }
}
rv_reset() { rm -rf "$rv_dir/q" "$rv_dir/gh.calls" "$rv_dir/write.calls" "$rv_dir/said" "$rv_dir/refs.txt" "$rv_dir/queued48" "$rv_dir/queued900"; }
rv_count() { awk 'END { print NR + 0 }' "$rv_dir/$1" 2>/dev/null || echo 0; }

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

# Nothing rushed: no call at all, beyond one read of the remembered pauses a drain.
rv_reset
eq "nothing rushed: the tick ends 0 under set -e" "survived" "$( (set -e; rv_src; rv_stub; QUEUE_DRAIN_DEADLINE=111; x=$(rush_tick "" ""); rush_tick "" ""; y=$(rush_next_need ""); echo "survived$x$y") 2>&1)"
eq "nothing rushed costs one read a drain and no write" "1 0" "$(rv_count gh.calls) $(rv_count write.calls)"

# Land next whose checks wait for a machine: the others' checks pause, said and remembered, never its own.
rv_reset; echo 2 > "$rv_dir/queued48"
(set -e; rv_src; rv_stub; QUEUE_DRAIN_DEADLINE=222; rush_tick "" "48") >/dev/null 2>&1
eq "a Land next change whose checks wait: the ordinary change's run is cancelled, and its own is not" "1 0" "$(grep -c 'runs/701/cancel' "$rv_dir/write.calls") $(grep -c 'runs/702/cancel' "$rv_dir/write.calls")"
eq "the pause is remembered on GitHub, for the rushed change" "1" "$(grep -c 'git/refs -f ref=refs/queue/paused-51-701-[0-9]*-for-48 -f sha=sha51' "$rv_dir/write.calls")"
eq "and said in the queue's log, for which rushed change" "rush: paused #51's checks (run 701) for the rushed change #48, whose checks wait for a machine; they start again by themselves once it has landed." "$(cat "$rv_dir/said")"
eq "and shown as paused: rush.paused names it and the rushed change" "51 48" "$(awk -F'\t' '{ print $1, $5 }' "$rv_dir/q/rush.paused")"
eq "the drain's retry and attention leave a paused change out" "48" "$(rv_src; rv_stub; rush_unpaused "$(printf '51\tfalse\tMERGEABLE\tcancelled\tmain\n48\tfalse\tMERGEABLE\tpending\tmain')" | cut -f1)"
# Still standing, no longer waiting: kept paused, nothing more cancelled, nothing started.
rm -f "$rv_dir/queued48" "$rv_dir/write.calls"
(set -e; rv_src; rv_stub; QUEUE_DRAIN_DEADLINE=222; rush_tick "" "48") >/dev/null 2>&1
eq "while it still stands, the pause is kept and nothing is started" "0" "$(rv_count write.calls)"
# Landed: started again, said for which rushed change, and the ref goes.
printf 'refs/queue/paused-51-701-1700-for-48\n' > "$rv_dir/refs.txt"
(set -e; rv_src; rv_stub; QUEUE_DRAIN_DEADLINE=222; rush_tick "" "") >/dev/null 2>&1
eq "once it has landed the paused checks start again and the remembered pause goes" "1 1" "$(grep -c 'runs/701/rerun-failed-jobs' "$rv_dir/write.calls") $(grep -c -- '-X DELETE repos/{owner}/{repo}/git/refs/queue/paused-51-701-1700-for-48' "$rv_dir/write.calls")"
eq "the restart is said for which rushed change" "rush: started #51's paused checks again; #48, the rushed change they were paused for, has landed or let go." "$(tail -n 1 "$rv_dir/said")"

# A run that ended early: the next one, on a fresh machine, reads the pause back from GitHub and starts it again.
rv_reset; printf 'refs/queue/paused-51-701-1700-for-48\n' > "$rv_dir/refs.txt"
(set -e; rv_src; rv_stub; QUEUE_DRAIN_DEADLINE=333; x=$(rush_tick "" "")) >/dev/null 2>&1
eq "a pause left by a run that ended early is started again by the next run" "1 1" "$(grep -c 'runs/701/rerun-failed-jobs' "$rv_dir/write.calls") $(grep -c 'git/refs/queue/paused-51-701' "$rv_dir/write.calls")"
eq "a drain is owed while a pause is remembered" "1" "$(grep -c 'matching-refs/queue/paused-' "$rv_q/due.sh")"
# A Land next in a batch whose run waits for a machine pauses the rest too.
rv_reset; echo 3 > "$rv_dir/queued900"; mkdir -p "$rv_dir/q"; printf '48\n50\n' > "$rv_dir/q/batch.members"; printf 'stage\trunning\npr\t900\n' > "$rv_dir/q/batch.state"
eq "a batch carrying a Land next change, waiting for a machine, is what it waits for" "48	whose batch (#900) waits for a machine" "$(set -e; rv_src; rv_stub; x=$(rush_next_need "48"); echo "$x")"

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
eq "the gate lets a rushed landing through, and the drain's end does not start it twice" "1 1" "$(grep -c 'if \[ -n "\${QUEUE_DEPLOY_RUSH:-}" \]; then gate=' "$rv_q/deploy.sh") $(grep -c 'already started for the rushed landing' "$rv_q/deploy.sh")"
eq "the drain picks and lands through the rush levels, and a rush-only batch gathers no one" "1 1 1" "$(grep -c '^    rush_round_pick ' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'rush_round_land "\$n" "\$pick"' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'QUEUE_RUSH_ONLY:-}" \] || return 0' "$rv_q/gather.sh")"
eq "Land next and Land now on several land nothing at the tick; the round lands them" "2" "$(sed -n '/serial-now)/,/fi ;;/p' "$rv_q/requests.sh" | grep -c '^              :$')"
eq "unsticking waits while checks are paused for a rushed change, so it never restarts them early" "1" "$(grep -c '&& \[ ! -s "\$flaky_dir/rush.paused" \] || return 0' "$rv_q/choose.sh")"

#!/bin/sh
# The three ways to rush, as the queue does them (spec 009, "Three ways to rush"; the pure rules are
# queue/rules-rush.sh, the words core's rush-levels.ts). Sourced by queue/rush.sh; functions only. Every function
# ends 0, on empty input and on a failed read or write too: the queue runs under set -e and calls them as x=$(f ...).
#   Land next: the round puts it at the front of its pick (rush_round_pick), so it is the next batch's first
#     member; other changes' checks pause only while its own checks, its batch's run or its deploy wait for a
#     machine past a minute with none free (rush_next_tick), and start again once it has landed.
#   Land now on several: one batch of only them (rush_round_pick, QUEUE_RUSH_ONLY keeps the batch from gathering).
#   Every rushed landing deploys at once (rush_deploy_after), and its deploy is paused for like the rest.
# GitHub keeps what must outlive a run, as refs: each pause (queue/paused-PR-RUN-EPOCH-for-FOR, pointing at the paused
# head), so a later run on any machine starts it again (queue/due.sh owes a drain while one is left); and when each
# rushed change was first asked for (queue/rush-since-PR-EPOCH), so the gather wait and the 60-minute bound count
# from the request, never from the run.

# rush_machine_free: "yes" when an online build machine (build_runners: never the sign-off place) has no job; nothing
# when none, or when the machines cannot be read.
rush_machine_free() {
  rmf=$(build_runners) || return 0; rmf=$(printf '%s\n' "$rmf" | cut -f2,3,5)
  [ "$(rush_idle_count "$rmf")" = 0 ] || echo yes
  return 0
}

# rush_queued_on SHA: how many of SHA's check runs have waited for a machine more than a minute
# (rush_waiting_count); 0 when none or when it cannot be read.
rush_queued_on() {
  [ -n "${1:-}" ] || { echo 0; return 0; }
  if reads_have runs "$1" 2>/dev/null; then rqo=$(reads_queued "$1"); rush_waiting_count "$rqo" "$(date +%s)"; return 0; fi
  rqo=$(gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq '.check_runs[] | select(.status == "queued") | "\(.status)\t\(if (.started_at // "") == "" then "" else (.started_at | fromdateiso8601) end)"' 2>/dev/null) || { echo 0; return 0; }
  rush_waiting_count "$rqo" "$(date +%s)"
}

# rush_batch_pr: the batch's own pull request, from its record (queue/gather.sh), or nothing.
rush_batch_pr() { { cat "$flaky_dir/batch.state" 2>/dev/null || true; } | awk -F'\t' '$1 == "pr" && $2 != "" { p = $2 } END { print p }'; }

# rush_deploy_waiting: the rushed change whose deploy (rush.deploy, "pr<TAB>epoch") waits for a machine, or nothing
# (rush_deploy_step). The record goes once the deploy has a machine or has ended, or after an hour; a failed read
# keeps it and pauses no one.
rush_deploy_waiting() {
  [ -s "$flaky_dir/rush.deploy" ] || return 0
  rdw_pr=$(cut -f1 "$flaky_dir/rush.deploy" | awk 'NF { print; exit }'); rdw_at=$(cut -f2 "$flaky_dir/rush.deploy" | awk 'NF { print; exit }')
  case "$rdw_at" in ''|*[!0-9]*) : > "$flaky_dir/rush.deploy"; return 0 ;; esac
  rdw_now=$(date +%s)
  if [ $((rdw_now - rdw_at)) -gt 3600 ]; then : > "$flaky_dir/rush.deploy"; return 0; fi
  rdw_run=$(gh api "repos/{owner}/{repo}/actions/workflows/deploy.yml/runs?per_page=1&created=>=$(iso_utc "$rdw_at")" --jq '.workflow_runs[0] | "\(.status)\t\(.created_at | fromdateiso8601)"' 2>/dev/null) || return 0
  rdw_run=$(printf '%s' "$rdw_run" | tr -d '\r'); rdw_st=${rdw_run%%	*}; rdw_c=${rdw_run#*	}
  case "$rdw_c" in ''|*[!0-9]*) rdw_c=$rdw_at ;; esac
  case "$(rush_deploy_step "$rdw_st" "$rdw_c" "$rdw_now")" in
    wait) echo "$rdw_pr" ;;
    end) : > "$flaky_dir/rush.deploy" ;;
  esac
  return 0
}

# rush_next_need NEXT: what a rushed change waits on a machine for, "PR<TAB>WHAT", or nothing: a Land next change's
# own checks, the batch it is in, or the deploy of a rushed landing, each only while no machine is free. No call at
# all with nothing rushed.
rush_next_need() {
  rnn_members=" $({ cat "$flaky_dir/batch.members" 2>/dev/null || true; } | tr '\n' ' ') "; rnn_batch=""; rnn_out=""
  for rnn_p in ${1:-}; do
    case "$rnn_members" in
      *" $rnn_p "*)
        [ -n "$rnn_batch" ] || rnn_batch=$(rush_batch_pr)
        [ -n "$rnn_batch" ] || continue
        rnn_sha=$(gh api "repos/{owner}/{repo}/pulls/$rnn_batch" --jq '.head.sha' 2>/dev/null) || continue
        if [ "$(rush_queued_on "$(printf '%s' "$rnn_sha" | tr -d '\r')")" != 0 ]; then rnn_out=$(printf '%s\twhose batch (#%s) waits for a machine' "$rnn_p" "$rnn_batch"); break; fi ;;
      *)
        rnn_sha=$(gh api "repos/{owner}/{repo}/pulls/$rnn_p" --jq 'select(.state == "open") | .head.sha' 2>/dev/null) || continue
        if [ "$(rush_queued_on "$(printf '%s' "$rnn_sha" | tr -d '\r')")" != 0 ]; then rnn_out=$(printf '%s\twhose checks wait for a machine' "$rnn_p"); break; fi ;;
    esac
  done
  if [ -z "$rnn_out" ]; then rnn_d=$(rush_deploy_waiting); [ -z "$rnn_d" ] || rnn_out=$(printf '%s\twhose deploy waits for a machine' "$rnn_d"); fi
  [ -n "$rnn_out" ] || return 0
  # A free machine takes the waiting job by itself: nothing to pause for.
  [ "$(rush_machine_free)" = yes ] || printf '%s\n' "$rnn_out"
  return 0
}

# rush_pause_record PR RUN HEAD FOR: remember one paused run on GitHub as a ref; never fatal.
rush_pause_record() {
  [ -n "${3:-}" ] || return 0
  gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/$(rush_paused_ref "$1" "$2" "$(date +%s)" "$4")" -f sha="$3" >/dev/null 2>&1 || true
  return 0
}

# rush_paused_load: once a drain, the queue's refs are read: the pauses remembered there join rush.paused, and the
# first-asked marks become rush-since-PR (the earliest wins). One call a drain; a failed read is tried at the next tick.
rush_paused_load() {
  rpl_id=${QUEUE_DRAIN_DEADLINE:-once}
  [ "$(cat "$flaky_dir/rush.refs-read" 2>/dev/null || true)" != "$rpl_id" ] || return 0
  rpl_refs=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/" --jq '.[] | "\(.ref)\t\(.object.sha)"' 2>/dev/null) || return 0
  printf '%s\n' "$rpl_id" > "$flaky_dir/rush.refs-read" 2>/dev/null || true
  [ -n "$rpl_refs" ] || return 0
  rush_paused_rows "$rpl_refs" | while IFS="$tab" read -r rpl_pr rpl_run rpl_at rpl_head rpl_for rpl_kind; do
    [ -n "$rpl_run" ] || continue
    grep -qx "$rpl_run" "$flaky_dir/rush.cancelled" 2>/dev/null && continue
    printf '%s\n' "$rpl_run" >> "$flaky_dir/rush.cancelled"
    printf '%s\t%s\t%s\t%s\t%s%s\n' "$rpl_pr" "$rpl_run" "$rpl_at" "$rpl_head" "$rpl_for" "${rpl_kind:+$tab$rpl_kind}" >> "$flaky_dir/rush.paused"
  done
  rush_since_rows "$rpl_refs" | while IFS="$tab" read -r rpl_pr rpl_at; do
    [ -n "$rpl_at" ] || continue
    rpl_old=$(cat "$flaky_dir/rush-since-$rpl_pr" 2>/dev/null || true)
    if [ -z "$rpl_old" ] || [ "$rpl_at" -lt "$rpl_old" ] 2>/dev/null; then printf '%s\n' "$rpl_at" > "$flaky_dir/rush-since-$rpl_pr"; fi
  done
  return 0
}

# rush_since_sync RUSHED: every rushed change has its first-asked mark, here and on GitHub; a change that is no
# longer rushed (landed, or its request ended) loses both. Nothing to do, and no call, with nothing rushed.
rush_since_sync() {
  rss_base=""
  for rss_p in ${1:-}; do
    [ ! -f "$flaky_dir/rush-since-$rss_p" ] || continue
    rss_at=$(date +%s); printf '%s\n' "$rss_at" > "$flaky_dir/rush-since-$rss_p"
    [ -n "$rss_base" ] || rss_base=$(gh api "repos/{owner}/{repo}/commits/${base:-main}" --jq '.sha' 2>/dev/null | tr -d '\r') || rss_base=""
    [ -z "$rss_base" ] || gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/rush-since-$rss_p-$rss_at" -f sha="$rss_base" >/dev/null 2>&1 || true
  done
  for rss_f in "$flaky_dir"/rush-since-*; do
    [ -f "$rss_f" ] || continue
    rss_p=${rss_f##*rush-since-}
    case " ${1:-} " in *" $rss_p "*) continue ;; esac
    rss_at=$(cat "$rss_f" 2>/dev/null || true); rm -f "$rss_f" "$flaky_dir/rush-over-$rss_p"
    [ -z "$rss_at" ] || gh_write api -X DELETE "repos/{owner}/{repo}/git/refs/queue/rush-since-$rss_p-$rss_at" >/dev/null 2>&1 || true
  done
  return 0
}

# rush_fresh LIST: the rushed changes of LIST still inside QUEUE_RUSH_WAIT_MINUTES (60) of when they were asked for.
# One past it pauses no one any more until it lands or its request ends; that is said once.
rush_fresh() {
  for rf_p in ${1:-}; do
    if [ "$(rush_overdue "$rf_p")" = yes ]; then
      [ -f "$flaky_dir/rush-over-$rf_p" ] || { : > "$flaky_dir/rush-over-$rf_p"; say "rush: #$rf_p has not landed within ${QUEUE_RUSH_WAIT_MINUTES:-60} minutes of being asked for; it pauses no other change's checks until it lands or its request ends." >&2; }
      continue
    fi
    printf '%s ' "$rf_p"
  done
  return 0
}

# rush_paused_clear PRS: the refs of the pauses of PRS go, those changes having been started again (or closed). A
# failed read deletes nothing: the next run starts them again, which finds a run going and does no harm.
rush_paused_clear() {
  [ -n "$(printf '%s' "${1:-}" | tr -d ' ')" ] || return 0
  rpc_refs=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/paused-" --jq '.[].ref' 2>/dev/null) || return 0
  printf '%s\n' "$rpc_refs" | tr -d '\r' | while read -r rpc_ref; do
    [ -n "$rpc_ref" ] || continue
    rpc_pr=${rpc_ref#refs/queue/paused-}; rpc_pr=${rpc_pr%%-*}
    case " $1 " in *" $rpc_pr "*) gh_write api -X DELETE "repos/{owner}/{repo}/git/${rpc_ref}" >/dev/null 2>&1 || true ;; esac
  done
  return 0
}

# rush_resume_one PR: start PR's paused checks again; sets ro_out to "done" when they run again, already run, or the change
# is closed, merged or has a new head with its own run; "keep" when a read or the restart failed, for the next tick.
# It says its lines in the log, so it is called as a step, never as $(...).
rush_resume_one() {
  ro_out=keep
  ro_info=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '"\(.state)\t\(.head.ref)\t\(.head.sha)\t\([.labels[].name] | join(","))"' 2>/dev/null) || { ro_out=keep; return 0; }
  ro_info=$(printf '%s' "$ro_info" | tr -d '\r')
  [ -n "$ro_info" ] || { ro_out=keep; return 0; }
  [ "${ro_info%%	*}" = open ] || { ro_out=done; return 0; }
  ro_rest=${ro_info#*	}; ro_ref=${ro_rest%%	*}; ro_sha=${ro_rest#*	}; ro_labels=""
  case "$ro_sha" in *"	"*) ro_labels=${ro_sha#*	}; ro_sha=${ro_sha%%	*} ;; esac
  # A change paused on purpose is not started again after a rush: it will not land until it is resumed, so the
  # machine time would be wasted. The rush's own record of it ends here (so no drain stays owed for it), and its
  # stopped checks start when it is resumed (pause_restart, queue/pause.sh) (#3897).
  if printf '%s\n' "$ro_labels" | tr ',' '\n' | grep -qix 'queue:paused'; then
    say "rush: #$1 is paused on purpose, so its checks are not started again after the rush; it will not land until it is resumed, and its checks are started again then if they need to be."
    ro_out=done; return 0
  fi
  ro_head=$(awk -F'\t' -v p="$1" '$1 == p && $4 != "" && $4 != "-" { h = $4 } END { print h }' "$flaky_dir/rush.paused" 2>/dev/null || true)
  if [ -n "$ro_head" ] && [ "$ro_head" != "$ro_sha" ]; then say "rush: #$1 has a new push since it was paused; its own new checks stand, so nothing is started again."; ro_out=done; return 0; fi
  ro_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$ro_ref&per_page=20" --jq '.workflow_runs[] | [.id, .head_sha, .status, (.conclusion // "")] | @tsv' 2>/dev/null) || { ro_out=keep; return 0; }
  ro_pick=$(rerun_choice "$ro_runs" "$ro_sha" "")
  ro_kind=$(awk -F'\t' -v p="$1" '$1 == p && $5 != "" { k = $6 } END { print k }' "$flaky_dir/rush.paused" 2>/dev/null || true)
  ro_for=$(awk -F'\t' -v p="$1" '$1 == p && $5 != "" { f = $5 } END { print f }' "$flaky_dir/rush.paused" 2>/dev/null || true)
  case "$ro_pick" in
    rerun\ *)
      ro_id=${ro_pick#rerun }
      if [ "$(printf '%s\n' "$ro_runs" | tr -d '\r' | awk -F'\t' -v i="$ro_id" '$1 == i { print $4; exit }')" = success ]; then ro_out=done; return 0; fi
      if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$ro_id/rerun-failed-jobs" >/dev/null 2>&1; then say "$(rush_resumed_say "$1" "$ro_for" "$ro_kind" "$ro_id")"; ro_out=done
      else ro_out=keep; ! command -v turn_refused >/dev/null 2>&1 || turn_refused "$1" "$ro_kind" # given up after a few refusals (queue/turn-after.sh)
        [ "$ro_out" = done ] || say "rush: #$1's paused checks could not be started again just now; the queue tries again at its next tick."; fi ;;
    wait) say "rush: #$1 already has a run going on its head; not re-running an older one."; ro_out=done ;;
    *) ro_out=done ;;
  esac
  return 0
}

# rush_unpaused OPEN: the drain's rows without the changes paused for a rush: their cancelled checks are a pause,
# never a failure, so the drain neither re-runs them early nor names them as needing attention. A paused change that
# is itself rushed now is kept: its own checks are started again (rush_tick) and it must not drop out of sight.
rush_unpaused() {
  if [ ! -s "$flaky_dir/rush.paused" ]; then printf '%s\n' "$1"; return 0; fi
  ru_rushed=" $({ cat "$flaky_dir/rush.list" 2>/dev/null || true; cut -f3 "$flaky_dir/rush.asked" 2>/dev/null || true; } | tr '\n' ' ') "
  printf '%s\n' "$1" | awk -F'\t' -v p=" $(cut -f1 "$flaky_dir/rush.paused" | tr '\n' ' ') " -v r="$ru_rushed" '!NF || index(p, " " $1 " ") == 0 || index(r, " " $1 " ")'
}

# rush_next_tick NEXT KEEP: the tick when no Land now still pauses. NEXT, the Land next changes inside their bound,
# pause the rest only while one would wait for a machine; the pauses are kept while one still stands or the deploy
# of a rushed landing is on its way, and started again once none does. KEEP is every rushed change, never paused.
rush_next_tick() {
  rnt_need=$(rush_next_need "${1:-}")
  rnt_dep=""; [ ! -s "$flaky_dir/rush.deploy" ] || rnt_dep=deploy
  case "$(rush_resume_step "" "${1:-}" "$rnt_dep" "$rnt_need")" in
    pause) rush_pause_others "${2:-} ${rnt_need%%	*}" "${rnt_need#*	}" "${rnt_need%%	*}" ;;
    resume) rush_resume ;;
  esac
  return 0
}

# rush_asked_note LINES: the open landing requests, "id<TAB>kind<TAB>pr<TAB>by" a line in rush.asked, read by the
# round that follows (rush_round_pick) and answered there once landed (rush_round_land).
rush_asked_note() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v done=" $({ cat "$flaky_dir/requests.done" 2>/dev/null || true; } | tr '\n' ' ') " '
    ($2 == "land-next" || $2 == "land-now") && $3 != "" && index(done, " " $1 " ") == 0 { print $1 "\t" $2 "\t" $3 "\t" $4 }' > "$flaky_dir/rush.asked" 2>/dev/null || true
  return 0
}

# rush_asked KIND: the pull requests of the open requests of KIND, in the order asked, each once.
rush_asked() { { cat "$flaky_dir/rush.asked" 2>/dev/null || true; } | awk -F'\t' -v k="$1" '$2 == k && !seen[$3]++ { print $3 }' | tr '\n' ' '; }

# rush_round_pick: in place of the round's own pick (merge-queue.sh), after rush_round_gate. Land now on one: that
# one alone, as before. Land now on several: only them, as one batch, once none is still in its checks (bounded by
# QUEUE_RUSH_GATHER_MINUTES, 20, from the first request). Otherwise each Land next change the pick holds goes first.
rush_round_pick() {
  QUEUE_RUSH_ONLY=""; export QUEUE_RUSH_ONLY
  rrp_now=$(printf '%s ' ${rush_now:-}); rrp_list=$({ cat "$flaky_dir/rush.list" 2>/dev/null || true; } | tr -d '\r' | tr '\n' ' ')
  if [ -n "$(printf '%s' "$rrp_now" | tr -d ' ')" ]; then
    if [ "$(rush_count "$rrp_list")" -lt 2 ]; then pick=$(rush_pick "$pick" "$(printf '%s\n' $rrp_now | awk 'NF { print; exit }')"); return 0; fi
    rrp_since=$(for rrp_p in $rrp_list; do cat "$flaky_dir/rush-since-$rrp_p" 2>/dev/null || true; done | awk 'NF && (o == "" || $1 < o) { o = $1 } END { print o }')
    # The round's rows hold only the green ones by now (rush_round_gate), so each rushed change is read again here.
    rrp_rows=$(for rrp_p in $rrp_list; do printf '%s\tfalse\t%s\t%s\t%s\n' "$rrp_p" "$(mergeable_word "$(pr_field "$rrp_p" 5)")" "$(pr_rollup "$(pr_field "$rrp_p" 2)")" "${base:-main}"; done)
    if [ "$(rush_group_step "$rrp_rows" "$rrp_list" "$rrp_since" "$(date +%s)" "${QUEUE_RUSH_GATHER_MINUTES:-20}")" = wait ]; then
      [ "${rush_group_said:-}" = "$rrp_list" ] || say "round ${round:-1}: Land now on several ($(printf '#%s ' $rrp_list | sed 's/ $//')): one is still in its checks, and they land together, as one batch of only them, once it passes."
      rush_group_said=$rrp_list; pick=""; return 0
    fi
    pick=$(rush_only_of "$pick" "$rrp_now")
    QUEUE_RUSH_ONLY=yes
    [ "$(rush_count "$pick")" -lt 2 ] || say "round ${round:-1}: Land now on several: $(printf '#%s ' $pick | sed 's/ $//') land together, as one batch of only them, with one full run."
    return 0
  fi
  rrp_next=$(rush_asked land-next)
  [ -n "$(rush_only_of "$pick" "$rrp_next")" ] || return 0
  pick=$(rush_front "$pick" "$rrp_next")
  say "round ${round:-1}: Land next: $(printf '#%s ' $(rush_only_of "$pick" "$rrp_next") | sed 's/ $//') at the front of this landing."
  return 0
}

# rush_round_land N PICK: the round's landing (round_land), then each rushed change in it that landed has its
# request answered and its landing deployed at once.
rush_round_land() {
  rrl_before=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1 || true)
  round_land "$@"
  rrl_rushed=$(rush_only_of "${2:-}" "$(rush_asked land-now) $(rush_asked land-next)")
  [ -n "$(printf '%s' "$rrl_rushed" | tr -d ' \n')" ] || return 0
  rrl_landed=""
  for rrl_p in $rrl_rushed; do
    rrl_sha=$(gh api "repos/{owner}/{repo}/pulls/$rrl_p" --jq '.head.sha' 2>/dev/null | tr -d '\r' || true)
    [ -n "$rrl_sha" ] && [ "$(requests_closed land-next "$rrl_sha")" = landed ] || continue
    rrl_landed="$rrl_landed $rrl_p"
    awk -F'\t' -v p="$rrl_p" '$3 == p' "$flaky_dir/rush.asked" 2>/dev/null | while IFS="$tab" read -r rrl_id rrl_kind rrl_pr rrl_by; do
      requests_answer "$rrl_id" "$rrl_kind" "$rrl_pr" landed
    done
  done
  [ -n "$rrl_landed" ] || return 0
  rush_deploy_after "$rrl_before" "$rrl_landed"
  return 0
}

# rush_deploy_after BEFORE LANDED: a rushed landing deploys at once: the gate's interval and its wait for other
# green changes do not hold it (QUEUE_DEPLOY_RUSH), only "nothing that ships changed" does. Its deploy's job gets a
# machine ahead of ordinary checks: looked at once, a little after it was asked for, and at every tick after. Every
# rushed change is kept from that pause, not only the ones that just landed.
rush_deploy_after() {
  [ -n "$(printf '%s' "${2:-}" | tr -d ' ')" ] && command -v deploy_if_due >/dev/null 2>&1 || return 0
  deploy_started=""; QUEUE_DEPLOY_RUSH=$(printf '%s ' $2 | sed 's/ $//')
  deploy_if_due "$1"
  QUEUE_DEPLOY_RUSH=""
  [ -n "${deploy_started:-}" ] || return 0
  gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1 > "$flaky_dir/rush.deployed" || true
  rda_for=$(printf '%s\n' $2 | awk 'NF { print; exit }')
  printf '%s\t%s\n' "$rda_for" "$deploy_started" > "$flaky_dir/rush.deploy"
  sleep "${QUEUE_RUSH_DEPLOY_LOOK:-20}"
  [ -z "$(rush_next_need "")" ] || rush_pause_others "$2 $(rush_asked land-now) $(rush_asked land-next)" "whose deploy waits for a machine" "$rda_for"
  return 0
}

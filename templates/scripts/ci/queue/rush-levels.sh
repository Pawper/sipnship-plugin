#!/bin/sh
# The three ways to rush, as the queue does them (spec 009, "Three ways to rush"; the pure rules are
# queue/rules-rush.sh, the words core's rush-levels.ts). Sourced by queue/rush.sh; functions only. Every function
# ends 0, on empty input too: the queue runs under set -e and calls them as x=$(f ...).
#   Land next: the round puts it at the front of its pick (rush_round_pick), so it is the next batch's first
#     member; other changes' checks pause only while its own checks, its batch's run or its deploy would otherwise
#     wait for a machine (rush_next_tick), and start again once it has landed.
#   Land now on several: one batch of only them (rush_round_pick, QUEUE_RUSH_ONLY keeps the batch from gathering).
#   Every rushed landing deploys at once (rush_deploy_after), and its deploy is paused for like the rest.
# Each pause is remembered twice: in rush.paused for the published state, and as a ref on GitHub
# (rush_paused_ref) so a later run, on any machine, starts it again if this one ends early (queue/due.sh owes a
# drain while one is left).

# rush_queued_on SHA: how many of SHA's check runs wait for a machine; 0 when none or when it cannot be read.
rush_queued_on() {
  [ -n "${1:-}" ] || { echo 0; return 0; }
  rqo=$(gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq '[.check_runs[] | select(.status == "queued")] | length' 2>/dev/null | tr -d '\r' || true)
  case "$rqo" in ''|*[!0-9]*) rqo=0 ;; esac
  echo "$rqo"
}

# rush_batch_pr: the batch's own pull request, from its record (queue/gather.sh), or nothing.
rush_batch_pr() { { cat "$flaky_dir/batch.state" 2>/dev/null || true; } | awk -F'\t' '$1 == "pr" && $2 != "" { p = $2 } END { print p }'; }

# rush_deploy_waiting: the rushed change whose deploy (rush.deploy, "pr<TAB>epoch") still waits for a machine, or
# nothing. The record goes once the deploy has ended, or after an hour.
rush_deploy_waiting() {
  [ -s "$flaky_dir/rush.deploy" ] || return 0
  rdw_pr=$(cut -f1 "$flaky_dir/rush.deploy" | awk 'NF { print; exit }'); rdw_at=$(cut -f2 "$flaky_dir/rush.deploy" | awk 'NF { print; exit }')
  case "$rdw_at" in ''|*[!0-9]*) : > "$flaky_dir/rush.deploy"; return 0 ;; esac
  if [ $(( $(date +%s) - rdw_at )) -gt 3600 ]; then : > "$flaky_dir/rush.deploy"; return 0; fi
  rdw_run=$(gh api "repos/{owner}/{repo}/actions/workflows/deploy.yml/runs?per_page=1&created=>=$(iso_utc "$rdw_at")" --jq '.workflow_runs[0] | "\(.id)\t\(.status)"' 2>/dev/null | tr -d '\r' || true)
  rdw_id=${rdw_run%%	*}; rdw_st=${rdw_run#*	}
  case "$rdw_st" in
    completed) : > "$flaky_dir/rush.deploy" ;;
    queued|waiting|pending|requested) echo "$rdw_pr" ;;
    in_progress)
      rdw_q=$(gh api "repos/{owner}/{repo}/actions/runs/$rdw_id/jobs?filter=latest&per_page=100" --jq '[.jobs[] | select(.status == "queued")] | length' 2>/dev/null | tr -d '\r' || true)
      case "$rdw_q" in ''|0|*[!0-9]*) ;; *) echo "$rdw_pr" ;; esac ;;
    *) [ $(( $(date +%s) - rdw_at )) -gt 300 ] || echo "$rdw_pr" ;; # not listed yet: it is still being started
  esac
  return 0
}

# rush_next_need NEXT: what a rushed change waits on a machine for, "PR<TAB>WHAT", or nothing: a Land next change's
# own checks, the batch it is in, or the deploy of a rushed landing. No call at all with nothing rushed.
rush_next_need() {
  rnn_members=" $({ cat "$flaky_dir/batch.members" 2>/dev/null || true; } | tr '\n' ' ') "; rnn_batch=""
  for rnn_p in ${1:-}; do
    case "$rnn_members" in
      *" $rnn_p "*)
        [ -n "$rnn_batch" ] || rnn_batch=$(rush_batch_pr)
        [ -n "$rnn_batch" ] || continue
        rnn_sha=$(gh api "repos/{owner}/{repo}/pulls/$rnn_batch" --jq '.head.sha' 2>/dev/null | tr -d '\r' || true)
        if [ "$(rush_queued_on "$rnn_sha")" != 0 ]; then printf '%s\twhose batch (#%s) waits for a machine\n' "$rnn_p" "$rnn_batch"; return 0; fi ;;
      *)
        rnn_sha=$(gh api "repos/{owner}/{repo}/pulls/$rnn_p" --jq 'select(.state == "open") | .head.sha' 2>/dev/null | tr -d '\r' || true)
        if [ "$(rush_queued_on "$rnn_sha")" != 0 ]; then printf '%s\twhose checks wait for a machine\n' "$rnn_p"; return 0; fi ;;
    esac
  done
  rnn_d=$(rush_deploy_waiting)
  [ -z "$rnn_d" ] || printf '%s\twhose deploy waits for a machine\n' "$rnn_d"
  return 0
}

# rush_pause_record PR RUN HEAD FOR: remember one paused run on GitHub as a ref; never fatal.
rush_pause_record() {
  [ -n "${3:-}" ] || return 0
  gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/$(rush_paused_ref "$1" "$2" "$(date +%s)" "$4")" -f sha="$3" >/dev/null 2>&1 || true
  return 0
}

# rush_paused_load: once a drain, the pauses remembered on GitHub join rush.paused, so a run that ended early has
# its pauses started again by the next, on whatever machine. One call a drain; none after.
rush_paused_load() {
  rpl_id=${QUEUE_DRAIN_DEADLINE:-once}
  [ "$(cat "$flaky_dir/rush.refs-read" 2>/dev/null || true)" != "$rpl_id" ] || return 0
  printf '%s\n' "$rpl_id" > "$flaky_dir/rush.refs-read" 2>/dev/null || true
  rpl_refs=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/paused-" --jq '.[].ref' 2>/dev/null | tr -d '\r' || true)
  [ -n "$rpl_refs" ] || return 0
  rush_paused_rows "$rpl_refs" | while IFS="$tab" read -r rpl_pr rpl_run rpl_at rpl_head rpl_for; do
    [ -n "$rpl_run" ] || continue
    grep -qx "$rpl_run" "$flaky_dir/rush.cancelled" 2>/dev/null && continue
    printf '%s\n' "$rpl_run" >> "$flaky_dir/rush.cancelled"
    printf '%s\t%s\t%s\t%s\t%s\n' "$rpl_pr" "$rpl_run" "$rpl_at" "$rpl_head" "$rpl_for" >> "$flaky_dir/rush.paused"
  done
  return 0
}

# rush_paused_clear: the pauses have been started again; their refs go.
rush_paused_clear() {
  gh api "repos/{owner}/{repo}/git/matching-refs/queue/paused-" --jq '.[].ref' 2>/dev/null | tr -d '\r' | while read -r rpc_ref; do
    [ -n "$rpc_ref" ] || continue
    gh_write api -X DELETE "repos/{owner}/{repo}/git/${rpc_ref}" >/dev/null 2>&1 || true
  done
  return 0
}

# rush_unpaused OPEN: the drain's rows without the changes paused for a rush: their cancelled checks are a pause,
# never a failure, so the drain neither re-runs them early nor names them as needing attention.
rush_unpaused() {
  if [ ! -s "$flaky_dir/rush.paused" ]; then printf '%s\n' "$1"; return 0; fi
  printf '%s\n' "$1" | awk -F'\t' -v p=" $(cut -f1 "$flaky_dir/rush.paused" | tr '\n' ' ') " '!NF || index(p, " " $1 " ") == 0'
}

# rush_next_standing NEXT: the Land next changes that still keep the pauses, NEXT itself until the oldest pause is
# older than QUEUE_RUSH_WAIT_MINUTES (60, one full check's time): a rush that cannot land never pauses the rest
# forever (#3073). The pause's own time is in its record, so this holds across runs.
rush_next_standing() {
  rns_old=$({ cat "$flaky_dir/rush.paused" 2>/dev/null || true; } | awk -F'\t' '$3 ~ /^[0-9]+$/ && (o == "" || $3 < o) { o = $3 } END { print o }')
  if [ "$(rush_stuck "$rns_old" "$(date +%s)" "${QUEUE_RUSH_WAIT_MINUTES:-60}")" = yes ]; then return 0; fi
  printf '%s' "${1:-}"
}

# rush_next_tick NEXT: the tick when no Land now stands. Pauses while a rushed change would wait for a machine,
# keeps the pauses while one still stands, and starts them again once none does.
rush_next_tick() {
  rnt_need=$(rush_next_need "${1:-}")
  rnt_dep=""; [ ! -s "$flaky_dir/rush.deploy" ] || rnt_dep=deploy
  case "$(rush_resume_step "" "$(rush_next_standing "${1:-}")" "$rnt_dep" "$rnt_need")" in
    pause) rush_pause_others "${1:-} ${rnt_need%%	*}" "${rnt_need#*	}" "${rnt_need%%	*}" ;;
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
# QUEUE_RUSH_GATHER_MINUTES, 20). Otherwise each Land next change the pick holds goes to its front.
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
# machine ahead of ordinary checks: looked at once, a little after it was asked for, and at every tick after.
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
  [ -z "$(rush_deploy_waiting)" ] || rush_pause_others "$2" "whose deploy waits for a machine" "$rda_for"
  return 0
}

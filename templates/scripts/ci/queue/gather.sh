#!/bin/sh
# The batch's own record (what the Queue tab reads) and how it gathers changes
# until its run really starts (spec 009). Sourced by queue/batch.sh; functions only.

# The batch as it changes shape, for publish-state.sh (spec 001): one line
# per fact in batch.state ("stage\tS", "branch\tB", "pr\tN", "run\tID",
# "member\tN\tTITLE\tSTATE", "dropped\tN\tTITLE\tWHY"); later lines win.
# batch_note writes one; batch_moment publishes it (see batch_publish), and a
# moment held back goes with the next publish.
batch_note() {
  bn_line=""
  for bn_f in "$@"; do bn_line="$bn_line${bn_line:+	}$(printf '%s' "$bn_f" | tr '\t\r\n' '   ')"; done
  printf '%s\n' "$bn_line" >> "$flaky_dir/batch.state" 2>/dev/null || true
}
# batch_publish [now [capped]]: a publish takes minutes on a busy machine, and a batch that waited for each never reached
# its run (#3618, #6016). While members join, and at the cut, the picture is sent beside the batch (#6119): one at a time,
# while members join at most once every QUEUE_BATCH_PUBLISH_SECONDS (300), one asked for meanwhile marked for the next
# look (publish.pending). A change of stage after the cut is sent at once, after batch_picture_wait.
batch_publish() {
  bp_now=$(date +%s)
  [ "${1:-}" = now ] || [ $((bp_now - ${bp_last:-0})) -ge "${QUEUE_BATCH_PUBLISH_SECONDS:-300}" ] || return 0
  if [ "${1:-}" = now ] && [ "${2:-}" != capped ]; then
    publish_now batch; bp_last=$(date +%s)
    b_told=$(( ${b_told:-0} + bp_last - bp_now )); [ "$b_told" -gt 0 ] || b_told="" # empty, not 0: the lap line names it only when there was one
    b_asm_skip=$(( ${b_asm_skip:-0} + bp_last - bp_now )) # the queue's own bookkeeping is not the batch's assembly time (#5458)
  elif [ -n "${bp_pid:-}" ] && kill -0 "$bp_pid" 2>/dev/null; then
    printf '%s\n' "$bp_now" > "$flaky_dir/publish.pending" 2>/dev/null || true
  else
    bp_pid=""; batch_picture & bp_pid=$!; bp_last=$bp_now
  fi
}
# batch_picture: one picture, cut off after QUEUE_BATCH_PICTURE_SECONDS (300), said and marked for the next look.
batch_picture() {
  bp_cap=${QUEUE_BATCH_PICTURE_SECONDS:-300}; bp_from=$(date +%s)
  QUEUE_PUBLISH_SECONDS=$bp_cap; publish_now batch
  bp_took=$(( $(date +%s) - bp_from )); [ "$bp_took" -ge "$bp_cap" ] || return 0
  say "The picture for the Queue page was cut off after $bp_took s; the next one carries it."
  printf '%s\n' "$bp_from" > "$flaky_dir/publish.pending" 2>/dev/null || true
}
# batch_picture_wait: before a later publish, so an older picture never lands on a newer one. At most
# QUEUE_BATCH_PICTURE_WAIT (60) seconds: past that the later one is not sent over it, only marked for the next look.
batch_picture_wait() {
  bpw=0; while kill -0 "$bp_pid" 2>/dev/null; do
    [ "$bpw" -lt "${QUEUE_BATCH_PICTURE_WAIT:-60}" ] || { date +%s > "$flaky_dir/publish.pending" 2>/dev/null || true; return 1; }
    sleep 1; bpw=$((bpw + 1))
  done; bp_pid=""
}
# batch_prefetch PRS: every member's head in one fetch, so each is not asked of GitHub on its own, twice (#6119). One
# that cannot be had this way is fetched by itself, as before (fetch_pr_head, queue/choose.sh).
batch_prefetch() {
  pf_specs=""; for pf_n in $1; do pf_specs="$pf_specs +refs/pull/$pf_n/head:refs/queue/pr-$pf_n"; done
  [ -z "$pf_specs" ] || gitb -C "$wt" fetch -q origin $pf_specs 2>/dev/null || true
}
# batch_member_in: called as a member merges into the batch, before b_merged counts it. The first one starts the assembly window (#5458): the cut,
# the main type-check and the first member's own work were once counted in it, and one member then used it up.
batch_member_in() {
  [ "${b_merged:-0}" -ge 1 ] || { b_asm_start=$(date +%s); b_asm_skip=0; }
}
# batch_assembly_counted: the seconds of the assembly window used so far: since the first member merged, less the batch's own publishes.
batch_assembly_counted() { echo $(( $(date +%s) - ${b_asm_start:-$(date +%s)} - ${b_asm_skip:-0} )); }
# batch_assembly_say PR TODO: once, when the window closes: how long it ran, how many members it took, and the green changes left for the next batch.
batch_assembly_say() {
  [ -z "${b_asm_said:-}" ] || return 0
  b_asm_said=yes; bas_left=0; bas_on=""
  for bas_n in $2; do [ "$bas_n" != "$1" ] || bas_on=yes; [ -z "$bas_on" ] || bas_left=$((bas_left + 1)); done
  say "The batch stopped taking changes: $(batch_assembly_counted) s of its ${QUEUE_ASSEMBLY_MINUTES:-8} minutes went on merging, checking and waiting for $b_merged member(s) ($((${b_asm_skip:-0})) s spent telling SipNShip are not counted); $bas_left green change(s) wait for the next batch."
}
# At "testing" the batch is in its run, so the rest wait their turn; at "landed" they start again (queue/turn.sh).
batch_moment() {
  batch_note stage "$1"
  case "$1" in testing) ! command -v turn_now >/dev/null 2>&1 || turn_now ;; landed) ! command -v turn_release_for >/dev/null 2>&1 || turn_release_for "$(rush_batch_pr)" ;; esac
  case "$1" in building|gathering) batch_publish ;; cut) batch_publish now capped ;; *) batch_publish now ;; esac
}
# batch_out PR WHAT WHY: a member that does not go in, said and published.
batch_out() {
  batch_line "$1" "$2" "$3"
  batch_note dropped "$1" "$(pr_field "$1" 3)" "$2${3:+: $3}"
  batch_publish
}

# batch_in_main WT HEAD: succeeds when main, read again just now, already holds HEAD. A change another batch landed a minute ago is
# still open on GitHub until that batch has settled it, and merging a head main holds does nothing, so it went into the new batch
# as a member and closed it for having landed (#4845). A main that cannot be read says no: the member goes in and the last look
# before the batch merges still catches it.
batch_in_main() {
  fetch_base >/dev/null 2>&1 || return 1
  gitb -C "$1" merge-base --is-ancestor "$2" "origin/$base" 2>/dev/null
}

# gather_joinable PENDING RUNNING KNOWN: of the changes still in their quick checks, how many can join the batch in time:
# "JOINABLE QUEUED". PENDING is their head commits; RUNNING the head commits whose CI run is in progress on a machine;
# KNOWN is "yes" when RUNNING was read, "no" when the read failed (then every one is waited for, as before the rule).
gather_joinable() {
  if [ "${3:-no}" != yes ]; then printf '%s 0\n' "$(printf '%s\n' $1 | grep -c .)"; return 0; fi
  printf '%s\n' $1 | awk -v run=" $(printf '%s ' $2 | tr '\n' ' ')" 'NF { if (index(run, " " $1 " ")) j++; else q++ } END { printf "%d %d\n", j, q }'
}

# gather_not_running PENDING RUNNING: the head commits of PENDING that no run in progress (RUNNING) names, one a line.
gather_not_running() {
  printf '%s\n' $1 | awk -v run=" $(printf '%s ' $2 | tr '\n' ' ')" 'NF && !index(run, " " $1 " ") { print $1 }'
}

# gather_parts_running STATES: "yes" when a part of a change's checks is running on a machine by its own words on the head
# (STATES: "CONTEXT<TAB>STATE<TAB>DESCRIPTION" a line, newest first, as the statuses list gives them): the newest word of
# "CI passed" or of a "CI part: NAME" is pending and says it is running or reading. A part that only waits in line
# ("Waiting for a machine in line", "Waiting for SipNShip's line ...") is not running. "no" otherwise. Pure.
gather_parts_running() {
  printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' '
    NF >= 2 && !($1 in seen) { seen[$1] = 1
      if (($1 == "CI passed" || $1 ~ /^CI part: /) && $2 == "pending" && $3 ~ /^(Running|Reading)/) run = 1 }
    END { print run ? "yes" : "no" }'
}

# gather_say_queued N: the one plain line when the window ends at once because the only changes left cannot join in time.
gather_say_queued() {
  printf 'No other change can join in time: %s %s still waiting for a machine to start %s quick checks, so the batch goes now.\n' "$1" "$([ "$1" = 1 ] && echo change || echo changes)" "$([ "$1" = 1 ] && echo its || echo their)"
}

# gather_look: read the open changes aimed at the base once, for the gathering
# batch (spec 009): "pending<TAB>N" for how many are still in their quick checks,
# then "ready<TAB>NUMBER" for each whose checks passed and that is not a draft
# and not a batch itself. One REST list, one rollup each. A change the round sets
# aside (held_reason: paused, or held by a label or a "Queue: hold" line) can never
# join this batch, so it is neither waited for nor offered (#4591); its labels and
# body come in the same list, and the rule is the round's own. A change still in its quick checks is waited for only
# while those checks are running on a machine (#3879): one whose checks are queued for a machine, or not asked for
# yet, cannot turn green inside the window (the batch itself is among those holding machines), so it is counted on
# a line of its own, "queued<TAB>N", and not as pending. The running ones come from one more list call, of the CI
# workflow's runs in progress (head commits); when it fails every pending change is waited for, as before.
gather_open_members() {
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$QUEUE_BATCH_JQ"'.[] | select(is_batch) | .body' 2>/dev/null | batch_members "$(cat)"
}
# gather_drop_carried READY CARRIED: the ready numbers (space separated) that no open batch carries.
gather_drop_carried() {
  gdc_c=" $(printf '%s' "$2" | tr '\n' ' ') "; gdc_o=""
  for gdc_n in $1; do case "$gdc_c" in *" $gdc_n "*) ;; *) gdc_o="$gdc_o $gdc_n" ;; esac; done
  printf '%s' "$gdc_o"
}
gather_look() {
  gl_pend=0; gl_ready=""; gl_pshas=""
  gl_list=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$QUEUE_BATCH_JQ"'.[] | select(.draft == false and .base.ref == "'"$base"'" and (is_batch | not)) | "\(.number):\(.head.sha)\u001f\([.labels[].name] | join(","))\u001f\((.body // "") | gsub("[\r\n]+"; " | "))"' 2>/dev/null | tr -d '\r') || gl_list=""
  while IFS="$(printf '\037')" read -r gl_row gl_labels gl_body; do
    [ -n "$gl_row" ] || continue
    gl_n=${gl_row%%:*}; gl_s=${gl_row#*:}
    [ -z "$(held_reason "$(printf '%s' "$gl_labels" | tr ',' '\n')" "$(printf '%s' "$gl_body" | sed 's/ | /\
/g')")" ] || continue
    case "$(pr_rollup "$gl_s")" in green) gl_ready="$gl_ready $gl_n" ;; pending) gl_pend=$((gl_pend + 1)); gl_pshas="$gl_pshas $gl_s" ;; esac
  done <<GL_EOF
$gl_list
GL_EOF
  # A change an open batch already carries is that batch's, never offered to this one: a halved red batch's first half was open
  # while its changes turned ready here, and the batch built from them was closed two minutes later (#4973).
  [ -z "$gl_ready" ] || gl_ready=$(gather_drop_carried "$gl_ready" "$(gather_open_members)")
  gl_queued=0
  if [ "$gl_pend" -gt 0 ]; then
    if gl_run=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?status=in_progress&per_page=100" --jq '.workflow_runs[].head_sha' 2>/dev/null); then gl_known=yes; gl_run=$(printf '%s\n' "$gl_run" | tr -d '\r'); else gl_known=no; gl_run=""; fi
    gl_j=$(gather_joinable "$gl_pshas" "$gl_run" "$gl_known"); gl_pend=${gl_j%% *}; gl_queued=${gl_j##* }
    # On the line for build machines a change's checks run by dispatch, which has no pull request run of its own: its words on its head
    # say whether a part is running or still waits in line. One read of them for each change the first read called queued; one that
    # cannot be read is waited for, as before.
    if [ "$gl_known" = yes ] && [ "$gl_queued" -gt 0 ]; then
      for gl_x in $(gather_not_running "$gl_pshas" "$gl_run"); do
        if gl_st=$(gh api "repos/{owner}/{repo}/commits/$gl_x/statuses?per_page=100" --jq '.[] | select(.state != "pending" or (.created_at // "" | . == "" or fromdateiso8601 > now - 10800)) | [.context, .state, (.description // "")] | @tsv' 2>/dev/null); then
          [ "$(gather_parts_running "$gl_st")" = yes ] || continue
        fi
        gl_pend=$((gl_pend + 1)); gl_queued=$((gl_queued - 1))
      done
    fi
  fi
  printf 'pending\t%s\n' "$gl_pend"
  [ "$gl_queued" -le 0 ] || printf 'queued\t%s\n' "$gl_queued"
  for gl_n in $gl_ready; do printf 'ready\t%s\n' "$gl_n"; done
}

# A batch has a size (#3638): every green change at once made a batch of eighteen that took most of an hour to put
# together, and one unanswered call then sent all eighteen back. A batch takes the first QUEUE_BATCH_MAX (8) and the
# rest go in the next one, so a long line lands as several batches. batch_cap LIST prints the ones that go in,
# batch_over LIST the ones that wait. The halves of a red batch are fixed sets and are never cut.
# batch_assembly_over: yes when the batch has taken its time to put together (#3599): a line of changes once took the
# drain's whole working time to merge in, ran out, and threw away what was built. After QUEUE_ASSEMBLY_MINUTES (8), or
# when the drain's working time (QUEUE_DRAIN_DEADLINE, set by the drain) has three minutes left, the batch takes no
# more and opens what it has built; the rest are the next batch's. A batch with no member yet is never over.
batch_assembly_over() {
  [ -z "${QUEUE_HALVING:-}" ] && [ "${b_merged:-0}" -ge 1 ] || return 1
  bao_now=$(date +%s)
  [ $((bao_now - ${b_asm_start:-$bao_now} - ${b_asm_skip:-0})) -lt $(( ${QUEUE_ASSEMBLY_MINUTES:-8} * 60 )) ] || return 0
  [ -z "${QUEUE_DRAIN_DEADLINE:-}" ] || [ $((QUEUE_DRAIN_DEADLINE - bao_now)) -gt 180 ] || return 0
  return 1
}
# batch_judged_nothing RUN: yes when the failed jobs of RUN say nothing in the change was judged (GitHub did not answer,
# a machine was lost, a job was cut off), and show no other error. Such a red part is the run's, not the batch's.
batch_judged_nothing() {
  jn_log=$(gh run view "$1" --log-failed 2>/dev/null | tr -d '\r') || return 1
  printf '%s\n' "$jn_log" | grep -qiE 'Nothing in the change was judged|lost communication with the server|runner has received a shutdown signal' || return 1
  [ -z "$(printf '%s\n' "$jn_log" | grep '##\[error\]' | grep -viE 'Nothing in the change was judged|lost communication|shutdown signal|Process completed with exit code' | head -n 1)" ]
}
# batch_rerun_wanted ROLLUP: whether the batch's failed run is started again: a stopped run (batch_cancel_step), or, once,
# one whose only red part judged nothing (#3635). The batch stays open and waits on it; nothing is closed for it.
batch_rerun_wanted() {
  [ "$(batch_cancel_step "$1" "$batch_cancel_tries" "${QUEUE_CANCEL_RETRIES:-2}")" = retry ] && return 0
  [ "${batch_judged_tries:-0}" -lt 1 ] || return 1
  jn_run=$(latest_run "$branch"); jn_id=${jn_run%%	*}
  [ -n "$jn_id" ] && batch_judged_nothing "$jn_id" || return 1
  batch_judged_tries=1
}
batch_max() { echo "${QUEUE_BATCH_MAX:-8}"; }
# batch_one_serial CARRIED: "yes" when the one member left in a batch is merged serially, on its own green run, instead
# of opening a batch of one. Never inside a red batch's halving, nor under "!prove-once" (#3863), where its own checks do
# not run the tests: there it opens a batch of one and waits for that batch's own full run and required check
# (batch_first_wait), as one-member batches #3692 and #3702 landed. "no" otherwise, and for none or several. Never fails.
batch_one_serial() {
  if [ -n "$1" ] && [ -z "${QUEUE_HALVING:-}" ] && [ "$(prove_once_on "${rules:-}")" != yes ] && [ "$(printf '%s\n' "$1" | grep -c .)" -eq 1 ]; then echo yes; else echo no; fi
}
batch_cap() { if [ -n "${QUEUE_HALVING:-}" ]; then printf '%s\n' $1; else printf '%s\n' $1 | head -n "$(batch_max)"; fi | tr '\n' ' ' | sed 's/ $//'; }
batch_over() { [ -z "${QUEUE_HALVING:-}" ] || return 0; printf '%s\n' $1 | tail -n "+$(( $(batch_max) + 1 ))"; }

# gather_more: after a pass of the member loop, look for changes that finished
# their quick checks meanwhile and set gather_todo to them (empty when the run
# should start now): the batch takes changes until no change is still in its
# quick checks or five minutes have passed since the first member joined
# (gather_step). Halves of a red batch are fixed sets and never gather.
gather_more() {
  [ -n "$gather_first" ] || [ -z "$carried" ] || gather_first=$(date +%s)
  gather_todo=""
  # Only a drain gathers: a batch a person names takes what it was given (#6912). Land now on several takes no one else either.
  [ -n "$gather_first" ] && [ -n "${QUEUE_IN_DRAIN:-}" ] && [ -z "${QUEUE_HALVING:-}" ] && [ -z "${QUEUE_RUSH_ONLY:-}" ] || return 0
  [ "${b_merged:-0}" -lt "$(batch_max)" ] && ! batch_assembly_over || return 0 # full: its run starts now
  while :; do
    gl_out=$(gather_look)
    gather_todo=$(gather_unblamed "$(gather_late "$(printf '%s\n' "$gl_out" | sed -n 's/^ready\t//p')" "$gather_have")")
    gather_todo=$(printf '%s\n' $gather_todo | head -n "$(( $(batch_max) - ${b_merged:-0} ))")
    [ -z "$gather_todo" ] || { b_total=$((b_total + $(printf '%s\n' $gather_todo | grep -c .))); return 0; }
    gm_pend=$(printf '%s\n' "$gl_out" | sed -n 's/^pending\t//p'); gm_queued=$(printf '%s\n' "$gl_out" | sed -n 's/^queued\t//p')
    if [ "$(gather_step "$gm_pend" "$gather_first" "$(date +%s)")" != wait ]; then
      if [ "${gm_pend:-0}" -le 0 ] && [ "${gm_queued:-0}" -gt 0 ]; then gather_say_queued "$gm_queued"; fi
      return 0
    fi
    batch_moment gathering; sleep "${QUEUE_GATHER_SLEEP:-30}"
  done
}

# The round's list is read once at its start, and the batch is cut minutes later (#5459). QUEUE_LIST_AT is the second
# that list was made (merge-queue.sh, a drain only); a batch a person names by hand has none and takes no one else here.

# gather_unblamed LIST: LIST without the changes a failed batch pointed at, which wait for a new push (queue/red.sh),
# and without those that carry such a change's commits.
gather_unblamed() {
  gu_sus=""; ! command -v red_suspects >/dev/null 2>&1 || gu_sus=$(red_suspects)
  if [ -z "$gu_sus" ] || [ -z "$(printf '%s' "$1" | tr -d ' \n')" ]; then printf '%s\n' $1 | sed '/^$/d' | tr '\n' ' '; return 0; fi
  gu_rows=$(for gu_n in $1; do printf '%s\tfalse\t%s\t%s\n' "$gu_n" "$(pr_field "$gu_n" 2)" "$base"; done)
  gu_rows=$(drop_suspects "$gu_rows" "$gu_sus")
  ! command -v red_stack_drop >/dev/null 2>&1 || gu_rows=$(red_stack_drop "$gu_rows")
  printf '%s\n' "$gu_rows" | awk -F'\t' 'NF { print $1 }' | tr '\n' ' '
}
# gather_green_at SHA: the second the summary check passed on SHA, from its check run, else its status; nothing when neither says.
gather_green_at() {
  gg_name=${QUEUE_SUMMARY_CHECK:-CI passed}
  gg_iso=$(gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq '[.check_runs[] | select(.name == "'"$gg_name"'" and .conclusion == "success") | .completed_at // empty] | max // empty' 2>/dev/null | tr -d '\r') || gg_iso=""
  [ -n "$gg_iso" ] || gg_iso=$(gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '[.[] | select(.context == "'"$gg_name"'" and .state == "success") | .created_at] | max // empty' 2>/dev/null | tr -d '\r') || gg_iso=""
  case "$gg_iso" in [0-9][0-9][0-9][0-9]-*) date -d "$gg_iso" +%s 2>/dev/null || true ;; esac
}
gather_clock() { date -d "@$1" '+%-I:%M:%S %p' 2>/dev/null || true; }

# gather_again: just before the cut, when the round's list is more than QUEUE_REREAD_SECONDS (120) old, read the open
# changes again and add to prs those that turned green since it was made. Only those: one green before it was left out
# by the round on purpose. b_seen keeps every change this batch was offered, for gather_left_say.
gather_again() {
  b_seen=$prs
  [ -n "${QUEUE_LIST_AT:-}" ] && [ -z "${QUEUE_RUSH_ONLY:-}${QUEUE_HALVING:-}" ] || return 0
  [ $(( $(date +%s) - QUEUE_LIST_AT )) -ge "${QUEUE_REREAD_SECONDS:-120}" ] || return 0
  ga_ready=$(gather_look | sed -n 's/^ready\t//p')
  for ga_n in $(gather_unblamed "$(gather_late "$ga_ready" "$prs")"); do
    ga_at=$(gather_green_at "$(pr_field "$ga_n" 2)")
    [ -n "$ga_at" ] && [ "$ga_at" -gt "$QUEUE_LIST_AT" ] || continue
    batch_line "$ga_n" "joins this batch" "it turned green after the list was read, $(gather_clock "$ga_at")"
    prs="$prs $ga_n"; b_seen="$b_seen $ga_n"
  done
  return 0
}

# gather_left_say: once the batch has stopped taking changes, one line for each green, unheld change it was never offered
# and why, so a change that waits for the next batch is never silent. A change it was offered has its own line already.
gather_left_say() {
  [ -n "${QUEUE_LIST_AT:-}" ] && [ -z "${QUEUE_HALVING:-}" ] || return 0
  ls_ready=$(gather_look | sed -n 's/^ready\t//p')
  for ls_n in $(gather_late "$ls_ready" "${b_seen:-} ${gather_have:-}"); do
    [ -z "$(batch_member_hold_why "$ls_n")" ] || continue
    ls_at=$(gather_green_at "$(pr_field "$ls_n" 2)"); ls_why=""
    if [ -z "$(printf '%s' "$(gather_unblamed "$ls_n")" | tr -d ' ')" ]; then ls_why="it waits for a new push, since a failed batch pointed at it"
    elif [ -n "${QUEUE_RUSH_ONLY:-}" ]; then ls_why="this batch takes only the changes it was asked for"
    elif [ "${b_merged:-0}" -ge "$(batch_max)" ]; then ls_why="this batch is full at $(batch_max) changes"
    elif batch_assembly_over; then ls_why="this batch had taken its time to put together"
    fi
    if [ -n "$ls_at" ] && [ "$ls_at" -gt "$QUEUE_LIST_AT" ]; then ls_when="turned green after the list was read, $(gather_clock "$ls_at")"
    else ls_when="green${ls_at:+ since $(gather_clock "$ls_at")}"; ls_why=${ls_why:-the round did not choose it for this batch}; fi
    batch_line "$ls_n" "waits for the next batch" "$ls_when${ls_why:+; $ls_why}"
  done
  return 0
}

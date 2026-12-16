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
# batch_publish [now]: one publish took about two minutes, and one went out for every change the batch looked at,
# held ones too, so a batch of seventeen spent its whole drain telling the Queue tab what it was doing and never
# reached its run (#3618). While members join, the picture goes out at most once every
# QUEUE_BATCH_PUBLISH_SECONDS (300); a change of stage goes out at once.
batch_publish() {
  bp_now=$(date +%s)
  [ "${1:-}" = now ] || [ $((bp_now - ${bp_last:-0})) -ge "${QUEUE_BATCH_PUBLISH_SECONDS:-300}" ] || return 0
  bp_last=$bp_now; publish_now batch
}
# At "testing" the batch is in its run, so the rest wait their turn; at "landed" they start again (queue/turn.sh).
batch_moment() {
  batch_note stage "$1"
  case "$1" in testing) ! command -v turn_now >/dev/null 2>&1 || turn_now ;; landed) ! command -v turn_release_for >/dev/null 2>&1 || turn_release_for "$(rush_batch_pr)" ;; esac
  case "$1" in building|gathering) batch_publish ;; *) batch_publish now ;; esac
}
# batch_out PR WHAT WHY: a member that does not go in, said and published.
batch_out() {
  batch_line "$1" "$2" "$3"
  batch_note dropped "$1" "$(pr_field "$1" 3)" "$2${3:+: $3}"
  batch_publish
}

# gather_look: read the open changes aimed at the base once, for the gathering
# batch (spec 009): "pending<TAB>N" for how many are still in their quick checks,
# then "ready<TAB>NUMBER" for each whose checks passed and that is not a draft
# and not a batch itself. One REST list, one rollup each. A change the round sets
# aside (held_reason: paused, or held by a label or a "Queue: hold" line) can never
# join this batch, so it is neither waited for nor offered (#4591); its labels and
# body come in the same list, and the rule is the round's own.
gather_look() {
  gl_pend=0; gl_ready=""
  gl_list=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select(.draft == false and .base.ref == "'"$base"'" and ((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below")) | not)) | "\(.number):\(.head.sha)\u001f\([.labels[].name] | join(","))\u001f\((.body // "") | gsub("[\r\n]+"; " | "))"' 2>/dev/null | tr -d '\r') || gl_list=""
  while IFS="$(printf '\037')" read -r gl_row gl_labels gl_body; do
    [ -n "$gl_row" ] || continue
    gl_n=${gl_row%%:*}; gl_s=${gl_row#*:}
    [ -z "$(held_reason "$(printf '%s' "$gl_labels" | tr ',' '\n')" "$(printf '%s' "$gl_body" | sed 's/ | /\
/g')")" ] || continue
    case "$(pr_rollup "$gl_s")" in green) gl_ready="$gl_ready $gl_n" ;; pending) gl_pend=$((gl_pend + 1)) ;; esac
  done <<GL_EOF
$gl_list
GL_EOF
  printf 'pending\t%s\n' "$gl_pend"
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
  [ $((bao_now - ${b_asm_start:-$bao_now})) -lt $(( ${QUEUE_ASSEMBLY_MINUTES:-8} * 60 )) ] || return 0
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
  [ -n "$gather_first" ] && [ -z "${QUEUE_HALVING:-}" ] && [ -z "${QUEUE_RUSH_ONLY:-}" ] || return 0 # Land now on several takes no one else
  [ "${b_merged:-0}" -lt "$(batch_max)" ] && ! batch_assembly_over || return 0 # full: its run starts now
  while :; do
    gl_out=$(gather_look)
    gather_todo=$(gather_late "$(printf '%s\n' "$gl_out" | sed -n 's/^ready\t//p')" "$gather_have")
    gather_todo=$(printf '%s\n' $gather_todo | head -n "$(( $(batch_max) - ${b_merged:-0} ))")
    [ -z "$gather_todo" ] || { b_total=$((b_total + $(printf '%s\n' $gather_todo | grep -c .))); return 0; }
    [ "$(gather_step "$(printf '%s\n' "$gl_out" | sed -n 's/^pending\t//p')" "$gather_first" "$(date +%s)")" = wait ] || return 0
    batch_moment gathering; sleep "${QUEUE_GATHER_SLEEP:-30}"
  done
}

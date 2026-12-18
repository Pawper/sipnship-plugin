section 'a drain that only saw a batch in its run skips the unsticking tail (queue, #3879)'
# Maya's rooftop-garden project. The cost is said as steps skipped, never as a clock: each case counts how many times the tail's unsticking step ran.
sk_dir=$(mktemp -d)
sk_mq="$root/templates/scripts/ci/merge-queue.sh"
sk_line=$(grep -n 'drain_over_budget.*|| unstick_one$' "$sk_mq" | head -n 1 | cut -d: -f2- | sed 's/^ *//')
# sk_tail ENDED_IN_RUN D_BEGIN D_END HELD_MERGED: runs the tail's real line with stand-ins, prints what ran.
sk_tail() (
  say() { printf 'said: %s\n' "$*"; }
  drain_over_budget() { echo no; }
  unstick_one() { echo "ran: unstick_one"; }
  . "$root/templates/scripts/ci/queue/wait.sh"
  [ "$1" != yes ] || drain_ended_in_run=yes
  d_begin=$2; d_end=$3; held_merged=${4:-no}; d_start=0; drain_minutes=30
  eval "$sk_line"
)
eq "ended only for a batch in its run, nothing merged: the unsticking step does not run, and says why" "said: Unsticking: left to the drain that lands the batch, whose full run is going; nothing could be started now." "$(sk_tail yes aaa111 aaa111)"
eq "ended for a batch in its run but main moved in an earlier round: the whole tail runs" "ran: unstick_one" "$(sk_tail yes aaa111 bbb222)"
eq "a drain that was not ended by a batch in its run runs the step, merged or not" "ran: unstick_one ran: unstick_one" "$(sk_tail no aaa111 aaa111 | tr '\n' ' ' | sed 's/ $//') $(sk_tail no aaa111 bbb222 | tr '\n' ' ' | sed 's/ $//')"
eq "without a read of main the step runs, never skipped on a guess" "ran: unstick_one" "$(sk_tail yes '' '')"
# The same decision where the drain says it: batch_in_run_ends marks the drain, and only when it ends it.
eq "batch_in_run_ends marks the drain as ended by a batch in its run" "yes" "$( (say() { :; }; . "$root/templates/scripts/ci/queue/wait.sh"; batch_in_run_ends "4807" 2; echo "$drain_ended_in_run") | tail -n 1)"
eq "with no batch members it neither ends the drain nor marks it" "1 " "$( (say() { :; }; . "$root/templates/scripts/ci/queue/wait.sh"; batch_in_run_ends "" 2; echo "$? ${drain_ended_in_run:-}") | tail -n 1)"
# What stays: the held steps (they wake a waiting session whose wait ended another way) and the re-read of findings run on every tail.
eq "the held steps are not guarded" "1" "$(grep -c 'drain_over_budget.* || held_steps$' "$sk_mq")"
eq "the re-read of the findings is not guarded" "1" "$(grep -c 'attention_recheck "\$attention"' "$sk_mq")"
eq "the scripts and their plugin copies are the same" "same same" "$( [ -f "$root/../scripts/ci/merge-queue.sh" ] && cmp -s "$root/templates/scripts/ci/merge-queue.sh" "$root/../scripts/ci/merge-queue.sh" || [ ! -f "$root/../scripts/ci/merge-queue.sh" ] && echo same) $( [ -f "$root/../scripts/ci/queue/wait.sh" ] && cmp -s "$root/templates/scripts/ci/queue/wait.sh" "$root/../scripts/ci/queue/wait.sh" || [ ! -f "$root/../scripts/ci/queue/wait.sh" ] && echo same)"
eq "merge-queue.sh did not grow, since it may only shrink" "1" "$([ "$(wc -l < "$sk_mq" | tr -d ' ')" -le 362 ] && echo 1 || echo 0)"

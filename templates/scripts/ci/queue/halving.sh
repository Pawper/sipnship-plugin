#!/bin/sh
# A red batch's halves, asked for and left for a wake (#4413). Sourced by scripts/ci/merge-queue.sh after queue/halve.sh; functions only.
# The first half's run is asked for and the queue ends; what is still to run is kept on the half's pull request note
# (queue/wake-batch.sh) and gone on with by the next queue (halving_advance).

# halving_by_wake: "yes" when a red batch's halves are asked for and left for a wake, not run one after the other by
# this process: the same condition under which a batch itself ends once its run is asked for (batch_wake_ends).
halving_by_wake() {
  if command -v batch_wake_ends >/dev/null 2>&1; then batch_wake_ends; else echo no; fi
}

# halving_started: whether the half last run by batch_half_run was left for a wake (its note posted, its run going).
halving_started() { [ -f "$flaky_dir/half.left" ]; }

# halving_advance CHAIN PREV_RC WHY: goes on with the halves still to run. CHAIN is entries joined by "|", each its
# members joined by ",", the half's own sibling marked "sib:"; PREV_RC is how the half before ended (0 landed). A
# sibling that is one pull request after a half that landed is the culprit with no run (halving_next's rule); any other
# group is started as a batch of its own with the rest of the chain, which is kept on its note. Returns when a half was
# left for a wake (its finish starts the next queue, which calls this again) or the chain is empty. Never waits.
halving_advance() {
  ha_chain=${1:-}; ha_prev=${2:-1}; ha_why=${3:-}
  while [ -n "$ha_chain" ]; do
    ha_head=${ha_chain%%|*}
    case "$ha_chain" in *"|"*) ha_chain=${ha_chain#*|} ;; *) ha_chain="" ;; esac
    ha_sib=no; case "$ha_head" in sib:*) ha_sib=yes; ha_head=${ha_head#sib:} ;; esac
    ha_members=$(printf '%s' "$ha_head" | tr ',' ' ' | sed 's/^ *//; s/ *$//')
    ha_was=$ha_members; halving_open "$ha_members" # the mark is read against the changes as they are now (#4964)
    [ -n "$ha_members" ] || continue
    [ "$ha_members" = "$ha_was" ] || ha_sib=no # a half that lost a change proves nothing by comparison: it runs
    ha_single=yes; case "$ha_members" in *" "*) ha_single=no ;; esac
    if [ "$ha_sib" = yes ] && [ "$ha_prev" = 0 ] && [ "$ha_single" = yes ]; then
      echo "The half before it landed green and #$ha_members is the only change left in its half, so it is the one that broke the batch."
      queue_note_post "$ha_members" "$(halving_say "$ha_members" "$ha_why" "$(red_with_say "$ha_members")")" >/dev/null 2>&1 || true
      batch_suspect "$ha_members" "${ha_why:-the batch went red with it and green without it}" # proven by the comparison, so held whether or not the failure can be read
      batch_line "$ha_members" "dropped" "the batch went red with it and green without it${ha_why:+ ($ha_why)}"
      batch_line "$ha_members" "waits for a new push" "it is not landed on its pull request checks alone; they do not run the tests"
      ha_prev=1
      continue
    fi
    ha_rc=0; QUEUE_HALF_WHY="$ha_why" batch_half_run "$ha_members" "$ha_chain" || ha_rc=$?
    if halving_started; then return 0; fi
    ha_prev=$ha_rc
  done
  return 0
}

# halving_open MEMBERS: sets ha_members to those of MEMBERS still open and free, and says each one left out: a mark
# written hours ago may name a change that has since landed, closed or been paused (#4964). One that cannot be read is
# kept; its own batch reads it again.
halving_open() {
  ho_keep=""
  for ho_pr in $1; do
    ho_st=$(gh api "repos/{owner}/{repo}/pulls/$ho_pr" --jq '"\(.state) \(.merged) \([.labels[].name | ascii_downcase] | index("queue:paused") != null)"' 2>/dev/null | tr -d '\r') || ho_st=""
    case "$ho_st" in
      "closed true "*) ho_why="it has already landed" ;;
      "closed "*) ho_why="it has been closed" ;;
      "open "*" true") ho_why="it is paused" ;;
      *) ho_keep="$ho_keep $ho_pr"; continue ;;
    esac
    echo "#$ho_pr is left out of the halves still to run: $ho_why."
  done
  ha_members=${ho_keep# }
}

# batch_half_run MEMBERS: one half, as a batch of its own inside this queue's
# lock; its exit status is the batch's (zero when it landed).
batch_half_run() {
  # By wake (#4413): the half's run is asked for and its batch ends at once, holding no machine; $2 is the chain of
  # halves still to run after it, kept on its pull request's note (queue/wake-batch.sh) for the next queue to read.
  if [ "$(halving_by_wake)" = yes ]; then
    rm -f "$flaky_dir/half.left" 2>/dev/null || true
    QUEUE_IN_DRAIN=1 QUEUE_HALVING=yes QUEUE_BATCH_WAKE=end QUEUE_HALF_CHAIN="${2:-}" QUEUE_HALF_WHY="${QUEUE_HALF_WHY:-}" sh "$0" --batch --base "$base" $1
    return $?
  fi
  QUEUE_IN_DRAIN=1 QUEUE_HALVING=yes QUEUE_HALF_CHAIN= sh "$0" --batch --base "$base" $1
}

# halving_first_by_wake FIRST SECOND INHERITED WHY: a red batch's first half is asked for, and the second goes behind it
# in the chain, with what the red batch itself had waiting after it. When the half was not left for a wake (it ended
# in this process), the chain goes on at once. Sets br_rc to the half's own status.
halving_first_by_wake() {
  hfw_chain="sib:$(printf '%s' "$2" | tr ' ' ',')${3:+|$3}"
  : > "$flaky_dir/half.chain-taken" 2>/dev/null || true
  QUEUE_HALF_WHY="$4" batch_half_run "$1" "$hfw_chain" || br_rc=$?
  if halving_started; then echo "The first half's run is asked for. This queue ends here and holds no machine; the run's finish starts the next, which goes on to #$(printf '%s' "$2" | sed 's/ / #/g') or names the change that broke it."
  else halving_advance "$hfw_chain" "${br_rc:-0}" "$4"; fi
}

# halving_rest_by_wake REST INHERITED WHY: the members left once a culprit was taken out run as one batch, asked for and
# left for a wake, with what was waiting behind the red batch kept on its note.
halving_rest_by_wake() {
  : > "$flaky_dir/half.chain-taken" 2>/dev/null || true
  hrw_rc=0; QUEUE_HALF_WHY="$3" batch_half_run "$1" "$2" || hrw_rc=$?
  halving_started || halving_advance "$2" "$hrw_rc" "$3"
}

#!/bin/sh
# The batch step's own look at the open batches (#3908). Sourced by queue/batch.sh; functions only. A queue run read
# the open batches once, at its start, and never saw one opened after that, by another run or by hand: it cut its own
# branch over the same changes and, on opening, closed the other as superseded, throwing away the minutes its checks
# had run. So the batch step reads them again just before its branch is cut and again just before it is opened. A
# batch is known by its body's marker, never its branch name. The list and the rule for "in its run" are the batch-first
# wait's own (queue/turn.sh: turn_open_batches, turn_batch_live, with QUEUE_TURN_START_MINUTES and
# QUEUE_TURN_BATCH_MINUTES), sourced before this by merge-queue.sh through queue/rush.sh, so the queue has one rule.

# batch_open_step READ LIVES: the rule, pure. READ is "yes" when the list of open batches was read; LIVES is one line a
# batch, "NUMBER<TAB>LIVE", LIVE from turn_batch_live. Prints "unread", or "unread N..." naming the batches that could
# not be read, since a failed read is never "none open"; else "run N..." naming each batch in its run; else "go".
batch_open_step() {
  [ "${1:-}" = yes ] || { echo unread; return 0; }
  bos_un=$(printf '%s\n' "${2:-}" | tr -d '\r' | awk -F'\t' '$1 ~ /^[0-9]+$/ && $2 == "unread" { printf " %s", $1 }')
  [ -z "$bos_un" ] || { echo "unread$bos_un"; return 0; }
  bos_run=$(printf '%s\n' "${2:-}" | tr -d '\r' | awk -F'\t' '$1 ~ /^[0-9]+$/ && $2 == "live" { printf " %s", $1 }')
  if [ -n "$bos_run" ]; then echo "run$bos_run"; else echo go; fi
  return 0
}

# batch_open_read: sets ob_seen to the open batches' numbers. Ends 1, ob_seen empty, when GitHub could not be read.
batch_open_read() {
  ob_seen=""; in_run=""; turn_open_batches # a failed read sets in_run to "unread" (queue/turn.sh)
  [ "${in_run:-}" != unread ] || return 1
  ob_seen=$(printf '%s\n' "${turn_batches:-}" | tr -d '\r' | sed '/^$/d' | tr '\n' ' ')
  return 0
}

# batch_open_gate WHEN: "cut" just before the batch branch is cut, "open" just before the batch is opened. Ends 0 when
# the batch may go on. Ends 1, having said why and set ob_why for its changes, when it must build or open nothing: a
# batch is in its run, or the open batches could not be read. Nothing is closed then. A batch open but not in its run
# is landed or closed as superseded before this one opens, as before, so no change is ever in two open batches.
batch_open_gate() {
  bog_ok=yes; batch_open_read || bog_ok=no
  bog_lives=""
  if [ "$bog_ok" = yes ]; then
    for bog_n in $ob_seen; do bog_lives="$bog_lives$bog_n	$(turn_batch_live "$bog_n")
"; done
  fi
  bog_step=$(batch_open_step "$bog_ok" "$bog_lives")
  case "$1" in cut) bog_not="This batch is not built" ;; *) bog_not="This batch is not opened (its branch is never pushed)" ;; esac
  bog_ns=$(printf '%s' "$bog_step" | sed 's/^[a-z]*//; s/ / #/g; s/^ *//')
  case "$bog_step" in
    go) return 0 ;;
    unread*)
      echo "The open batches could not be read just before this batch was $( [ "$1" = cut ] && echo built || echo opened )${bog_ns:+ (batch $bog_ns)}, and a failed read is never taken as none open. $bog_not, and nothing is closed; the next run tries again."
      ob_why="the open batches could not be read just before this batch opened; it is tried again next run" ;;
    *)
      echo "A batch is in its full run ($bog_ns); nothing else is merged or batched until it lands, so it is never superseded. $bog_not, and nothing is closed; it is tried again once that batch lands."
      ob_why="another batch opened while this one was being built; it is tried again once that one lands" ;;
  esac
  return 1
}

# batch_open_known N: whether batch N was read by the last look, so it may be landed or closed as superseded. One opened
# since then is never closed by a batch that has not opened: ends 1, having said so.
batch_open_known() {
  case " ${ob_seen:-} " in *" $1 "*) return 0 ;; esac
  echo "Batch #$1 opened after this batch's last look at the open batches. It is not closed, and this batch is not opened; it is tried again once that batch lands."
  ob_why="another batch opened while this one was being built; it is tried again once that one lands"
  return 1
}

# batch_open_end: ends the batch step after a stop. Each change already merged into the batch is said to be left for
# later, never "merged", and its own check, cancelled for this batch, is started again unless it belongs to the batch
# that caused the stop or has been paused or held (#3952); the Queue tab's batch is cleared. A stop before the batch
# was cut carried nothing, so it names every change it was asked for (prs), each left for later and why; otherwise,
# inside a red batch's halving, the earlier line "merged into the batch" would stand for each. Exits 4 inside a red
# batch's halving, where 0 would read as a green half and blame the other half; else 0.
batch_open_end() {
  boe_list=$(printf '%s' "${carried:-}" | cut -f1)
  if [ -n "$boe_list" ]; then
    for boe_pr in $boe_list; do
      batch_line "$boe_pr" "left for later" "${ob_why:-this batch was not opened}"
      batch_open_rerun "$boe_pr"
    done
  else
    # Nothing was cut, so no check of theirs was cancelled for this batch: each is named, none is started again.
    for boe_pr in $(printf '%s\n' ${prs:-}); do batch_line "$boe_pr" "left for later" "${ob_why:-this batch was not opened}"; done
  fi
  : > "$flaky_dir/batch.state" 2>/dev/null || true
  : > "$flaky_dir/batch.members" 2>/dev/null || true
  : > "$flaky_dir/now" 2>/dev/null || true
  [ -z "${QUEUE_HALVING:-}" ] || exit 4
  exit 0
}

# batch_open_rerun PR: start PR's own check again when its newest run ended cancelled (the batch cancelled it), unless
# PR is a member of an open batch read by the last look (the batch that caused the stop lands it, or its halving runs it:
# a run of its own competes with that batch for machines), or it has since been paused or held, or that cannot be read.
batch_open_rerun() {
  bor_b=$(pr_field "$1" 1 2>/dev/null) || bor_b=""
  [ -n "$bor_b" ] || return 0
  bor_l=$(gh api "repos/{owner}/{repo}/issues/$1" --jq '[.labels[].name | ascii_downcase] | join(",")' 2>/dev/null) || return 0
  case ",$(printf '%s' "$bor_l" | tr -d '\r')," in *,queue:paused,*|*,queue:hold,*|*,hold,*) echo "  #$1: its own check is not started again while it is paused or held."; return 0 ;; esac
  for bor_x in ${ob_seen:-}; do
    case " $(batch_members "$(gh api "repos/{owner}/{repo}/pulls/$bor_x" --jq '.body // ""' 2>/dev/null)") " in *" $1 "*) echo "  #$1: its own check is not started again; it belongs to batch #$bor_x, which lands it or runs it."; return 0 ;; esac
  done
  bor_r=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$bor_b&per_page=1" --jq '.workflow_runs[0] | "\(.id)\t\(.conclusion // "")"' 2>/dev/null) || return 0
  bor_r=$(printf '%s' "$bor_r" | tr -d '\r')
  case "$bor_r" in
    *"	cancelled") if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/${bor_r%%	*}/rerun-failed-jobs" >/dev/null 2>&1; then echo "  #$1: its own check, cancelled for this batch, is started again."; fi ;;
  esac
  return 0
}

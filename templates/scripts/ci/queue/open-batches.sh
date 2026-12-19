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
  ob_seen=""; ob_stop=""; in_run=""; turn_open_batches # a failed read sets in_run to "unread" (queue/turn.sh)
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
  ob_stop=$1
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
  # Held by a label or by a body line ("Queue: hold", as turn_keep and held.sh read it) is held either way (#3997).
  bor_l=$(gh api "repos/{owner}/{repo}/issues/$1" --jq '([.labels[].name | ascii_downcase] | join(",")) + "\t" + (((.body // "") | gsub("\r"; "") | split("\n") | any(test("^\\s*queue:\\s*hold"; "i"))) | tostring)' 2>/dev/null) || return 0
  bor_l=$(printf '%s' "$bor_l" | tr -d '\r'); bor_h=$(printf '%s' "$bor_l" | cut -s -f2); bor_l=$(printf '%s' "$bor_l" | cut -f1)
  case ",$bor_l," in *,queue:paused,*|*,queue:hold,*|*,hold,*) bor_h=true ;; esac
  [ "$bor_h" != true ] || { echo "  #$1: its own check is not started again while it is paused or held."; return 0; }
  # The batches read by the last look, and the one that caused the stop (ob_stop) when it opened since: its members are
  # its own to land. A batch the superseding loop has closed since lands nothing (its body reads empty here).
  for bor_x in ${ob_seen:-} ${ob_stop:-}; do
    case " $(batch_members "$(gh api "repos/{owner}/{repo}/pulls/$bor_x" --jq 'if .state == "open" then (.body // "") else "" end' 2>/dev/null)") " in *" $1 "*) echo "  #$1: its own check is not started again; it belongs to batch #$bor_x, which lands it or runs it."; return 0 ;; esac
  done
  bor_r=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$bor_b&per_page=1" --jq '.workflow_runs[0] | "\(.id)\t\(.conclusion // "")"' 2>/dev/null) || return 0
  bor_r=$(printf '%s' "$bor_r" | tr -d '\r')
  case "$bor_r" in
    *"	cancelled") if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/${bor_r%%	*}/rerun-failed-jobs" >/dev/null 2>&1; then echo "  #$1: its own check, cancelled for this batch, is started again."; fi ;;
  esac
  return 0
}

# batch_time_up_leave: a queue run whose own time is up never closes a batch whose checks are still going (#3997). The
# batch's wait ended by time (bw_up, queue/rescue.sh) and its required check has not failed: it is left open with its
# checks running, each change says so, and the run ends. The next run takes up the same batch and lands it when its
# checks pass (the settling in merge-queue.sh, old_batch_land); closing it stopped its checks, and the next run built a
# new batch over the same changes and started again, so with the machines full nothing landed. Ends 1, saying nothing,
# when the time was not up or the check failed; else it does not return (exit 0, or 4 inside a red batch's halving).
# The words say what was so (bw_why): checks going, or waiting for a machine when none was online, or for GitHub when
# it was not starting runs; each reason begins "its batch's checks were", which tries_merge (queue/passed.sh) reads.
batch_time_up_leave() {
  [ "${bw_up:-}" = yes ] || return 1
  [ "$(required_on "$batch_sha")" != failed ] || return 1
  btu_b="batch #${batch_pr:-?}"
  case "${bw_why:-time}" in
    no-machine) btu_lead="$btu_b waits for a machine, and none is online"; btu_why="its batch's checks were waiting for a machine, and none was online when this run's time was up; the next run takes it up when one is" ;;
    down) btu_lead="$btu_b waits for GitHub, which is not starting checks just now"; btu_why="its batch's checks were waiting for GitHub to start them when this run's time was up; the next run takes it up" ;;
    *) btu_lead="$btu_b's checks are still going"; btu_why="its batch's checks were still running when this run's time was up; the next run lands it when they pass" ;;
  esac
  echo "This run's time is up while $btu_lead; nothing is wrong with it. It stays open, and the next run takes it up and lands it when its checks pass."
  for btu_pr in $(printf '%s' "${carried:-}" | cut -f1); do batch_line "$btu_pr" "waiting" "$btu_why"; done
  : > "$flaky_dir/batch.state" 2>/dev/null || true
  : > "$flaky_dir/batch.members" 2>/dev/null || true
  : > "$flaky_dir/now" 2>/dev/null || true
  [ -z "${QUEUE_HALVING:-}" ] || exit 4
  exit 0
}

# batch_closed_untried MEMBERS OUT: the changes a closed batch carried that the drain picks again in this very run (#4880):
# every one but OUT, the change that closed it. They were closed out of the batch, not found wanting, so the drain's own
# next round gathers them into a new batch at once rather than count them as tried and leave them to the next run. One
# number a line. Pure.
batch_closed_untried() {
  printf '%s\n' "$1" | tr -d '\r' | cut -f1 | awk -v out="${2:-}" 'NF && $1 != out'
}

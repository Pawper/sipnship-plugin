#!/bin/sh
# The wait from ready to landed is counted. Sourced by scripts/ci/merge-queue.sh;
# functions only (the pure ones take strings; timing_ready and timing_landed
# call gh through the helpers the queue already has).
#
# The run list has no "ready" time, so the wait a change spends between turning
# ready and landing was never counted (specs/009-queue-requests, "A change's
# slow tests run once"). Two small files in the queue's scratch folder:
#
#   ready.tsv    PR, head commit, epoch it turned ready, seconds its quick
#                checks took by themselves. One row each time a head commit
#                is first seen green; a push that turns green again adds a row.
#   timing.tsv   PR, ready epoch, landed epoch, seconds waited, quick seconds.
#                One row for each change that landed, written at its landing.
#
# Nothing here changes what the queue does, and every failure is quiet.

# timing_wait READY LANDED: whole seconds from READY to LANDED, or 0 when
# either is missing or the landing is not after the ready time.
timing_wait() {
  case "${1:-}" in ''|*[!0-9]*) echo 0; return 0 ;; esac
  case "${2:-}" in ''|*[!0-9]*) echo 0; return 0 ;; esac
  if [ "$2" -gt "$1" ]; then echo $(( $2 - $1 )); else echo 0; fi
}

# timing_row PR READY LANDED QUICK: one timing.tsv line.
timing_row() {
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "${2:-0}" "${3:-0}" "$(timing_wait "${2:-}" "${3:-}")" "${4:-0}"
}

# timing_ready_of ROWS PR: PR's newest ready.tsv row (PR, sha, ready, quick).
timing_ready_of() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v n="$2" '$1 == n { r = $0 } END { if (r != "") print r }'
}

# timing_seen ROWS PR SHA: yes when ROWS already hold SHA as PR's ready commit.
timing_seen() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v n="$2" -v s="$3" '$1 == n && $2 == s { f = 1 } END { print f ? "yes" : "no" }'
}

# timing_quick SHA: seconds the head commit's quick checks (the job named by
# QUEUE_QUICK_CHECK, "checks" by default) took by themselves, or 0.
timing_quick() {
  if reads_have runs "$1" 2>/dev/null; then
    tq_row=$(reads_times "$1" "${QUEUE_QUICK_CHECK:-checks}")
    timing_wait "${tq_row%%"$reads_tab"*}" "${tq_row#*"$reads_tab"}"; return 0
  fi
  tq_row=$(gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq ".check_runs[] | select(.name == \"${QUEUE_QUICK_CHECK:-checks}\") | [.started_at // \"\", .completed_at // \"\"] | @tsv" 2>/dev/null | tr -d '\r' | head -n 1) || tq_row=""
  tq_a=$(printf '%s' "$tq_row" | cut -f1); tq_b=$(printf '%s' "$tq_row" | cut -f2)
  [ -n "$tq_a" ] && [ -n "$tq_b" ] || { echo 0; return 0; }
  timing_wait "$(iso_epoch "$tq_a")" "$(iso_epoch "$tq_b")"
}

# timing_ready OPEN: OPEN is the round's reading (number, draft, mergeable,
# rollup, base). Every green one not yet recorded for its head commit gets a
# ready row now.
timing_ready() {
  [ -z "${reads_dir:-}" ] || { timing_ready_read "$1"; return 0; }
  tr_file="${flaky_dir:-.scratch/queue}/ready.tsv"
  tr_rows=$(cat "$tr_file" 2>/dev/null || true)
  for tr_n in $(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$2 == "false" && $4 == "green" { print $1 }'); do
    tr_sha=$(pr_field "$tr_n" 2) || continue
    [ -n "$tr_sha" ] || continue
    [ "$(timing_seen "$tr_rows" "$tr_n" "$tr_sha")" = no ] || continue
    tr_at=$(green_since "$tr_n" 2>/dev/null || true)
    case "$tr_at" in ''|0|*[!0-9]*) tr_at=$(date +%s) ;; esac
    printf '%s\t%s\t%s\t%s\n' "$tr_n" "$tr_sha" "$tr_at" "$(timing_quick "$tr_sha")" >> "$tr_file" 2>/dev/null || true
  done
  return 0
}

# timing_ready_read OPEN: timing_ready from the round's reads (queue/reads.sh), one awk for every change.
timing_ready_read() {
  printf '%s\n' "$1" | awk -F'\t' -v OFS='\t' -v dir="$reads_dir" -v flaky="${flaky_dir:-.scratch/queue}" -v now="$(date +%s)" \
    -v sum="${QUEUE_SUMMARY_CHECK:-CI passed}" -v quick="${QUEUE_QUICK_CHECK:-checks}" '
    BEGIN { file = flaky "/ready.tsv"; while ((getline l < file) > 0) { split(l, a, "\t"); seen[a[1] " " a[2]] = 1 }; close(file) }
    { sub(/\r$/, "") }
    $2 == "false" && $4 == "green" {
      f = flaky "/pr-" $1 ".tsv"; l = ""; if ((getline l < f) < 0) l = ""; close(f); split(l, p, "\t"); sha = p[2]
      if (sha == "" || (($1 " " sha) in seen)) next
      at = ""; q = ""; f = dir "/" sha ".runs"
      while ((getline l < f) > 0) { sub(/\r$/, "", l); split(l, c, "\t")
        if (c[1] == sum && at == "" && c[7] ~ /^[0-9]+$/) at = c[7]
        if (c[1] == quick && q == "") q = (c[6] ~ /^[0-9]+$/ && c[7] ~ /^[0-9]+$/ && c[7] + 0 > c[6] + 0) ? c[7] - c[6] : 0 }
      close(f)
      print $1, sha, (at + 0 > 0 ? at : now), q + 0 >> file
    }'
}

# timing_landed PR: PR landed now. Record how long it waited from ready.
timing_landed() {
  tl_dir="${flaky_dir:-.scratch/queue}"
  tl_r=$(timing_ready_of "$(cat "$tl_dir/ready.tsv" 2>/dev/null || true)" "$1")
  tl_ready=$(printf '%s' "$tl_r" | cut -f3); tl_quick=$(printf '%s' "$tl_r" | cut -f4)
  timing_row "$1" "$tl_ready" "$(date +%s)" "$tl_quick" >> "$tl_dir/timing.tsv" 2>/dev/null || true
  return 0
}

#!/bin/sh
# How many times GitHub has refused to merge a batch whose run passed (#5948). Sourced by scripts/ci/merge-queue.sh
# beside queue/red.sh; functions only. The drains run on whichever machine is free, so the count is never kept in
# one machine's folder: each refusal is a ref under refs/queue/mergeno/BATCH/ on GitHub, which every machine reads,
# as red.sh keeps what a red batch leaves.

# batch_refusal_count BP: records one more refusal of batch BP and prints how many there are now. When GitHub cannot
# be read or written it falls back to the count in this machine's folder, so a read that fails never reads as none.
batch_refusal_count() {
  brc_dir=${flaky_dir:-${QUEUE_DIR:-.scratch/queue}}; mkdir -p "$brc_dir" 2>/dev/null || true
  brc_local=$(( $(cat "$brc_dir/batch.refused-$1" 2>/dev/null | tr -cd '0-9' | sed 's/^$/0/') + 1 )); echo "$brc_local" > "$brc_dir/batch.refused-$1" 2>/dev/null || true
  brc_sha=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha 2>/dev/null | tr -d '\r') || brc_sha=""
  [ -z "$brc_sha" ] || gh_write api -X POST "repos/{owner}/{repo}/git/refs" -f ref="refs/queue/mergeno/$1/$(date -u +%s)-$$" -f sha="$brc_sha" >/dev/null 2>&1 || true
  brc_all=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/mergeno/$1/" --jq 'length' 2>/dev/null | tr -cd '0-9') || brc_all=""
  if [ "${brc_all:-0}" -gt "$brc_local" ]; then echo "$brc_all"; else echo "$brc_local"; fi
}

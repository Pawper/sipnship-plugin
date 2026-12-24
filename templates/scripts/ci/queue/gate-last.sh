#!/bin/sh
# Main's last gate for the queue's picture, read once a couple of minutes (#4830). Sourced by scripts/ci/publish-state.sh;
# functions only.
#
# gate_last_cached DIR MAIN_SHA NOW: what `gate.sh last` prints. Reading it is up to two dozen calls, about five seconds,
# and the drain sends its picture every round, so the answer is kept in DIR/gate-last.cache for QUEUE_GATE_LAST_SECONDS
# (default 120) from its read, while main's head is the one it was read at. Only the picture uses it; the merge's own holds read the gate
# themselves (queue/runs.sh, queue/release-alone.sh). An empty answer is never kept.
gate_last_cached() {
  gl_f="$1/gate-last.cache"; gl_key=""
  [ ! -s "$gl_f" ] || gl_key=$(head -n 1 "$gl_f" 2>/dev/null | tr -d '\r')
  gl_at=${gl_key##* }; case "$gl_at" in ''|*[!0-9]*) gl_at=0 ;; esac
  if [ -n "$2" ] && [ "${gl_key% *}" = "$2" ] && [ "$3" -ge "$gl_at" ] && [ $(($3 - gl_at)) -lt "${QUEUE_GATE_LAST_SECONDS:-120}" ]; then tail -n +2 "$gl_f" 2>/dev/null | tr -d '\r'; return 0; fi
  gl_out=$(sh "$here/gate.sh" last 2>/dev/null | tr -d '\r')
  [ -z "$gl_out" ] || [ -z "$2" ] || printf '%s %s\n%s\n' "$2" "$3" "$gl_out" > "$gl_f" 2>/dev/null || true
  printf '%s\n' "$gl_out" | sed '/^$/d'
}

# main_proven_at BASE: when main's head is a batch's merge with the very same tree as the batch's own head, and that head
# passed its checks, the time main moved (the batch's landing), else nothing. The batch's one full run tested exactly this
# code, so the Queue's Main column counts it as main's last full check (#3705). A read that fails says nothing.
main_proven_at() {
  mp_row=$(gh api "repos/{owner}/{repo}/commits/$1" --jq '[.parents[1].sha // "", .commit.tree.sha, .commit.committer.date] | @tsv' 2>/dev/null | tr -d '\r')
  mp_two=$(printf '%s' "$mp_row" | cut -f1); mp_tree=$(printf '%s' "$mp_row" | cut -f2); mp_at=$(printf '%s' "$mp_row" | cut -f3)
  [ -n "$mp_two" ] && [ -n "$mp_tree" ] && [ -n "$mp_at" ] || return 0
  [ "$(gh api "repos/{owner}/{repo}/commits/$mp_two" --jq .commit.tree.sha 2>/dev/null | tr -d '\r')" = "$mp_tree" ] || return 0
  command -v pr_rollup >/dev/null 2>&1 && [ "$(pr_rollup "$mp_two")" = green ] || return 0
  printf '%s\n' "$mp_at"
}

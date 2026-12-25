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
  gl_out=$(gate_kept "$1" last "$3" | tr -d '\r')
  [ -z "$gl_out" ] || [ -z "$2" ] || printf '%s %s\n%s\n' "$2" "$3" "$gl_out" > "$gl_f" 2>/dev/null || true
  printf '%s\n' "$gl_out" | sed '/^$/d'
}

# gate_runs_kept DIR [NOW]: the path of a file holding gate.sh's scan of main's finished runs, or nothing. The scan is one
# call a run until it meets a run whose tests ran, and with a line that runs each change's checks on main that was about
# fourteen calls; the picture made it three times when main was red (last, why, failing), 42 of a picture's 58 calls (#6016).
# It is made once and kept while main's newest finished run is the one it was made at (its id, attempt and last change, one
# call to ask), so a newer finished run always makes a new scan and no answer outlives the run it came from. An older run
# run again changes no newest run, so the scan is also made anew after QUEUE_GATE_RUNS_SECONDS (600). The newest run is
# asked for at most once in 30 seconds, which is one picture. A newest run that cannot be read, or an empty scan, keeps
# nothing and prints nothing: the caller's gate.sh then scans for itself, as it always did.
gate_runs_kept() {
  gr_f="$1/gate-runs.tsv"; gr_k="$1/gate-runs.key"; gr_now=${2:-$(date +%s)}
  gr_old=$(sed -n 1p "$gr_k" 2>/dev/null | tr -d '\r'); gr_asked=$(sed -n 2p "$gr_k" 2>/dev/null | tr -d '\r'); gr_made=$(sed -n 3p "$gr_k" 2>/dev/null | tr -d '\r')
  case "$gr_asked" in ''|*[!0-9]*) gr_asked=0 ;; esac; case "$gr_made" in ''|*[!0-9]*) gr_made=0 ;; esac
  if [ -s "$gr_f" ] && [ -n "$gr_old" ] && [ "$gr_now" -ge "$gr_asked" ] && [ $((gr_now - gr_asked)) -lt 30 ]; then printf '%s\n' "$gr_f"; return 0; fi
  gr_new=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=main&status=completed&per_page=1" --jq '.workflow_runs[0] | "\(.id) \(.run_attempt) \(.updated_at)"' 2>/dev/null | tr -d '\r')
  case "$gr_new" in [0-9]*) ;; *) return 0 ;; esac
  if [ -s "$gr_f" ] && [ "$gr_new" = "$gr_old" ] && [ "$gr_now" -ge "$gr_made" ] && [ $((gr_now - gr_made)) -lt "${QUEUE_GATE_RUNS_SECONDS:-600}" ]; then
    printf '%s\n%s\n%s\n' "$gr_new" "$gr_now" "$gr_made" > "$gr_k" 2>/dev/null || true; printf '%s\n' "$gr_f"; return 0
  fi
  gr_out=$(GATE_RUNS_FILE= sh "$here/gate.sh" runs 2>/dev/null | tr -d '\r')
  [ -n "$gr_out" ] || return 0
  printf '%s\n' "$gr_out" > "$gr_f" 2>/dev/null && printf '%s\n%s\n%s\n' "$gr_new" "$gr_now" "$gr_now" > "$gr_k" 2>/dev/null && printf '%s\n' "$gr_f"
  return 0
}
# gate_kept DIR WHAT [NOW]: gate.sh WHAT (last, why, failing) answered from the kept scan.
gate_kept() { GATE_RUNS_FILE=$(gate_runs_kept "$1" "${3:-}") sh "$here/gate.sh" "$2" 2>/dev/null; }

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

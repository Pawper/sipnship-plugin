#!/bin/sh
# The merge queue's own GitHub calls, counted by name (#3396). Functions only; sourced by merge-queue.sh.
#
# A drain's calls are made inside its own process, where the hook that counts an agent's shell commands never
# sees them, and a drain can make hundreds in an hour on the builder's own sign-in. queue_count_gh_begin puts
# a gh of the queue's own first on the path: each call that reaches GitHub is added to this machine's tally as
# one "queue" call (the same file and form hooks/scripts/budget-rest-lib.sh keeps, budget_history_add), which
# drive/spend-send.sh posts so Cost can say where the hour went. The call itself goes to the real gh unchanged;
# the free reading of the budget and a call that touches no network are not counted.

# queue_count_gh_begin DIR [NAME]
# NAME is who is counted (default "queue"); the wake check counts its own calls as "wake" (#3407).
# Does nothing without a gh to wrap or when already begun. Never fails the queue.
queue_count_gh_begin() {
  qg_name=${2:-queue}
  [ -z "${SIPNSHIP_QUEUE_COUNTING:-}" ] || return 0
  qg_real=$(command -v gh 2>/dev/null) || return 0
  [ -n "$qg_real" ] || return 0
  qg_dir="$1/gh-count"
  mkdir -p "$qg_dir" 2>/dev/null || return 0
  {
    printf '%s\n' '#!/bin/sh'
    printf '%s\n' 'case "${1:-}:${2:-}" in api:rate_limit|api:/rate_limit) ;; api:*|issue:*|pr:*|project:*|search:*|run:*|release:*|repo:*|label:*)'
    printf '%s\n' '  qg_log=${SIPNSHIP_BUDGET_LOG:-${HOME:-.}/.sipnship/gh-budget-history.txt}'
    printf '  mkdir -p "$(dirname "$qg_log")" 2>/dev/null && printf "C\\t%%s\\t%s\\n" "$(date +%%s)" >> "$qg_log" 2>/dev/null ;; esac\n' "$qg_name"
    printf 'exec "%s" "$@"\n' "$qg_real"
  } > "$qg_dir/gh" 2>/dev/null || return 0
  chmod +x "$qg_dir/gh" 2>/dev/null
  PATH="$qg_dir:$PATH"; SIPNSHIP_QUEUE_COUNTING=1; export PATH SIPNSHIP_QUEUE_COUNTING
}

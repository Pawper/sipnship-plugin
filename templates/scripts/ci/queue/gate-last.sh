#!/bin/sh
# Main's last gate for the queue's picture, read once a couple of minutes (#4830). Sourced by scripts/ci/publish-state.sh;
# functions only.
#
# gate_last_cached DIR MAIN_SHA NOW: what `gate.sh last` prints. Reading it is up to two dozen calls, about five seconds,
# and the drain sends its picture every round, so the answer is kept in DIR/gate-last.cache for QUEUE_GATE_LAST_SECONDS
# (default 120) while main's head is the one it was read at. Only the picture uses it; the merge's own holds read the gate
# themselves (queue/runs.sh, queue/release-alone.sh). An empty answer is never kept.
gate_last_cached() {
  gl_f="$1/gate-last.cache"; gl_key="$2 $(($3 / ${QUEUE_GATE_LAST_SECONDS:-120}))"
  if [ -s "$gl_f" ] && [ -n "$2" ] && [ "$(head -n 1 "$gl_f" 2>/dev/null | tr -d '\r')" = "$gl_key" ]; then tail -n +2 "$gl_f" 2>/dev/null | tr -d '\r'; return 0; fi
  gl_out=$(sh "$here/gate.sh" last 2>/dev/null | tr -d '\r')
  [ -z "$gl_out" ] || [ -z "$2" ] || printf '%s\n%s\n' "$gl_key" "$gl_out" > "$gl_f" 2>/dev/null || true
  printf '%s\n' "$gl_out" | sed '/^$/d'
}

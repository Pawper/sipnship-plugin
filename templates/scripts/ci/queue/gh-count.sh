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
  # A refused call is remembered (#3572): the reset it names goes to gh-refused-until.txt beside the tally, and
  # every later call from any caller on the machine waits for it instead of calling into the refusal.
  cat > "$qg_dir/gh" 2>/dev/null <<'WRAPPER' || return 0
#!/bin/sh
case "${1:-}:${2:-}" in api:rate_limit|api:/rate_limit) exec "__REAL__" "$@" ;; esac
case "${1:-}" in api|issue|pr|project|search|run|release|repo|label) ;; *) exec "__REAL__" "$@" ;; esac
qg_log=${SIPNSHIP_BUDGET_LOG:-${HOME:-.}/.sipnship/gh-budget-history.txt}
qg_mark=$(dirname "$qg_log")/gh-refused-until.txt
qg_now=$(date +%s)
qg_until=$(head -n 1 "$qg_mark" 2>/dev/null | tr -d '\r')
case "$qg_until" in ''|*[!0-9]*) ;; *)
  if [ "$qg_until" -gt "$qg_now" ]; then
    qg_at=$(date -d "@$qg_until" '+%I:%M %p' 2>/dev/null | sed 's/^0//')
    echo "GitHub has refused this hour's calls; your drive is waiting until ${qg_at:-its reset} (in $(( (qg_until - qg_now + 59) / 60 )) min) before it calls again." >&2
    exit 1
  fi ;; esac
# One line a call, naming it: the path or the command, without the repository and the query, for the lap lines (#6172).
qg_what="$1 ${2:-}"
if [ "$1" = api ]; then for qg_a in "$@"; do case "$qg_a" in repos/*|graphql|search/*) qg_what=${qg_a%%\?*}; qg_what=${qg_what#"repos/{owner}/{repo}/"}; break ;; esac; done; fi
printf '%s\n' "$qg_what" >> "__TICKS__" 2>/dev/null
qg_count() { mkdir -p "$(dirname "$qg_log")" 2>/dev/null && printf 'C\t%s\t__NAME__\n' "$qg_now" >> "$qg_log" 2>/dev/null; }
# A conditional read GitHub answers 304 spends nothing, so it is counted only once its answer is known (#4021).
qg_out=""
case "$*" in *"If-None-Match: "*) qg_out=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || qg_out="" ;; esac
[ -n "$qg_out" ] || qg_count
qg_err=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || { [ -z "$qg_out" ] || { rm -f "$qg_out"; qg_count; }; exec "__REAL__" "$@"; }
if [ -n "$qg_out" ]; then
  "__REAL__" "$@" >"$qg_out" 2>"$qg_err"; qg_rc=$?
  qg_first=""; IFS= read -r qg_first < "$qg_out" || true
  case "$qg_first" in HTTP/*" 304"*) ;; *) qg_count ;; esac
  cat "$qg_out"; rm -f "$qg_out"
else
  "__REAL__" "$@" 2>"$qg_err"; qg_rc=$?
fi
cat "$qg_err" >&2
if [ "$qg_rc" -ne 0 ] && grep -qi 'rate limit' "$qg_err" 2>/dev/null; then
  qg_reset=$("__REAL__" api rate_limit --jq '[.resources[] | select(.remaining == 0) | .reset] | max // empty' 2>/dev/null | tr -d '\r')
  case "$qg_reset" in ''|*[!0-9]*) qg_reset=$((qg_now + 60)) ;; esac
  mkdir -p "$(dirname "$qg_mark")" 2>/dev/null
  qg_old=$(head -n 1 "$qg_mark" 2>/dev/null | tr -d '\r'); case "$qg_old" in ''|*[!0-9]*) qg_old=0 ;; esac
  [ "$qg_reset" -le "$qg_old" ] || printf '%s\n' "$qg_reset" > "$qg_mark" 2>/dev/null
fi
rm -f "$qg_err" 2>/dev/null
exit "$qg_rc"
WRAPPER
  sed "s|__REAL__|$(printf '%s' "$qg_real" | sed 's/[&|\\]/\\&/g')|g; s|__NAME__|$qg_name|g; s|__TICKS__|$qg_dir/ticks|g" "$qg_dir/gh" > "$qg_dir/gh.tmp" 2>/dev/null && mv "$qg_dir/gh.tmp" "$qg_dir/gh" 2>/dev/null || return 0
  chmod +x "$qg_dir/gh" 2>/dev/null
  : > "$qg_dir/ticks" 2>/dev/null && QUEUE_GH_TICKS="$qg_dir/ticks" # this run's calls, for the lap lines (queue/gather-time.sh)
  PATH="$qg_dir:$PATH"; SIPNSHIP_QUEUE_COUNTING=1; export PATH SIPNSHIP_QUEUE_COUNTING
}

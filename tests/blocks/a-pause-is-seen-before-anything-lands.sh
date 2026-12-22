section 'a pause is seen before anything lands (queue)'
# Maya's rooftop-garden app: change 48 (watering page), 51 (frost alert). The queue's own lines run under set -e with
# a stand-in for GitHub and the service; the last look for a Pause is one read of the open requests.
pl=$(mktemp -d); mkdir -p "$pl/bin" "$pl/q"
cat > "$pl/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$PL_LOG"
case "$*" in
  *"issues/"*"/labels"*"--jq"*) if [ -f "$PL_LABELED" ]; then echo "queue:paused"; else echo "ready"; fi ;;
  *"-X POST"*"/labels"*) : > "$PL_LABELED" ;;
  *"pulls/48"*"--jq"*) printf 'queue:paused\001\n' ;;
esac
exit 0
GH
cat > "$pl/bin/curl" <<'CURL'
#!/bin/sh
cat > /dev/null
case "$*" in
  *"-X POST"*) printf 'curl %s\n' "$*" >> "$PL_LOG" ;;
  *"queue/requests/open"*) printf 'curl-read\n' >> "$PL_LOG"; pl_n=$(cat "$PL_DIR/n" 2>/dev/null || echo 0); echo $((pl_n + 1)) > "$PL_DIR/n"; [ "$pl_n" -ge "${PL_FAILS:-0}" ] || exit 22; [ ! -f "$PL_LINES" ] || cat "$PL_LINES" ;;
esac
exit 0
CURL
chmod +x "$pl/bin/gh" "$pl/bin/curl"
cat > "$pl/run.sh" <<PLS
#!/bin/sh
here="$root/templates/scripts/ci"
set -e
. "\$here/lib.sh"
for pl_f in "\$here"/queue/rules-*.sh; do . "\$pl_f"; done
. "\$here/queue/requests.sh"
tab=\$(printf '\t'); flaky_dir="\$PL_DIR/q"; log_file="\$PL_DIR/q/log"; base=main; rules=""
say() { printf '%s\n' "\$*" >> "\$PL_LOG"; }
gh_write() { gh "\$@"; }
close_pr() { printf 'closed %s: %s\n' "\$1" "\$2" >> "\$PL_LOG"; }
service_sign_in() { sv_token=t; sv_id=77; return 0; }
QUEUE_SERVICE_AUTH_LOADED=1
case "\$1" in
  serial) requests_pause_serial 48 && echo landing >> "\$PL_LOG" || echo stood-down >> "\$PL_LOG" ;;
  batch) bmo_out=""; requests_pause_batch 900 "\$(printf '48\tx\n51\ty\n')" && echo landing >> "\$PL_LOG" || echo "stood-down \$bmo_out" >> "\$PL_LOG" ;;
  drop) requests_drop_held "\$(cat "\$PL_LINES")"; echo "kept=\$(wc -l < "\$flaky_dir/requests.kept" | tr -d ' ')" >> "\$PL_LOG" ;;
  pure) pause_waiting "\$(cat "\$PL_LINES")" "\$2" "\$3" ;;
esac
echo alive >> "\$PL_LOG"
PLS
pl_run() { : > "$pl/log"; rm -f "$pl/q/requests.done" "$pl/q/requests.unread" "$pl/labeled" "$pl/n"; [ -z "${PL_PRE:-}" ] || : > "$pl/labeled"; ( PATH="$pl/bin:$PATH"; export PATH; PL_LOG="$pl/log"; PL_DIR="$pl"; PL_LINES="$pl/lines"; PL_LABELED="$pl/labeled"; PL_FAILS="${PL_FAILS:-0}"; QUEUE_PAUSE_LOOK_WAIT=0; export PL_LOG PL_DIR PL_LINES PL_LABELED PL_FAILS QUEUE_PAUSE_LOOK_WAIT; sh "$pl/run.sh" "$@" ) >/dev/null 2>&1; }

# A Pause asked after a landing began is seen before it merges.
printf 'r1\tland-now\t48\tmaya\t\nr2\tpause\t48\tmaya\t\n' > "$pl/lines"
pl_run serial
eq "a change with a Pause waiting is not landed alone" "stood-down" "$(grep -E '^(landing|stood-down)' "$pl/log")"
eq "the Pause is done at once: the label goes on and it is answered" "1 1" "$(grep -c -- '-X POST.*labels' "$pl/log") $(grep -c 'requests/r2/outcome' "$pl/log")"
eq "the look is one read, and the shell carries on under set -e" "1 1" "$(grep -c '^curl-read' "$pl/log") $(grep -c '^alive' "$pl/log")"
# Whichever was asked first: a landing asked after the Pause does not undo it.
printf 'r2\tpause\t48\tmaya\t\nr1\tland-now\t48\tmaya\t\n' > "$pl/lines"
pl_run serial
eq "a landing asked after the Pause does not land the paused change" "stood-down" "$(grep -E '^(landing|stood-down)' "$pl/log")"
# A Resume after the Pause takes it back; a Pause for another change is not this one's.
printf 'r2\tpause\t48\tmaya\t\nr3\tresume\t48\tmaya\t\n' > "$pl/lines"
pl_run serial
eq "a Resume asked after the Pause takes it back, so the change lands" "landing" "$(grep -E '^(landing|stood-down)' "$pl/log")"
printf 'r2\tpause\t51\tmaya\t\n' > "$pl/lines"
pl_run serial
eq "a Pause for another change leaves this one to land" "landing" "$(grep -E '^(landing|stood-down)' "$pl/log")"
# A request already answered is not read again.
printf 'r2\tpause\t48\tmaya\t\n' > "$pl/lines"
. "$root/templates/scripts/ci/queue/pause-look.sh"
eq "an answered Pause is left out" "" "$(pause_waiting "$(cat "$pl/lines")" "r2" "48")"
eq "an open Pause is named with its asker" "48	r2	maya" "$(pause_waiting "$(cat "$pl/lines")" "" "48 51")"
# An unreadable list never holds the queue still: it is tried three times, then GitHub's own pause label decides.
printf 'r2\tpause\t48\tmaya\t\n' > "$pl/lines"
PL_FAILS=3 pl_run serial
eq "unreadable three times with no pause label: the change lands" "landing" "$(grep -E '^(landing|stood-down)' "$pl/log")"
eq "it was read three times, and one plain line says the labels were used" "3 1" "$(grep -c '^curl-read' "$pl/log") $(grep -c 'could not be read, so the pause labels on GitHub were used' "$pl/log")"
eq "and no label was written on a guess" "0" "$(grep -c -- '-X POST.*labels' "$pl/log")"
PL_FAILS=3 PL_PRE=1 pl_run serial
eq "unreadable three times with the pause label on GitHub: not landed" "stood-down" "$(grep -E '^(landing|stood-down)' "$pl/log")"
PL_FAILS=1 pl_run serial
eq "one failure, then a good read holding a Pause: stands down, and the failure is not carried over" "stood-down 2 0" "$(grep -E '^(landing|stood-down)' "$pl/log") $(grep -c '^curl-read' "$pl/log") $(grep -c 'pause labels on GitHub were used' "$pl/log")"
eq "the unread mark is gone after the good read" "no" "$([ -f "$pl/q/requests.unread" ] && echo yes || echo no)"
PL_FAILS=2 pl_run serial
eq "two failures, then a good read: still no fallback" "stood-down 3" "$(grep -E '^(landing|stood-down)' "$pl/log") $(grep -c '^curl-read' "$pl/log")"
# A batch: one read for all its members, the batch closed, nothing merged.
printf 'r2\tpause\t51\tmaya\t\n' > "$pl/lines"
pl_run batch
eq "a batch with a member Pause waiting is closed and names that member" "stood-down 51" "$(grep -E '^(landing|stood-down)' "$pl/log")"
eq "the batch's last look is one read for every member" "1" "$(grep -c '^curl-read' "$pl/log")"
eq "the batch is closed, not merged" "1" "$(grep -c '^closed 900' "$pl/log")"
PL_FAILS=3 pl_run batch
eq "a batch whose requests are unreadable lands and is not closed" "landing 0 1" "$(grep -E '^(landing|stood-down)' "$pl/log") $(grep -c '^closed' "$pl/log") $(grep -c 'pause labels on GitHub were used' "$pl/log")"
eq "and adds no label read: its members' labels were just read by the batch's own check" "0" "$(grep -c 'issues/.*/labels' "$pl/log")"
PL_FAILS=1 pl_run batch
eq "one failure, then a good read holding a member's Pause: the batch is closed" "stood-down 51" "$(grep -E '^(landing|stood-down)' "$pl/log")"
: > "$pl/lines"
pl_run batch
eq "a batch with no Pause waiting goes on to merge" "landing" "$(grep -E '^(landing|stood-down)' "$pl/log")"
# A Land now still listed for a paused change stops nobody else's checks: it is answered and dropped before the rush is read.
printf 'r1\tland-now\t48\tmaya\t\nr4\tland-next\t51\tmaya\t\n' > "$pl/lines"
pl_run drop
eq "a Land now for a paused change is answered land-paused and dropped from the rush" "1 1" "$(grep -c 'request: land-now #48: land-paused' "$pl/log") $(grep -c 'kept=1' "$pl/log")"
eq "the log says it in plain words, never the outcome word"  "1 0" "$(grep -c 'answered "not landed, because it is paused"' "$pl/log") $(grep -c 'is answered land-paused' "$pl/log")"
rm -rf "$pl"

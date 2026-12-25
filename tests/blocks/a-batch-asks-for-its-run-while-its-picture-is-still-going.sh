section 'a batch asks for its full run while its picture is still being sent, and a refused landing note is tried again (#6119)'
# A whole batch of two in a stand-in repository, its Queue picture slow to send: the run is asked for without waiting.
. "$root/tests/prove-once-sandbox.sh"
b6119=$(pwd)/.scratch/beside-6119.$$
mkdir -p "$b6119"
pos_setup "$b6119" >/dev/null 2>&1
pos_pr "$b6119" 12 src/beds.ts 'export const beds = 4;' 'Water the rooftop beds on a timer' >/dev/null
pos_pr "$b6119" 14 docs/beds.md 'The beds, watered.' 'Say how the beds are watered' >/dev/null
printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\nCI passed\tsuccess\n' > "$b6119/gh/checks-batch"
: > "$b6119/gh/open-list"; : > "$b6119/gh/calls"
printf '#!/bin/sh\ncase "$*" in *"--mode batch"*) echo "picture start" >> "$POS_DIR/gh/calls"; w=0; while [ $w -lt 240 ] && ! grep -q "POST repos/{owner}/{repo}/pulls -f base" "$POS_DIR/gh/calls"; do sleep 1; w=$((w + 1)); done; echo "picture end" >> "$POS_DIR/gh/calls" ;; esac\n' > "$b6119/work/scripts/ci/publish-state.sh"
b6119_out=$(QUEUE_IN_DRAIN=1 QUEUE_BATCH_PICTURE_WAIT=100000 pos_queue "$b6119" --batch 12 14)
b6119_at() { grep -nE -- "$1" "$b6119/gh/calls" | head -n 1 | cut -d: -f1; }
b6119_start=$(b6119_at '^picture start'); b6119_asked=$(b6119_at 'POST repos/.owner./.repo./pulls -f base'); b6119_end=$(b6119_at '^picture end')
eq "the picture starts, the run is asked for, and only then does the picture end" "yes" "$([ -n "$b6119_start" ] && [ -n "$b6119_asked" ] && [ -n "$b6119_end" ] && [ "$b6119_start" -lt "$b6119_asked" ] && [ "$b6119_asked" -lt "$b6119_end" ] && echo yes || printf 'start=%s asked=%s end=%s' "$b6119_start" "$b6119_asked" "$b6119_end")"
rm -rf "$b6119"
# Seven members seen to after a landing: three at a time, and the one note GitHub refuses is posted again, in turn.
lm_d=$(mktemp -d)
lm_out=$( . "$root/templates/scripts/ci/queue/old-batch.sh"; batch_member_note() { echo note; }; stop_landed_runs() { :; }
  queue_note_post() { echo "start $1" >> "$lm_d/log"; sleep 1; echo "end $1" >> "$lm_d/log"; [ "$1" != 4 ] || [ -e "$lm_d/refused" ] || { : > "$lm_d/refused"; return 1; }; [ "$1" != 6 ] || return 1; }
  landed_members 900 abc "1 2 3 4 5 6 7" )
eq "no more than three notes are in flight at once" "3" "$(awk '$1 == "start" { n++; if (n > m) m = n } $1 == "end" { n-- } END { print m }' "$lm_d/log")"
eq "every member gets its note, a refused one tried once more" "1 1 1 2 1 2 1" "$(for n in 1 2 3 4 5 6 7; do grep -c "^start $n\$" "$lm_d/log"; done | tr '\n' ' ' | sed 's/ $//')"
eq "one refused twice is said, with its number, and the rest are not" "1 6" "$(printf '%s\n' "$lm_out" | grep -c 'refused twice') $(printf '%s\n' "$lm_out" | sed -n 's/.*saying #\([0-9]*\) .*/\1/p')"
mv "$lm_d" "$lm_d.done" 2>/dev/null || true
block_end

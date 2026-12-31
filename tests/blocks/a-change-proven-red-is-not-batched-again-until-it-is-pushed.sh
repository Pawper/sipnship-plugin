section 'a change proven red is not batched again until it is pushed (queue)'
pk_q="$root/templates/scripts/ci/queue"
. "$root/templates/scripts/ci/batch-lib.sh"; . "$pk_q/rules-serial.sh"; . "$pk_q/rules-red.sh"; . "$pk_q/halve.sh"; . "$pk_q/halving.sh"; . "$pk_q/red.sh"; . "$pk_q/red-with.sh"
pk_dir=$(mktemp -d); pk_t=$(printf '\t')
# The rooftop-garden app: 41 (frost alerts) was proven red at c41b; 42 (watering plan) and 43 (bed photos) are fine.
# A small GitHub in $pk_dir: refs (one "ref<TAB>sha" a line), each change's head, a failing write switch, and a log of calls.
pk_reset() { : > "$pk_dir/refs"; printf '41\tc41b\n42\tc42a\n43\tc43a\n' > "$pk_dir/heads"; echo main1 > "$pk_dir/main"; rm -f "$pk_dir/calls" "$pk_dir/failwrite" "$pk_dir/notes" "$pk_dir/said"; : > "$pk_dir/calls"; mkdir -p "$pk_dir/m"; rm -f "$pk_dir/m/suspects.tsv"; }
pk_run() (
  flaky_dir=$pk_dir/m; base=main; round=1
  say() { printf '%s\n' "$*" >> "$pk_dir/said"; }
  git() { case "$*" in *rev-parse*) cat "$pk_dir/main" ;; *) command git "$@" ;; esac; }
  gh_write() { gh "$@"; }
  batch_line() { printf '%s | %s | %s\n' "$1" "$2" "$3" >> "$pk_dir/said"; }
  queue_note_post() { printf '%s %s\n' "$1" "$2" >> "$pk_dir/notes"; }
  gh() {
    printf '%s\n' "$*" >> "$pk_dir/calls"
    case "$*" in
      *matching-refs/queue/redhold/*) cat "$pk_dir/refs" ;;
      *"-X POST"*git/refs*) [ ! -f "$pk_dir/failwrite" ] || return 1
        r=$(printf '%s' "$*" | sed 's|.*-f ref=\([^ ]*\) .*|\1|'); s=$(printf '%s' "$*" | sed 's|.*-f sha=\([^ ]*\).*|\1|'); printf '%s\t%s\n' "$r" "$s" >> "$pk_dir/refs" ;;
      *"-X DELETE"*git/refs/*) r=refs/$(printf '%s' "$*" | sed 's|.*git/refs/\(.*\)|\1|'); grep -v "^$r$pk_t" "$pk_dir/refs" > "$pk_dir/refs.n"; mv "$pk_dir/refs.n" "$pk_dir/refs" ;;
      *"/pulls/"*"--jq .head.sha"*) n=$(printf '%s' "$*" | sed 's|.*pulls/\([0-9]*\) .*|\1|'); grep "^$n$pk_t" "$pk_dir/heads" | cut -f2 ;;
    esac
  }
  "$@"
)
pk_hold41() { printf 'refs/queue/redhold/41\tc41b\n' > "$pk_dir/refs"; }

# Every path that builds a batch passes its members through red_unheld (the drain's list, a half, the rest after a culprit, a chain kept on a note).
pk_reset; pk_hold41
eq "a change proven red at its current commit is left out of a batch with others" "42 43" "$(pk_run red_unheld '41 42 43' 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
eq "and says why, in the queue's own log" "1" "$(pk_run red_unheld '41 42 43' 2>&1 >/dev/null | grep -c '#41 is left out of this batch')"
printf '41\tc41c\n42\tc42a\n43\tc43a\n' > "$pk_dir/heads"
eq "a new push frees it: its head is no longer the one proven red" "41 42 43" "$(pk_run red_unheld '41 42 43' 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
printf '41\tc41b\n42\tc42a\n43\tc43a\n' > "$pk_dir/heads"
eq "main moving on does not free it: the hold is the head, whatever landed since" "42 43" "$(echo main2 > "$pk_dir/main"; pk_run red_unheld '41 42 43' 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
eq "a batch of one is the retry alone, and is left as it is" "41" "$(pk_run red_unheld '41' 2>/dev/null)"
eq "a held change with only another held change beside it leaves nothing to batch" "" "$(printf 'refs/queue/redhold/41\tc41b\nrefs/queue/redhold/42\tc42a\n' > "$pk_dir/refs"; pk_run red_unheld '41 42' 2>/dev/null)"
pk_reset
eq "with nothing held, no change is read and every member stays" "42 43 0" "$(pk_run red_unheld '42 43' 2>/dev/null | tr '\n' ' ')$(grep -c '/pulls/' "$pk_dir/calls")"
pk_reset; pk_hold41
eq "the cost is one read of the head for each held member, over REST" "1" "$(: > "$pk_dir/calls"; pk_run red_unheld '41 42 43' >/dev/null 2>&1; grep -c '/pulls/' "$pk_dir/calls")"
eq "merge-queue.sh passes a batch's members through it before anything is built" "1" "$(awk '/red_unheld/ { u = NR } /^test_one=/ { t = NR } END { print (u > 0 && u < t) ? 1 : 0 }' "$root/templates/scripts/ci/merge-queue.sh")"

# A change proven red by the comparison (green without it) is held even when the failure itself cannot be read.
pk_reset
pk_run halving_advance "sib:41" 0 "" >/dev/null 2>&1
eq "a halving that names a change by the batch going green without it holds it, with no readable failure" "refs/queue/redhold/41${pk_t}c41b" "$(cat "$pk_dir/refs")"
pk_reset
pk_run halving_advance "sib:41" 0 "test/frost.test.ts > warns at dawn" >/dev/null 2>&1
eq "and with a readable failure, as before" "refs/queue/redhold/41${pk_t}c41b" "$(cat "$pk_dir/refs")"
eq "the halving and the red batch name a held change by a reason of their own when none can be read" "4" "$(grep -c 'batch_suspect "\$[a-z_]*" "\${[a-z_]*:-' "$pk_q/halve.sh" "$pk_q/halving.sh" | awk -F: '{ n += $2 } END { print n }')"

# A hold that could not be written is said, never silent.
pk_reset; : > "$pk_dir/failwrite"
eq "a hold that cannot be recorded on GitHub says so" "1" "$(pk_run red_remote_hold 41 c41b 2>&1 >/dev/null | grep -c 'could not be recorded')"
pk_reset
eq "a hold that is recorded is read back and stays quiet" "0 refs/queue/redhold/41${pk_t}c41b" "$(pk_run red_remote_hold 41 c41b 2>&1 >/dev/null | grep -c .) $(cat "$pk_dir/refs")"
rm -rf "$pk_dir"

section 'a held change is freed when what failed passes on a second run (queue)'
ag_q="$root/templates/scripts/ci/queue"
. "$root/templates/scripts/ci/batch-lib.sh"; . "$ag_q/rules-serial.sh"; . "$ag_q/rules-red.sh"; . "$ag_q/halve.sh"; . "$ag_q/red.sh"
ag_dir=$(mktemp -d); ag_t=$(printf '\t')
# The rooftop-garden app: 41 (frost alerts) is held after a batch went red on a slow test; 42 (watering plan) is fine.
# A small GitHub in $ag_dir: refs, the open heads, the batch commit's statuses, its own run and that run's failed jobs.
ag_reset() {
  printf 'refs/queue/redhold/41\tc41b\nrefs/queue/redat/41/c41b\tb1\n' > "$ag_dir/refs"
  printf '41\tc41b\n42\tc42a\n' > "$ag_dir/heads"
  : > "$ag_dir/statuses"; : > "$ag_dir/run"; : > "$ag_dir/jobs"; : > "$ag_dir/asked"; : > "$ag_dir/notes"
  mkdir -p "$ag_dir/m"; : > "$ag_dir/m/suspects.tsv"; : > "$ag_dir/m/red-again.looked"
}
ag_run() (
  flaky_dir=$ag_dir/m; base=main; round=1
  gh_write() { gh "$@"; }
  queue_note_post() { printf '%s %s\n' "$1" "$2" >> "$ag_dir/notes"; }
  gh() {
    case "$*" in
      *matching-refs/queue/*) k=$(printf '%s' "$*" | sed 's|.*matching-refs/\(queue/[a-z]*/\).*|refs/\1|'); awk -F'\t' -v p="$k" 'index($1, p) == 1' "$ag_dir/refs" ;;
      *"-X POST"*git/refs*) r=$(printf '%s' "$*" | sed 's|.*-f ref=\([^ ]*\) .*|\1|'); s=$(printf '%s' "$*" | sed 's|.*-f sha=\([^ ]*\).*|\1|'); if grep -q "^$r$ag_t" "$ag_dir/refs"; then return 1; fi; printf '%s\t%s\n' "$r" "$s" >> "$ag_dir/refs" ;;
      *"-X DELETE"*git/refs/*) r=refs/$(printf '%s' "$*" | sed 's|.*git/refs/\(.*\)|\1|'); grep -v "^$r$ag_t" "$ag_dir/refs" > "$ag_dir/refs.n"; mv "$ag_dir/refs.n" "$ag_dir/refs" ;;
      *rerun-failed-jobs*) printf '%s\n' "$*" | sed 's|.*actions/runs/\([0-9]*\)/.*|\1|' >> "$ag_dir/asked" ;;
      *"pulls?state=open"*) cat "$ag_dir/heads" ;;
      *"/statuses"*) cat "$ag_dir/statuses" ;;
      *"/jobs"*) cat "$ag_dir/jobs" ;;
      *"/runs?head_sha="*) cat "$ag_dir/run" ;;
    esac
  }
  "$@"
)
ag_look() { : > "$ag_dir/m/red-again.looked"; ag_run red_suspects 2>/dev/null; } # each look is a new round
ag_url='https://github.com/maya/rooftop-garden/actions/runs'
ag_status() { printf '%s\t%s\t%s\n' "$1" "$2" "$ag_url/$3#on-abc"; }

# On the line: each part that failed has a run of its own; newest word first.
ag_reset
{ ag_status 'CI part: packages' failure 501; ag_status 'CI part: app' success 502; } > "$ag_dir/statuses"
eq "a held change stays held while what failed is run again" "41${ag_t}c41b" "$(ag_look)"
eq "only the part that failed is asked for" "501" "$(cat "$ag_dir/asked")"
ag_look >/dev/null
eq "and only once, however often the queue looks" "1" "$(grep -c . "$ag_dir/asked")"
{ ag_status 'CI part: packages' pending 501; ag_status 'CI part: packages' failure 501; } > "$ag_dir/statuses"
eq "while it runs the hold stands" "41${ag_t}c41b" "$(ag_look)"
{ ag_status 'CI part: packages' success 501; ag_status 'CI part: packages' failure 501; } > "$ag_dir/statuses"
eq "it passes: the change is no longer held" "" "$(ag_look)"
eq "its hold is gone from GitHub and it is told once" "0 1" "$(grep -c 'redhold/41' "$ag_dir/refs") $(grep -c 'merge-queue:red-freed c41b' "$ag_dir/notes")"
printf '41\tc41b\n' > "$ag_dir/m/suspects.tsv"
eq "a list an earlier drain kept on this machine does not hold it again" "" "$(ag_look)"
batch_sha=b2; ag_run red_batch_mark '41 42'; unset batch_sha; ag_run red_remote_hold 41 c41b
ag_status 'CI part: packages' failure 503 > "$ag_dir/statuses"
eq "blamed again by a later batch, it is held again" "41${ag_t}c41b" "$(ag_look)"

# It fails the second time too: the hold stands, and nothing is asked a third time.
ag_reset; ag_status 'CI part: packages' failure 501 > "$ag_dir/statuses"
ag_look >/dev/null
{ ag_status 'CI part: packages' failure 501; ag_status 'CI part: packages' pending 501; ag_status 'CI part: packages' failure 501; } > "$ag_dir/statuses"
eq "a part that fails twice keeps the change held" "41${ag_t}c41b 1" "$(ag_look) $(grep -c . "$ag_dir/asked")"

# A change pushed since is free already, so nothing is run for it.
ag_reset; ag_status 'CI part: packages' failure 501 > "$ag_dir/statuses"; printf '41\tc41c\n' > "$ag_dir/heads"
ag_look >/dev/null
eq "a change pushed since costs no second run" "0" "$(grep -c . "$ag_dir/asked")"

# Off the line: the batch's own run is what failed.
ag_reset; echo '700 completed success' > "$ag_dir/run"
eq "a run that passed by handing over frees nobody" "41${ag_t}c41b 0" "$(ag_look) $(grep -c . "$ag_dir/asked")"
ag_reset; echo '700 completed failure' > "$ag_dir/run"; echo 'CI passed' > "$ag_dir/jobs"
ag_look >/dev/null
eq "a run whose only failure is the summary is not run again" "0" "$(grep -c . "$ag_dir/asked")"
printf 'tests (web)\nCI passed\n' > "$ag_dir/jobs"
ag_look >/dev/null
eq "a failed job of the batch's own run is run again" "700" "$(cat "$ag_dir/asked")"
echo '700 completed success' > "$ag_dir/run"
eq "and when it passes the change is no longer held" "" "$(ag_look)"

# The red batch says which commit it was for each member, newest first, and forgets changes no longer open.
ag_reset; printf 'refs/queue/redat/9/old\tb0\nrefs/queue/redasked/300\tb0\n' >> "$ag_dir/refs"
batch_sha=b2; ag_run red_batch_mark '41 42'; unset batch_sha
eq "each member of a red batch is marked with that batch, and nothing older stays" "refs/queue/redat/41/c41b${ag_t}b2|refs/queue/redat/42/c42a${ag_t}b2|" "$(grep -v redhold "$ag_dir/refs" | sort | tr '\n' '|')"
eq "a red batch marks its members before it blames any" "1" "$(sed -n '/^batch_red()/,/^}/p' "$ag_q/halve.sh" | grep -c 'red_batch_mark "\$br_members"')"
eq "the project's red.sh and the shipped copy match" "0" "$(diff "$ag_q/red.sh" "$root/../scripts/ci/queue/red.sh" | wc -l | tr -d ' ')"
rm -rf "$ag_dir"
# The marker lands in the queue's own folder even when the drain has not named one (#5948).
ag_nodir=$(cd "$(mktemp -d)" && unset flaky_dir QUEUE_DIR && red_again "" >/dev/null 2>&1; ls -d .scratch/queue/red-again.looked 2>/dev/null)
eq "red_again with no cache folder named writes its marker under .scratch/queue, never at the root" ".scratch/queue/red-again.looked" "$ag_nodir"

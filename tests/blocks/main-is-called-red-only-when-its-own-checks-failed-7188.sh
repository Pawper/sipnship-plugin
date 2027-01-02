section 'main is called red only when its own checks failed'
. "$root/templates/scripts/ci/gate-lib.sh"
mr_dir=$(mktemp -d); mkdir -p "$mr_dir/bin"
cat > "$mr_dir/bin/gh" <<'GH'
#!/bin/sh
# The runs of main (before a filing time when asked), each run's word from its jobs, and the open red-main note.
case "$*" in
  *"-X PATCH"*) echo closed >> "$MR/closed" ;;
  *"-f title="*) echo filed >> "$MR/filed" ;;
  *"-f body="*) printf '%s\n' "$*" >> "$MR/said" ;;
  *"status=completed"*"created=%3C%3D"*) cat "$MR/before" 2>/dev/null ;;
  *"status=completed"*) case "$*" in *"&page=1"*) cat "$MR/runs" ;; esac ;;
  *"/jobs?per_page=100"*) id=${2#*actions/runs/}; cat "$MR/job-${id%%/*}" ;;
  *"issues?labels=ci-red"*"capture"*) cat "$MR/note" 2>/dev/null ;;
  *"--jq .status"*) echo completed ;;
esac
exit 0
GH
chmod +x "$mr_dir/bin/gh"
# mr_rows ID CONCLUSION WORD [ID CONCLUSION WORD...]: runs newest first, and what each one's jobs say.
mr_rows() { while [ $# -ge 3 ]; do printf '%s\tsha%s\t%s\t2026-10-19T0%s:00:00Z\tmain\n' "$1" "$1" "$2" "$((${1} % 10))"; echo "$3" > "$mr_dir/job-$1"; shift 3; done; }
mr_gate() { MR="$mr_dir" PATH="$mr_dir/bin:$PATH" sh "$root/templates/scripts/ci/gate.sh" "$@" 2>/dev/null; }
mr_early() { : > "$mr_dir/filed"; MR="$mr_dir" PATH="$mr_dir/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/templates/scripts/ci/report-red.sh" early 2>&1; }

# Seven green runs, one skipped scheduled run above them, and two old failures below: no red.
mr_rows 19 success no 18 success yes 17 success yes 16 success yes 15 success yes 14 success yes 13 success yes 12 success yes 11 failure no 10 failure no > "$mr_dir/runs"
eq "seven green runs and a skipped scheduled run count no early red" "0" "$(mr_gate early-red-count)"
eq "and no red-main issue is opened" "yes 0" "$(mr_early | grep -q 'No gate ended red' && echo yes) $(grep -c . "$mr_dir/filed" || true)"
mr_rows 29 success no 28 success other 27 success other 26 failure no 25 failure no > "$mr_dir/runs"
eq "green checks under the project's own job names end the old reds too" "0" "$(mr_gate early-red-count)"
eq "and main reads green from them" "success" "$(mr_gate last | cut -f2)"
mr_rows 39 success no 38 failure no 37 failure no 36 success yes > "$mr_dir/runs"
eq "two gates in a row that failed before their tests are still a real red" "2" "$(mr_gate early-red-count)"
eq "and it still opens the red-main issue" "1" "$(mr_early >/dev/null; grep -c . "$mr_dir/filed" || true)"
eq "the gate counts main's full job, and other jobs that ran, as checks that started" "1 1" "$(grep -c '\.name == "full"' "$root/templates/scripts/ci/gate.sh") $(grep -c 'then "other"' "$root/templates/scripts/ci/gate.sh")"

# A note raised while main was green is closed as a misreading; one raised on a red main is left.
mr_close() { : > "$mr_dir/closed"; : > "$mr_dir/said"; mr_gate close-misread; }
printf '77\t2026-10-19T09:00:00Z\t\n' > "$mr_dir/note"
mr_rows 49 success yes > "$mr_dir/runs"
mr_rows 48 success yes > "$mr_dir/before"
eq "a note opened on a green main closes at the next green reading" "closed #77" "$(mr_close)"
eq "with one plain line saying it was a misreading" "1" "$(grep -c 'This was a misreading: main had not failed' "$mr_dir/said" || true)"
mr_rows 47 failure no > "$mr_dir/before"
eq "a note opened on a red main is not called a misreading" "" "$(mr_close)"
mr_rows 46 success yes > "$mr_dir/before"; mr_rows 49 failure yes > "$mr_dir/runs"
eq "and nothing is closed while main reads red" "" "$(mr_close)"

# A queue run closes a false report itself, says so once, and stays out of the way of a real one.
. "$root/templates/scripts/ci/queue/main-run.sh"
mr_queue() { : > "$mr_dir/closed"; ( export MR="$mr_dir" PATH="$mr_dir/bin:$PATH"; here="$root/templates/scripts/ci"; QUEUE_IN_DRAIN=$1; say() { echo "$*"; }; misread_note_close ); }
mr_rows 46 success yes > "$mr_dir/before"; mr_rows 49 success yes > "$mr_dir/runs"
eq "a queue run closes a report that misread a green main, and says so" "1 1" "$(mr_queue '' | grep -c 'was a misreading of a green main') $(grep -c . "$mr_dir/closed" || true)"
eq "the batch a drain starts does not ask again" "" "$(mr_queue yes)"
mr_rows 47 failure no > "$mr_dir/before"
eq "a queue run leaves a real red report open" "0" "$(mr_queue '' >/dev/null; grep -c . "$mr_dir/closed" || true)"
eq "and the queue asks as it starts, before it picks anything" "1" "$(grep -c '^take_lock; owed_at_start; misread_note_close' "$root/templates/scripts/ci/merge-queue.sh")"

# A run that did not finish never opens the note; a failed test still does.
mr_result() { : > "$mr_dir/filed"; MR="$mr_dir" PATH="$mr_dir/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/templates/scripts/ci/report-red.sh" result success success "$1" 501 abc123 2>&1; }
eq "a cancelled run opens no red-main issue and says why" "yes 0" "$(mr_result cancelled | grep -q 'did not finish: nothing failed' && echo yes) $(grep -c . "$mr_dir/filed" || true)"
eq "a failed test still does" "1" "$(mr_result failure >/dev/null; grep -c . "$mr_dir/filed" || true)"
rm -rf "$mr_dir"

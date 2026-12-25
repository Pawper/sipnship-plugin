# Full runs of main never pile up (#4002). Sourced by its own block, "full runs of main stand aside only when safe".
# Only a landing's own run of main (a workflow_dispatch run on main) may stand aside, and only when a newer landing's
# run is in line AND tests of main are in line or running in another run (a run in progress that has a tests job not skipped and not finished). Every case goes through gate.sh decide itself, run the
# way the workflow runs it (inside set -e, command substitution), with a stand-in gh that answers from files in a
# folder and writes down each call. The stand-in answers what the jq in gate.sh would print (tab-separated rows), so
# the rule is tried here and the jq expressions are tried by hand against sample JSON. Maya's rooftop-garden app is
# the sample project; times are fixed text, nothing reads the clock.
. "$root/templates/scripts/ci/main-cover-lib.sh"
gc_gate="$root/templates/scripts/ci/gate.sh"
gc_dir=$(mktemp -d); mkdir -p "$gc_dir/bin"
cat > "$gc_dir/bin/gh" <<'GCGH'
#!/bin/sh
d=$GT_DIR
printf '%s\n' "$*" >> "$d/calls"
fx() { [ ! -e "$d/fail-$1" ] || exit 1; }
case "$*" in
  *"commits/main"*) fx head; cat "$d/head" ;;
  *"/jobs?"*) fx jobs; id=$(printf '%s' "$*" | sed -n 's#.*actions/runs/\([0-9]*\)/jobs.*#\1#p'); [ -f "$d/jobs-$id" ] || exit 1; cat "$d/jobs-$id" ;;
  *"actions/runs/$GITHUB_RUN_ID --jq"*) fx own; cat "$d/own" ;;
  *"commits?sha="*) fx commits; pg=$(printf '%s' "$*" | sed -n 's/.*[&?]page=\([0-9]*\).*/\1/p'); pg=${pg:-1}; fx "commits-page$pg"; sed -n "$(( (pg - 1) * 100 + 1 )),$(( pg * 100 ))p" "$d/commits" ;;
  *"/jobs --paginate"*) true ;;
  *"issues?state=open"*) true ;;
  *"-f title="*) printf "%s\n" "$*" > "$d/issue"; for a in "$@"; do case "$a" in body=@*) cat "${a#body=@}" >> "$d/issue" ;; esac; done; echo 55 ;;
  *"issue create"*) printf "%s\n" "$*" > "$d/issue" ;;
  *"head_sha="*) fx sha-runs; cat "$d/sha-runs" 2>/dev/null || true ;;
  *"issues?labels="*) true ;;
  *"runs?branch=main&status=queued&per_page=10"*) cat "$d/main-queued" 2>/dev/null || true ;;
  *"status=completed"*) cat "$d/runs-completed" 2>/dev/null || true ;;
  *"status="*) fx runs; st=$(printf '%s' "$*" | sed -n 's/.*status=\([a-z_]*\).*/\1/p'); fx "runs-$st"; case "$*" in *event=workflow_dispatch*) st="$st-dispatch-only" ;; esac
    n=$(printf '%s' "$*" | sed -n 's/.*per_page=\([0-9]*\).*/\1/p'); pg=$(printf '%s' "$*" | sed -n 's/.*&page=\([0-9]*\).*/\1/p'); n=${n:-30}; pg=${pg:-1}
    sed -n "$(( (pg - 1) * n + 1 )),$(( pg * n ))p" "$d/runs-$st" 2>/dev/null || true ;;
  *) exit 1 ;;
esac
GCGH
chmod +x "$gc_dir/bin/gh"
gc_tab=$(printf '\t')
gc_reset() { rm -f "$gc_dir"/fail-* "$gc_dir"/sha-runs "$gc_dir"/main-queued "$gc_dir"/jobs-* "$gc_dir"/runs-* "$gc_dir"/calls "$gc_dir"/commits "$gc_dir"/issue; printf 'sha3roof\t2026-12-04T17:34:00Z\n' > "$gc_dir/head"; : > "$gc_dir/calls"; }
# gc_runs STATUS ROWS: the runs of main in that status, "id sha created event" per line, tab-separated by this helper.
gc_runs() { printf '%s\n' "$2" | awk 'NF { printf "%s\t%s\t'"$1"'\t%s\t%s\n", $1, $2, $3, $4 }' >> "$gc_dir/runs-$1"; }
# gc_jobs ID GATE TESTS: what the jobs of run ID say: gate not skipped (yes/no), a tests job unfinished (yes/no).
gc_jobs() { printf '%s\t%s\n' "$2" "$3" > "$gc_dir/jobs-$1"; }
# gc_decide EVENT: gate.sh decide as the workflow runs it. GC_RUN, GC_SHA, GC_REF are this run's own id, commit and ref.
gc_decide() {
  (
    set -e
    export GT_DIR="$gc_dir" PATH="$gc_dir/bin:$PATH" GITHUB_RUN_ID="${GC_RUN-702}" GITHUB_SHA="${GC_SHA-sha2herbs}" GITHUB_REF="${GC_REF-refs/heads/main}" GATE_QUIET_MINUTES=60
    why=$(sh "$gc_gate" decide "$1")
    printf '%s\n' "$why"
  )
}
gc_skip="skip: a newer check of main is in line and proves this landing too"
gc_land() { gc_reset; printf '2026-12-04T17:14:00Z\n' > "$gc_dir/own"; }

# The issue's fixture: landings at 8:54, 9:14 and 9:34 AM. The first run's tests are still going when the second
# starts and the third waits; the third starts when the second has stood aside.
gc_reset; printf '2026-12-04T16:54:00Z\n' > "$gc_dir/own"
eq "the first landing's run, with nothing else in line, runs" "run" "$(GC_RUN=701 GC_SHA=sha1beds gc_decide workflow_dispatch)"
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
eq "the middle run, tests of main going and a newer landing waiting, stands aside in seconds, saying so plainly" "$gc_skip" "$(gc_decide workflow_dispatch)"
eq "the line names no commit, run number or script" "0" "$(printf '%s' "$gc_skip" | grep -cE '[0-9a-f]{7}|#[0-9]|run [0-9]|\.sh')"
gc_land; printf '2026-12-04T17:34:00Z\n' > "$gc_dir/own"
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs in_progress "702 sha2herbs 2026-12-04T17:14:00Z workflow_dispatch"; gc_jobs 702 yes no
eq "the newest run never stands aside, however much is going or older beside it" "run" "$(GC_RUN=703 GC_SHA=sha3roof gc_decide workflow_dispatch)"
# One landing, nothing else in line: what main does today.
gc_land
eq "one landing and nothing in line is a run, as on main today" "run" "$(gc_decide workflow_dispatch)"
eq "a by-hand run on main with nothing in line runs too" "run" "$(gc_decide workflow_dispatch)"

# Landings faster than machines: the older run reaches a machine while no tests of main run, so it goes ahead.
gc_land
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch
704 sha4rain 2026-12-04T17:54:00Z workflow_dispatch"; gc_jobs 703 yes no; gc_jobs 704 yes no
eq "no tests of main in line or running anywhere: the run goes ahead although two newer ones wait" "run" "$(gc_decide workflow_dispatch)"
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes no
eq "a run in progress whose tests all finished or were skipped is not tests in line: still goes ahead" "run" "$(gc_decide workflow_dispatch)"
gc_jobs 701 no yes
eq "tests in line in a run whose gate was skipped still count as tests of main in line" "$gc_skip" "$(gc_decide workflow_dispatch)"
gc_jobs 701 yes yes
eq "tests going and newer ones waiting: stands aside" "$gc_skip" "$(gc_decide workflow_dispatch)"
gc_jobs 703 no no; gc_jobs 704 no no
eq "newer runs whose gate is skipped (runs for one change) are not newer landings" "run" "$(gc_decide workflow_dispatch)"

# Not a landing's run of main: decided as today, and the in-line runs are not even read.
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
eq "a run on a batch's branch runs its tests whatever else is in line" "run" "$(GC_REF=refs/heads/batch-2026-12-04-074012 gc_decide workflow_dispatch)"
eq "a run on any other ref runs its tests whatever else is in line" "run" "$(GC_REF=refs/heads/issue-3991 gc_decide workflow_dispatch)"
eq "a run on a tag runs its tests whatever else is in line" "run" "$(GC_REF=refs/tags/v1 gc_decide workflow_dispatch)"
eq "those runs read no run of main" "0" "$(grep -c 'status=queued\|actions/runs/702' "$gc_dir/calls")"
printf 'sha3roof\t2020-01-01T00:00:00Z\n' > "$gc_dir/head"
eq "the hourly run of a quiet main decides as before and never stands aside" "run" "$(gc_decide schedule)"
eq "the hourly run reads no run of main either" "0" "$(grep -c 'status=queued\|actions/runs/702' "$gc_dir/calls")"
printf 'sha3roof\t2026-12-04T17:34:00Z\n' > "$gc_dir/head"

# The hourly run is never a newer landing's run, and is tests running only when its tests really go.
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "705 sha5hour 2026-12-04T18:00:00Z schedule"; gc_jobs 705 yes no
eq "an hourly run queued after this one is not a newer landing's run" "run" "$(gc_decide workflow_dispatch)"
gc_land
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
gc_runs in_progress "705 sha5hour 2026-12-04T17:00:00Z schedule"; gc_jobs 705 yes no
eq "an hourly run still deciding is not tests in line" "run" "$(gc_decide workflow_dispatch)"
gc_jobs 705 yes yes
eq "an hourly run whose tests are going has tests in line" "$gc_skip" "$(gc_decide workflow_dispatch)"

# A read that fails or comes back empty means the tests run.
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
eq "the same line-up, read whole, stands aside" "$gc_skip" "$(gc_decide workflow_dispatch)"
touch "$gc_dir/fail-own"
eq "this run's own start time unreadable: runs" "run" "$(gc_decide workflow_dispatch)"
rm -f "$gc_dir/fail-own"; : > "$gc_dir/own"
eq "this run's own start time empty: runs" "run" "$(gc_decide workflow_dispatch)"
printf '2026-12-04T17:14:00Z\n' > "$gc_dir/own"; touch "$gc_dir/fail-runs"
eq "the list of runs unreadable: runs" "run" "$(gc_decide workflow_dispatch)"
rm -f "$gc_dir/fail-runs"; touch "$gc_dir/fail-jobs"
eq "every run's jobs unreadable: runs" "run" "$(gc_decide workflow_dispatch)"
rm -f "$gc_dir/fail-jobs" "$gc_dir/jobs-701"
eq "the running run's jobs unreadable: no tests known to be in line, runs" "run" "$(gc_decide workflow_dispatch)"
gc_jobs 701 yes yes; rm -f "$gc_dir/jobs-703"
eq "the waiting run's jobs unreadable: no newer landing known, runs" "run" "$(gc_decide workflow_dispatch)"
gc_jobs 703 yes no; touch "$gc_dir/fail-head"
eq "main's head unreadable: a landing's run runs" "run" "$(gc_decide workflow_dispatch)"
eq "main's head unreadable: the hourly run still stands aside, as today" "skip: main cannot be read" "$(gc_decide schedule)"
rm -f "$gc_dir/fail-head"
eq "this run's commit unknown: runs" "run" "$(GC_SHA= gc_decide workflow_dispatch)"
eq "the pure decision: an empty start time runs" "run" "$(cover_decide sha2herbs '' "$(printf '701\tsha1beds\tin_progress\t100\tworkflow_dispatch\tyes\tyes\n703\tsha3roof\tqueued\t300\tworkflow_dispatch\tyes\tno\n')")"

# Same commit, a waiting run with unfinished tests, this run's own row, one list failing alone.
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "706 sha2herbs 2026-12-04T17:40:00Z workflow_dispatch"; gc_jobs 706 yes no
eq "a newer run for the same commit does not make this one stand aside" "run" "$(gc_decide workflow_dispatch)"
gc_land
gc_runs queued "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
eq "a run still waiting for a machine with unfinished tests is not tests of main in line: this one goes ahead" "run" "$(gc_decide workflow_dispatch)"
gc_land
gc_runs in_progress "702 sha2herbs 2026-12-04T17:14:00Z workflow_dispatch"; gc_jobs 702 yes yes
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
eq "this run's own row is never counted as tests in line" "run" "$(gc_decide workflow_dispatch)"
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs waiting "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
eq "a newer run listed as waiting counts as in line" "$gc_skip" "$(gc_decide workflow_dispatch)"
touch "$gc_dir/fail-runs-waiting"
eq "the waiting list failing alone: runs" "run" "$(gc_decide workflow_dispatch)"
rm -f "$gc_dir/fail-runs-waiting"; touch "$gc_dir/fail-runs-in_progress"
eq "the in-progress list failing alone: runs" "run" "$(gc_decide workflow_dispatch)"
rm -f "$gc_dir/fail-runs-in_progress"
gc_reset; printf '2026-12-04T17:14:00Z\n' > "$gc_dir/own"
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
touch "$gc_dir/fail-runs-queued"
eq "the queued list failing alone: runs" "run" "$(gc_decide workflow_dispatch)"
rm -f "$gc_dir/fail-runs-queued"
eq "the pure decision: a queued run's unfinished tests are not in progress" "run" "$(cover_decide sha2herbs 200 "$(printf '701\tsha1beds\tqueued\t100\tworkflow_dispatch\tyes\tyes\n703\tsha3roof\tqueued\t300\tworkflow_dispatch\tyes\tno\n')")"
eq "the pure decision: the same commit is not newer" "run" "$(cover_decide sha2herbs 200 "$(printf '701\tsha1beds\tin_progress\t100\tworkflow_dispatch\tyes\tyes\n706\tsha2herbs\tqueued\t300\tworkflow_dispatch\tyes\tno\n')")"

# A project that has the new gate.sh but not the library: the tests run, no list, nothing fails.
gc_nolib="$gc_dir/nolib"; mkdir -p "$gc_nolib"; cp "$root/templates/scripts/ci/gate.sh" "$root/templates/scripts/ci/gate-lib.sh" "$root/templates/scripts/ci/tests-job-lib.sh" "$gc_nolib/"
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes
gc_runs queued "703 sha3roof 2026-12-04T17:34:00Z workflow_dispatch"; gc_jobs 703 yes no
eq "without the library a landing's run runs its tests" "run" "$( (set -e; export GT_DIR="$gc_dir" PATH="$gc_dir/bin:$PATH" GITHUB_RUN_ID=702 GITHUB_SHA=sha2herbs GITHUB_REF=refs/heads/main; sh "$gc_nolib/gate.sh" decide workflow_dispatch) )"
eq "without the library the landings list says nothing" "" "$( (export GT_DIR="$gc_dir" PATH="$gc_dir/bin:$PATH"; sh "$gc_nolib/gate.sh" landings) )"

# The landings the Queue line and the red-main note name: every landing since the last green full run, by title, newest first, a batch as a batch.
gc_reset
# Newest first: a stood-aside run (tests skipped), then an hourly run that passed its tests.
printf '911\tsha0stood\n915\tsha0green\n' > "$gc_dir/runs-success"; printf '0\n' > "$gc_dir/jobs-911"; printf '3\n' > "$gc_dir/jobs-915"
{
  printf 'sha9\tMerge pull request #3989 from Maya/batch-2026-12-04-074012\t\n'
  printf 'sha8\tMerge PR #3982 into batch-2026-12-04-074012: Show the rooftop rain gauge\t\n'
  printf 'sha7b\tShow the rooftop rain gauge on the bed view (#3982)\t\n'
  printf 'sha7\tRefresh the rain gauge copy\t\n'
  printf 'sha6\tMerge PR #3981 into batch-2026-12-04-074012: Water the herb bed on a timer\t\n'
  printf 'sha6b\tWater the herb bed on a timer, first pass (#3981)\t\n'
  printf 'sha5\tMerge origin/main into rain-gauge\t\n'
  printf 'sha4\tSeed the sprout tray reminders (#412) [serial: drain]\t\n'
  printf "sha3\tMerge remote-tracking branch 'origin/herbs' into herbs\t\n"
  printf 'sha2\tLabel the compost bin (#411) [serial: drain]\t\n'
  printf 'sha0stood\tMerge origin/main into herbs\t\n'
  printf 'sha0green\tProve the sprout tray (#400) [serial: drain]\t\n'
  printf 'sha00\tAn older landing (#399) [serial: drain]\t\n'
} > "$gc_dir/commits"
gc_lands=$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof)
eq "a red newest run names three landings by title, newest first, and a batch as a batch, from the newest hourly or landing run that passed" "a batch of 2 changes|Seed the sprout tray reminders|Label the compost bin" "$(printf '%s\n' "$gc_lands" | paste -sd '|' -)"
eq "a batch member's own commit ending in a number is not a landing and the batch's count stays right" "0 a batch of 2 changes" "$(printf '%s\n' "$gc_lands" | grep -c 'rooftop rain gauge on the bed view\|first pass') $(printf '%s\n' "$gc_lands" | sed -n 1p)"
eq "the landings cost the runs, one jobs read for the run that stood aside, one for the green run, and the commits" "4" "$(wc -l < "$gc_dir/calls" | tr -d ' ')"
eq "the commits are read newest first from the commits list, never the compare read that answers oldest first" "1 0" "$(grep -c 'commits?sha=sha3roof' "$gc_dir/calls") $(grep -c 'compare/' "$gc_dir/calls")"
eq "the red-main note lists them under one plain line" "Landed since the last green full run, newest first:|- a batch of 2 changes|- Seed the sprout tray reminders|- Label the compost bin" "$(red_landings_note "$gc_lands" | paste -sd '|' -)"
eq "the Queue tab counts landings, not commits" "The next full check of main is waiting and covers 3 landings, newest first: a batch of 2 changes; Seed the sprout tray reminders; Label the compost bin." "$(main_covers_said "$gc_lands")"
eq "no landing names a number, a branch or a merge" "0" "$(printf '%s\n' "$gc_lands" | grep -ciE '#[0-9]|merge|batch-|origin')"
: > "$gc_dir/calls"; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof > /dev/null
eq "when the newest finished run proved main it is three reads" "3" "$(wc -l < "$gc_dir/calls" | tr -d ' ')"
# Five runs in a row that stood aside: the green one behind them is still found.
: > "$gc_dir/calls"; rm -f "$gc_dir/jobs-9*"; printf '921\tsha0a\n922\tsha0b\n923\tsha0c\n924\tsha0d\n925\tsha0e\n910\tsha0green\n' > "$gc_dir/runs-success"
for gc_i in 921 922 923 924 925; do printf '0\n' > "$gc_dir/jobs-$gc_i"; done
awk -F '\t' '$1 == "sha0stood" { for (k = 0; k < 5; k++) printf "sha0%c\tMerge origin/main into herbs\t\n", 97 + k } { print }' "$gc_dir/commits" > "$gc_dir/commits.new"; cat "$gc_dir/commits.new" > "$gc_dir/commits"
eq "five stood-aside runs in a row do not hide the last green run" "a batch of 2 changes|Seed the sprout tray reminders|Label the compost bin" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof | paste -sd '|' -)"
# A range longer than a page: the newest commits are the ones read, so the newest landing is named.
gc_reset; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
{ printf 'shaN\tRedraw the rooftop planting map (#4001) [serial: drain]\t\n'; awk 'BEGIN { for (i = 1; i < 100; i++) printf "shaf%d\tA member commit %d (#3%03d)\t\n", i, i, i }'; printf 'sha0green\tProve the sprout tray (#400) [serial: drain]\t\n'; } > "$gc_dir/commits"
eq "a range longer than a page still names the newest landing first" "Redraw the rooftop planting map" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof | sed -n 1p)"
: > "$gc_dir/calls"; rm -f "$gc_dir/runs-success"
eq "no finished full run found says nothing" "" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof)"
eq "more than five landings say how many more" "The next full check of main is waiting and covers 7 landings, newest first: a; b; c; d; e; and 2 more." "$(main_covers_said "$(printf 'a\nb\nc\nd\ne\nf\ng\n')")"
eq "a single landing is said in the singular" "The next full check of main is waiting and covers the landing: Show the rooftop rain gauge." "$(main_covers_said 'Show the rooftop rain gauge')"
eq "no landings known says nothing" "" "$(main_covers_said '')"
eq "no landings, no extra lines on a red note" "" "$(red_landings_note '')"
eq "a plain pull request merge says its own title" "Plant the basil row" "$(landing_subjects "$(printf 'Merge pull request #12 from Maya/basil\tPlant the basil row\n')")"

# The red-main issue carries the landings (report-red.sh through to the issue body), and carries on without the library.
gc_reset; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\nsha0green\tProve the sprout tray (#400) [serial: drain]\t\n' > "$gc_dir/commits"
gc_report() { ( export GT_DIR="$gc_dir" PATH="$gc_dir/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop; sh "$1" result success success failure 9001 sha3roof ) > /dev/null 2>&1; }
gc_report "$root/templates/scripts/ci/report-red.sh"
eq "the red-main issue body names the landings since the last green run" "yes" "$(grep -q 'Landed since the last green full run, newest first:' "$gc_dir/issue" && grep -q -- '- Seed the sprout tray reminders' "$gc_dir/issue" && echo yes)"
rm -f "$gc_dir/issue"; gc_rr="$gc_dir/rrnolib"; mkdir -p "$gc_rr"; cp "$root/templates/scripts/ci/report-red.sh" "$root/templates/scripts/ci/gate.sh" "$root/templates/scripts/ci/gate-lib.sh" "$root/templates/scripts/ci/tests-job-lib.sh" "$root/templates/scripts/ci/checkout-lib.sh" "$gc_rr/"
gc_report "$gc_rr/report-red.sh"
eq "without the library the red-main issue still opens, with no list" "yes no" "$([ -s "$gc_dir/issue" ] && echo yes) $(grep -q 'Landed since' "$gc_dir/issue" && echo yes || echo no)"

# A stretch of 201 commits (fourteen landings, the oldest last) loses none: the commits are read a page at a time until the proven one.
gc_reset; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
{ awk 'BEGIN { for (i = 1; i <= 201; i++) { if (i % 15 == 1) printf "shaL%d\tLanding %d of the planting plan (#5%02d) [serial: drain]\t\n", i, (i - 1) / 15 + 1, i % 100; else printf "shaf%d\tA member commit %d\t\n", i, i } }'; printf 'sha0green\tProve the sprout tray (#400) [serial: drain]\t\n'; } > "$gc_dir/commits"
: > "$gc_dir/calls"; gc_long=$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof)
eq "a stretch of 201 commits names all fourteen landings, the oldest included" "14 Landing 14 of the planting plan" "$(printf '%s\n' "$gc_long" | grep -c .) $(printf '%s\n' "$gc_long" | tail -n 1)"
eq "the 201 commits cost three pages, the runs once and one jobs read, and no paginated read" "3 1 1 0" "$(grep -c 'commits?sha=' "$gc_dir/calls") $(grep -c 'status=success' "$gc_dir/calls") $(grep -c '/jobs' "$gc_dir/calls") $(grep -c 'paginate' "$gc_dir/calls")"
eq "and the Queue line counts them all" "The next full check of main is waiting and covers 14 landings, newest first: Landing 1 of the planting plan; Landing 2 of the planting plan; Landing 3 of the planting plan; Landing 4 of the planting plan; Landing 5 of the planting plan; and 9 more." "$(main_covers_said "$gc_long")"
# A red run of an older commit, a newer one already green: the landings read back from the green commit behind it, not from the newer one.
gc_reset; printf '930\tshaNEWER\n910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-930"; printf '3\n' > "$gc_dir/jobs-910"
printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\nsha2\tLabel the compost bin (#411) [serial: drain]\t\nsha0green\tProve the sprout tray (#400) [serial: drain]\t\nsha00\tAn older landing (#399) [serial: drain]\t\n' > "$gc_dir/commits"
eq "an older red run names its own landings, cut at the green commit inside its range" "Seed the sprout tray reminders|Label the compost bin" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3 | paste -sd '|' -)"
eq "a newer green run outside the range costs no read of its jobs" "0" "$(grep -c 'runs/930/jobs' "$gc_dir/calls")"
# A stretch whose proven commit is on the first page reads that page only, however long the history behind it.
gc_reset; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
{ printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\nsha0green\tProve the sprout tray (#400) [serial: drain]\t\n'; awk 'BEGIN { for (i = 1; i <= 250; i++) printf "shao%d\tAn older commit %d\t\n", i, i }'; } > "$gc_dir/commits"
eq "a proven commit on the first page costs three reads, not a page more" "Seed the sprout tray reminders 3 1" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof) $(wc -l < "$gc_dir/calls" | tr -d ' ') $(grep -c 'commits?sha=' "$gc_dir/calls")"
# One-change runs the line started (told by their title: the third column says "line") are never main's check, however many finished after the proven
# commit (#6112): they take no place among the runs looked through and cost no jobs read.
gc_reset; printf '3\n' > "$gc_dir/jobs-910"
printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\nsha0green\tProve the sprout tray (#400) [serial: drain]\t\n' > "$gc_dir/commits"
for gc_i in 961 962 963 964 965 966 967 968 969 970 971 972; do printf '0\n' > "$gc_dir/jobs-$gc_i"; done
awk 'BEGIN { for (i = 1; i <= 12; i++) printf "%d\tsha3\tline\n", 960 + i; printf "910\tsha0green\tmain\n" }' > "$gc_dir/runs-success"
eq "twelve one-change runs after the proven commit do not hide it" "Seed the sprout tray reminders" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof | paste -sd '|' -)"
eq "and none of them costs a read of its jobs" "1" "$(grep -c '/jobs' "$gc_dir/calls")"
awk 'BEGIN { for (i = 1; i <= 230; i++) printf "%d\tsha3\tline\n", 2000 + i; printf "910\tsha0green\tmain\n" }' > "$gc_dir/runs-success"; : > "$gc_dir/calls"
eq "more than two pages of one-change runs do not hide it either" "Seed the sprout tray reminders 3" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof) $(grep -c 'status=success' "$gc_dir/calls")"
# Runs a title does not tell apart (a workflow with no run name, or an hourly run that skipped its tests) are read and passed over, more than ten of them too.
awk 'BEGIN { for (i = 1; i <= 12; i++) printf "%d\tsha3\tmain\n", 960 + i; printf "910\tsha0green\tmain\n" }' > "$gc_dir/runs-success"
eq "twelve runs that ran no tests after the proven commit do not hide it" "Seed the sprout tray reminders" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof | paste -sd '|' -)"
# Two proven commits in the range, the older one's run listed first (it finished later): the nearest commit is the cut.
gc_reset; printf '951\tshaA\n910\tshaB\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-951"; printf '3\n' > "$gc_dir/jobs-910"
printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\nshaB\tProve the sprout tray (#400) [serial: drain]\t\nshaM\tWater the herb bed (#398) [serial: drain]\t\nshaA\tAn older landing (#399) [serial: drain]\t\n' > "$gc_dir/commits"
eq "the cut is the proven commit nearest the head, not the run listed first" "Seed the sprout tray reminders" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof | paste -sd '|' -)"
# A change landed by hand through GitHub's own button carries no queue mark. It is on main's own line (the head, then each first parent); a batch member's
# own commit is not, and it carries its issue's number, never its pull request's, as in main's real history.
gc_reset; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
{
  printf 'shaH\tMerge pull request #3989 from Maya/batch-2026-12-04-074012\t\tshaT\n'
  printf 'shaM1\tMerge PR #3982 into batch-2026-12-04-074012: Show the rooftop rain gauge\t\tshaM2\n'
  printf 'shaM2\tShow the rooftop rain gauge on the bed view (#3970)\t\tshaT\n'
  printf 'shaT\tTrim the basil row (#430)\t\tsha0green\n'
  printf 'sha0green\tProve the sprout tray (#400) [serial: drain]\t\tshaOld\n'
} > "$gc_dir/commits"
eq "a hand landing is named beside its batch, and the batch member's own commit (its issue's number) is not" "a batch of 1 change|Trim the basil row" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof | paste -sd '|' -)"
eq "so the Queue line counts two landings, not three" "The next full check of main is waiting and covers 2 landings, newest first: a batch of 1 change; Trim the basil row." "$(main_covers_said "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof)")"
eq "a commit with no mark is not a landing, a marked one is" "Trim the basil row" "$(landing_subjects "$(printf 'Show the rooftop rain gauge on the bed view (#3970)\t\t\nTrim the basil row (#430)\t\t1\n')")"
eq "a commit read without parents (nothing marked) is not named, never guessed" "" "$(landing_subjects "$(printf 'Trim the basil row (#430)\t\n')")"
# Reads that fail on the new paths: nothing is named, the run of the script ends 0 (under set -e, as the queue runs it), and never a short list.
gc_fail_case() { ( set -e; export PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir"; out=$(sh "$gc_gate" landings sha3roof); printf '[%s] ' "$out"; echo "done" ); }
gc_reset; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
{ printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\n'; awk 'BEGIN { for (i = 1; i <= 150; i++) printf "shaf%d\tA member commit %d\t\n", i, i }'; printf 'sha0green\tProve the sprout tray (#400) [serial: drain]\t\n'; } > "$gc_dir/commits"
eq "all reads working: the landing is named" "[Seed the sprout tray reminders] done" "$(gc_fail_case)"
touch "$gc_dir/fail-commits"; eq "the commits read failing names nothing and ends well" "[] done" "$(gc_fail_case)"; rm -f "$gc_dir/fail-commits"
touch "$gc_dir/fail-commits-page2"; eq "a later page failing names nothing (the proven commit is not reached), never a short list" "[] done" "$(gc_fail_case)"; rm -f "$gc_dir/fail-commits-page2"
touch "$gc_dir/fail-jobs"; eq "a jobs read failing inside the search names nothing and ends well" "[] done" "$(gc_fail_case)"; rm -f "$gc_dir/fail-jobs"
touch "$gc_dir/fail-runs"; eq "the runs read failing names nothing and ends well" "[] done" "$(gc_fail_case)"; rm -f "$gc_dir/fail-runs"
# When nothing can be named the Queue line still says what the waiting check covers, plainly, through the helper the publish uses, under set -e.
gc_row=$(printf '703\tmain\tqueued\tworkflow_dispatch\t100\n'); touch "$gc_dir/fail-commits"
eq "a waiting landing's check with nothing nameable still gets one true line, and the run goes on" "The next full check of main is waiting and covers every landing since the last green check.|done" "$( (set -e; export PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir"; main_covers_for "$gc_row" "$gc_gate"; echo done) | paste -sd '|' -)"
rm -f "$gc_dir/fail-commits"
eq "an hourly run waiting still says nothing" "" "$(main_covers_for "$(printf '705\tmain\tqueued\tschedule\t100\n')" "$gc_gate")"
# The check that asks whether a commit already passed counts a run that stood aside (finished, no tests) as nothing.
gc_reset; printf '881\n' > "$gc_dir/sha-runs"; printf '0\n' > "$gc_dir/jobs-881"; printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\nsha0green\tProve the sprout tray (#400) [serial: drain]\t\n' > "$gc_dir/commits"
gc_report "$root/templates/scripts/ci/report-red.sh"
eq "a commit whose only success stood aside (no tests ran) is still reported red" "yes" "$([ -s "$gc_dir/issue" ] && echo yes)"
rm -f "$gc_dir/issue"; printf '3\n' > "$gc_dir/jobs-881"
gc_report "$root/templates/scripts/ci/report-red.sh"
eq "a commit with a success whose tests ran is not reported as a new red main" "no" "$([ -s "$gc_dir/issue" ] && echo yes || echo no)"
rm -f "$gc_dir/issue"; touch "$gc_dir/fail-jobs"
gc_report "$root/templates/scripts/ci/report-red.sh"
eq "a failed read of that run's jobs is not a pass: the red is still reported" "yes" "$([ -s "$gc_dir/issue" ] && echo yes)"
rm -f "$gc_dir/fail-jobs" "$gc_dir/issue"; touch "$gc_dir/fail-sha-runs"
gc_report "$root/templates/scripts/ci/report-red.sh"
eq "a failed read of the runs of that commit is not a pass either" "yes" "$([ -s "$gc_dir/issue" ] && echo yes)"
rm -f "$gc_dir/fail-sha-runs"
# The Queue tab's line, through the real publish: publish-state.sh run with a stand-in gh, the line read from what it prints.
gc_reset; printf '703\tmain\tqueued\tworkflow_dispatch\t1796400000\n' > "$gc_dir/main-queued"
printf '910\tsha0green\n' > "$gc_dir/runs-success"; printf '3\n' > "$gc_dir/jobs-910"
printf 'sha3\tSeed the sprout tray reminders (#412) [serial: drain]\t\tsha2\nsha2\tTrim the basil row (#430)\t\tsha0green\nsha0green\tProve the sprout tray (#400) [serial: drain]\t\tsha00\n' > "$gc_dir/commits"
gc_pub=$( cd "$gc_dir" && unset ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN && PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" QUEUE_DIR="$gc_dir/pubq" sh "$root/templates/scripts/ci/publish-state.sh" --mode idle --print 2>/dev/null )
eq "the published state says what the waiting check covers, a hand landing included" "1" "$(printf '%s\n' "$gc_pub" | grep -c 'The next full check of main is waiting and covers 2 landings, newest first: Seed the sprout tray reminders; Trim the basil row\.')"
rm -f "$gc_dir/runs-success"
gc_pub=$( cd "$gc_dir" && unset ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN && PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" QUEUE_DIR="$gc_dir/pubq2" sh "$root/templates/scripts/ci/publish-state.sh" --mode idle --print 2>/dev/null )
eq "with no proven commit to read back to, the published state still says the check covers every landing since the last green one" "1" "$(printf '%s\n' "$gc_pub" | grep -c 'The next full check of main is waiting and covers every landing since the last green check\.')"


# A project that has the new gate.sh but not the library: the tests run, no list, nothing fails.
gc_nolib="$gc_dir/nolib"; mkdir -p "$gc_nolib"; cp "$root/templates/scripts/ci/gate.sh" "$root/templates/scripts/ci/gate-lib.sh" "$root/templates/scripts/ci/tests-job-lib.sh" "$gc_nolib/"
gc_land
gc_runs in_progress "701 sha1beds 2026-12-04T16:54:00Z workflow_dispatch"; gc_jobs 701 yes yes

# The landings read is kept for a minute in the queue's scratch folder, so a drain reads it once however often it publishes.
printf '#!/bin/sh\necho x >> "%s/g.count"\necho "Show the rooftop rain gauge"\n' "$gc_dir" > "$gc_dir/g.sh"; : > "$gc_dir/g.count"; mkdir -p "$gc_dir/q"
gc_cover_row=$(printf '703\tmain\tqueued\tworkflow_dispatch\t100\n')
gc_c1=$(main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1000); gc_c2=$(main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1030)
eq "a second publish inside the minute says the same line and reads nothing again" "1 yes" "$(wc -l < "$gc_dir/g.count" | tr -d ' ') $([ "$gc_c1" = "$gc_c2" ] && [ -n "$gc_c1" ] && echo yes)"
main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1061 > /dev/null
eq "a minute on, the landings are read again" "2" "$(wc -l < "$gc_dir/g.count" | tr -d ' ')"
main_covers_for "$(printf '705\tmain\tqueued\tschedule\t100\n')" "$gc_dir/g.sh" "$gc_dir/q" 1100 > /dev/null
eq "a waiting hourly run reads nothing" "2" "$(wc -l < "$gc_dir/g.count" | tr -d ' ')"
# A read that names nothing is not made again while main's head is the same (#5431): the line runs main's checks, no run of main has a passed
# tests job, and each publish paged a thousand commits and read ten runs' jobs to find that out.
printf '#!/bin/sh\necho x >> "%s/g.count"\n' "$gc_dir" > "$gc_dir/g.sh"; : > "$gc_dir/g.count"; rm -rf "$gc_dir/q"; mkdir -p "$gc_dir/q"
main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1000 abc1234 > /dev/null; main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1100 abc1234 > /dev/null; main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1500 abc1234 > /dev/null
eq "an empty landings read is made once for the same head of main, however often it publishes inside ten minutes" "1" "$(wc -l < "$gc_dir/g.count" | tr -d ' ')"
gc_e=$(main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1200 abc1234)
eq "and says the plain line that stays true" "The next full check of main is waiting and covers every landing since the last green check." "$gc_e"
main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1700 abc1234 > /dev/null
eq "ten minutes on it is read again" "2" "$(wc -l < "$gc_dir/g.count" | tr -d ' ')"
main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1710 def5678 > /dev/null
eq "and at once when main has moved" "3" "$(wc -l < "$gc_dir/g.count" | tr -d ' ')"
printf '#!/bin/sh\necho x >> "%s/g.count"\necho "Show the rooftop rain gauge"\n' "$gc_dir" > "$gc_dir/g.sh"; : > "$gc_dir/g.count"; rm -rf "$gc_dir/q"; mkdir -p "$gc_dir/q"
main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1000 abc1234 > /dev/null; main_covers_for "$gc_cover_row" "$gc_dir/g.sh" "$gc_dir/q" 1100 abc1234 > /dev/null
eq "an answer that names a landing is kept a minute only, as before" "2" "$(wc -l < "$gc_dir/g.count" | tr -d ' ')"
# Ten runs whose jobs all stood aside, on a long stretch: the commits are read one page, not ten, and the runs' jobs once each.
gc_reset; : > "$gc_dir/calls"
awk 'BEGIN { for (i = 1; i <= 10; i++) printf "%d\tshaR%d\n", 960 + i, i }' > "$gc_dir/runs-success"; for gc_i in 961 962 963 964 965 966 967 968 969 970; do printf '0\n' > "$gc_dir/jobs-$gc_i"; done
awk 'BEGIN { for (i = 1; i <= 10; i++) printf "shaR%d\tMerge origin/main into herbs\t\n", i; for (i = 1; i <= 990; i++) printf "shao%d\tAn older commit %d\t\n", i, i }' > "$gc_dir/commits"
eq "no run of main with a passed tests job names no landing" "" "$(PATH="$gc_dir/bin:$PATH" GT_DIR="$gc_dir" sh "$gc_gate" landings sha3roof)"
eq "and a thousand commits cost one page, the runs once and ten jobs reads, not ten pages" "1 1 10" "$(grep -c 'commits?sha=' "$gc_dir/calls") $(grep -c 'status=success' "$gc_dir/calls") $(grep -c '/jobs' "$gc_dir/calls")"
# The batch's picture reads the round's own list of open changes while a drain runs, and the board otherwise.
gc_pd=$(mktemp -d); eval "$(sed -n '/^publish_open()/p' "$root/templates/scripts/ci/queue/state.sh")"
flaky_dir=$gc_pd; : > "$gc_pd/open.tsv"
eq "a batch's picture in a drain reads the round's list, and one named wins" "$gc_pd/open.tsv|x.tsv" "$(QUEUE_IN_DRAIN=1 publish_open batch)|$(QUEUE_IN_DRAIN=1 publish_open batch x.tsv)"
eq "the other pictures, and a batch outside a drain, read the board" "|||" "$(QUEUE_IN_DRAIN=1 publish_open idle)|$(QUEUE_IN_DRAIN=1 publish_open serial)|$(publish_open batch)|$(QUEUE_IN_DRAIN=1 publish_open draining)"
touch -d '30 minutes ago' "$gc_pd/open.tsv" 2>/dev/null || touch -t "$(date -d '30 minutes ago' +%Y%m%d%H%M 2>/dev/null)" "$gc_pd/open.tsv"
eq "a list over ten minutes old is not used" "" "$(QUEUE_IN_DRAIN=1 publish_open batch)"
rm -rf "$gc_pd"; unset flaky_dir
eq "publish_now hands the batch's picture that file" "1" "$(grep -c 'po=$(publish_open "$1" "${2:-}")' "$root/templates/scripts/ci/queue/state.sh")"
eq "publish-state.sh says the line through the cached helper, and carries on without the library" "1 1" "$(grep -c 'main_covers_for "\$main_runs" "\$here/gate.sh" "\$flaky_dir" "\$now_epoch"' "$root/templates/scripts/ci/publish-state.sh") $(grep -c '\[ ! -f "\$here/main-cover-lib.sh" \] ||' "$root/templates/scripts/ci/publish-state.sh")"
rm -rf "$gc_dir"

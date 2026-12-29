section 'the queue holds no machine while a batch is in its run'
# A queue run on a runner ends once the batch's run is asked for, and the run's own finish starts the next one (#4379).
# The sample project is Maya's rooftop-garden app: batch #900 carries #40 "Water the beds" and #42 "Shade the seedlings".
hw_q="$root/templates/scripts/ci/queue"
hw_wf="$root/templates/.github/workflows/queue-drain.yml"
hw_live=$(grep -v '^ *#' "$hw_wf")
hw_bat="$hw_q/batch.sh"

# The wake: a batch's run ends and starts a drain, however the run was started (a push by the queue's own sign-in is a
# pull request run; a dispatch, when it signs in with the workflow's token, is not).
eq "both drain jobs start for a batch's own run dispatched by the queue" "2" "$(printf '%s\n' "$hw_live" | grep -c "workflow_run.event == 'workflow_dispatch' && startsWith(github.event.workflow_run.head_branch, 'batch-')")"
eq "and every dispatched run it takes is a batch's: a dispatched run of any other branch starts none" "2 2" "$(printf '%s\n' "$hw_live" | grep -c "workflow_run.event == 'workflow_dispatch'") $(printf '%s\n' "$hw_live" | grep -c "workflow_run.event == 'workflow_dispatch' && startsWith")"
eq "the drain's own words no longer say it waits for a batch's run" "0" "$(grep -c 'still waits for a batch' "$hw_wf")"

# The rule, pure: only a run on GitHub Actions that is not a halving ends; a terminal waits as before.
hw_ends() { (. "$hw_q/wake-batch.sh"; unset GITHUB_ACTIONS QUEUE_HALVING QUEUE_BATCH_WAKE; eval "$1"; batch_wake_ends); }
eq "a drain on a runner ends; a terminal, a halving and an explicit wait do not; an explicit end does" "yes no no no yes" \
  "$(hw_ends 'GITHUB_ACTIONS=true') $(hw_ends ':') $(hw_ends 'GITHUB_ACTIONS=true; QUEUE_HALVING=yes') $(hw_ends 'GITHUB_ACTIONS=true; QUEUE_BATCH_WAKE=wait') $(hw_ends 'QUEUE_BATCH_WAKE=end')"

# batch.sh: the leave comes after the batch's run is asked for, after the lock's trap is set (so the queue's lock goes
# back when it ends: one queue at a time), and before the wait that would hold the machine.
hw_n() { grep -n "$1" "$hw_bat" | head -n 1 | cut -d: -f1; }
hw_ci=$(hw_n 'ci_dispatch "\$branch"'); hw_trap=$(hw_n 'have_lock" = yes \]; then trap'); hw_leave=$(hw_n 'batch_leave_for_wake'); hw_wait=$(hw_n '^if batch_first_wait')
eq "the leave is after the run is asked for and the trap, and before the wait" "yes" "$( [ -n "$hw_leave" ] && [ -n "$hw_trap" ] && [ "$hw_ci" -lt "$hw_leave" ] && [ "$hw_trap" -le "$hw_leave" ] && [ "$hw_leave" -lt "$hw_wait" ] && echo yes)"

hw_dir=$(mktemp -d)
hw_stub() {
  flaky_dir=$hw_dir/q; mkdir -p "$flaky_dir"; round=1; settled=""; members=""; in_run=""
  say() { echo "$*"; }
  queue_note_post() { printf '%s|%s\n' "$1" "$2" >> "$hw_dir/notes"; }
  batch_line() { printf 'line %s %s\n' "$1" "$2"; }
  close_pr() { printf 'closed %s\n' "$1"; printf 'closed %s\n' "$1" >> "$hw_dir/calls"; }
  gh_write() { printf '%s\n' "$*" >> "$hw_dir/calls"; return 0; }
  latest_run() { printf '501\tcompleted\n'; }
  check_lines() { cat "$hw_dir/checks" 2>/dev/null || true; }
  batch_red() { printf 'batch_red %s [%s]\n' "$1" "$(printf '%s' "$2" | cut -f1 | tr '\n' ' ' | sed 's/ $//')" >> "$hw_dir/calls"; return 0; }
  gh() {
    case "$*" in
      *"/issues/900/comments"*) if [ -f "$hw_dir/woken" ]; then if [ -f "$hw_dir/reruns" ] && case "$*" in *wake-rerun*) true ;; *) false ;; esac; then cat "$hw_dir/reruns"; else echo true; fi; else echo false; fi ;;
      *"/pulls/900 "*"head.ref"*) echo batch-900 ;;
      *"/pulls/"*"title"*) echo "a change" ;;
    esac
  }
}
hw_reset() { rm -rf "$hw_dir"/*; }

# Leaving: a run on a runner ends at once with the batch open, its members told, the batch noted, nothing waited for.
hw_leave() { ( . "$hw_q/wake-batch.sh"; hw_stub; batch_pr=900; carried=$(printf '40\tWater the beds\n42\tShade the seedlings\n'); unset GITHUB_ACTIONS QUEUE_HALVING QUEUE_BATCH_WAKE; eval "$1"; batch_leave_for_wake; echo went-on-to-wait ) 2>&1; }
hw_reset; hw_said=$(hw_leave 'GITHUB_ACTIONS=true')
eq "a drain on a runner leaves the batch open and ends: it never goes on to the wait" "0" "$(printf '%s\n' "$hw_said" | grep -c went-on-to-wait)"
eq "each change is told its batch's checks are running, and the batch carries the note the next drain reads" "1 1 1" "$(printf '%s\n' "$hw_said" | grep -c 'line 40 waiting') $(printf '%s\n' "$hw_said" | grep -c 'line 42 waiting') $(grep -c 'merge-queue:wake' "$hw_dir/notes")"
eq "and it closed nothing and asked GitHub for nothing more" "0" "$(test -f "$hw_dir/calls" && wc -l < "$hw_dir/calls" || echo 0)"
eq "and it marks that it left, so the drain that started it ends after its round instead of reading every change again" "yes" "$(test -f "$hw_dir/q/batch.left" && echo yes || echo no)"
hw_reset; hw_said=$(hw_leave ':')
eq "a drain in a terminal still waits as before" "1 0" "$(printf '%s\n' "$hw_said" | grep -c went-on-to-wait) $(test -f "$hw_dir/notes" && echo 1 || echo 0)"
hw_reset; hw_said=$(hw_leave 'GITHUB_ACTIONS=true; QUEUE_HALVING=yes')
eq "a halving, one process asking for its halves in turn, still waits for each" "1" "$(printf '%s\n' "$hw_said" | grep -c went-on-to-wait)"

# The way back when the wake is missed: a finished batch makes a drain owed, by the schedule, and never beside a drain.
hw_due() { (. "$hw_q/rules-due.sh"; drain_due_reason "$(printf '%s' "$1")"); }
eq "a finished batch with no drain running owes one" "1 batch(es) finished their run and nothing has landed them" "$(hw_due "$(printf 'no\t0\tsuccess\t900\tidle\t0\t0\t60\t1000\t0\t1')")"
eq "none finished, or a drain already running, owes none" "|" "$(hw_due "$(printf 'no\t0\tsuccess\t900\tidle\t0\t0\t60\t1000\t0\t0')")|$(hw_due "$(printf 'no\t1\tsuccess\t900\tidle\t0\t0\t60\t1000\t0\t1')")"
eq "the older facts, with no batch field at all, read as before" "" "$(hw_due "$(printf 'no\t0\tsuccess\t900\tidle\t0\t0\t60\t1000\t0')")"
eq "due.sh reads the open batches' finished sign-off" "1" "$(grep -c 'select(is_batch)' "$hw_q/due.sh")"

# The drain that wakes: a red batch left for a wake is halved; one that was not is closed as before; a stopped run is
# started again; the landing of a green one is the settling's own (batch-left-open.sh).
hw_red() { ( . "$hw_q/rules-batch.sh"; . "$hw_q/wake-batch.sh"; hw_stub; carried=""; unset QUEUE_CANCEL_RETRIES; eval "$1"; old_batch_red 900 "40 42" shaX; echo "settled=[$(echo $settled)] in_run=[$(echo $in_run)]" ) 2>&1; }
hw_reset; printf 'ci\tfailure\nCI passed\tfailure\n' > "$hw_dir/checks"
hw_said=$(hw_red ':')
eq "a red batch left for a wake is closed and halved, its members handed to the halving" "1 1 1" "$(grep -c 'closed 900' "$hw_dir/calls") $(grep -c 'batch_red batch-900 \[40 42\]' "$hw_dir/calls") $(printf '%s\n' "$hw_said" | grep -c 'settled=\[900 40 42\]')"
hw_reset; printf 'ci\tcancelled\nCI passed\tcancelled\n' > "$hw_dir/checks"
hw_said=$(hw_red ':')
eq "a run that was only stopped is started again, once noted, and the batch stays in its run" "1 1 0 1" "$(grep -c 'run rerun 501 --failed' "$hw_dir/calls") $(grep -c 'wake-rerun' "$hw_dir/notes") $(grep -c 'closed' "$hw_dir/calls" 2>/dev/null | awk '{ print $1 }') $(printf '%s\n' "$hw_said" | grep -c 'in_run=\[900\]')"
hw_reset; printf 'ci\tcancelled\nCI passed\tcancelled\n' > "$hw_dir/checks"
hw_said=$(hw_red 'QUEUE_CANCEL_RETRIES=0')
eq "one stopped past its tries is closed and its members tried again, never halved" "1 0" "$(grep -c 'closed 900' "$hw_dir/calls") $(grep -c 'batch_red' "$hw_dir/calls" 2>/dev/null | awk '{ print $1 }')"

# old_batch_settle sends only a batch left for a wake to the halving; any other failed batch is closed as it always was.
hw_settle() { ( . "$root/templates/scripts/ci/batch-lib.sh"; . "$hw_q/turn.sh"; . "$hw_q/rules-batch.sh"; . "$hw_q/old-batch.sh"; . "$hw_q/wake-batch.sh"; hw_stub
    batch_members() { echo "40 42"; }; required_on() { echo failed; }; old_batch_red() { echo "old_batch_red $1" >> "$hw_dir/calls"; }
    old_batch_woken() { [ -f "$hw_dir/woken" ]; }; turn_batch_live() { echo ended; }
    gh() { case "$*" in *"/pulls/900 "*"head.sha"*) echo shaX ;; *merged*) echo false ;; esac; }
    round=1; settled=""; members=""; in_run=""; old_batch_settle 900; echo "settled=[$(echo $settled)]" ) 2>&1; }
hw_reset; : > "$hw_dir/woken"; hw_settle > /dev/null
eq "a failed batch left for a wake goes to the halving" "old_batch_red 900" "$(cat "$hw_dir/calls")"
hw_reset; hw_said=$(hw_settle)
eq "a failed batch left by a run whose time was up is closed with its members free, as before" "0 1" "$(grep -c old_batch_red "$hw_dir/calls" 2>/dev/null | awk '{ print $1 }') $(printf '%s\n' "$hw_said" | grep -c 'settled=\[900')"
rm -rf "$hw_dir"

# What the run that waited did after a green batch, done by the drain that lands a batch left for a wake (#4379): a quiet
# main first, the run's length from the batch's own note, each member's ready time restored, each member settled.
hw_dir=$(mktemp -d)
hw_land() { ( . "$hw_q/wake-batch.sh"; hw_stub
    old_batch_land() { echo "land $1" >> "$hw_dir/calls"; echo shaMerged; }; wait_quiet_main() { echo "quiet $1" >> "$hw_dir/calls"; }
    settle_merged() { echo "settled $1" >> "$hw_dir/calls"; }
    old_batch_woken() { [ -f "$hw_dir/woken" ]; }
    old_batch_wake_note() { printf '<!-- merge-queue:wake -->\n<!-- merge-queue:started %s -->\n<!-- merge-queue:ready\n40\theadA\t1000\t60\n42\theadB\t1100\t70\n-->\nNote.\n' "$(( $(date +%s) - 840 ))"; }
    out=$(old_batch_land_for 900 "40 42" headX); echo "out=$out rc=$?" ) 2>&1; }
hw_reset; : > "$hw_dir/woken"; hw_said=$(hw_land)
eq "a batch left for a wake is landed after a quiet main, and each member is settled" "quiet batch|land 900|settled 40|settled 42" "$(tr '\n' '|' < "$hw_dir/calls" | sed 's/|$//')"
eq "the merge commit is what the landing says" "1" "$(printf '%s\n' "$hw_said" | grep -c 'out=shaMerged')"
eq "the run's length is counted from the note, not from this process" "yes" "$(tr -d '\r\n' < "$hw_dir/q/batch-run.seconds" | awk '$1 >= 839 && $1 <= 900 { print "yes" }')"
eq "and each member's ready time is back, so the wait from ready to landed is counted" "2" "$(grep -c 'head[AB]' "$hw_dir/q/ready.tsv")"
hw_reset; hw_said=$(hw_land)
eq "a batch that was not left for a wake is landed exactly as before: nothing added" "land 900" "$(tr '\n' '|' < "$hw_dir/calls" | sed 's/|$//')"
rm -rf "$hw_dir"

# A queue shell that writes to a pipe nobody reads says which step it was in (a woken drain once ended 141 with nothing said).
hw_st="$hw_q/state.sh"
eq "both places the queue sets its exit trap also catch a closed pipe" "2" "$(grep -c 'trap queue_pipe_exit PIPE' "$hw_st")"
hw_pd=$(mktemp -d)
hw_pipe() { sh -c 'flaky_dir=$1; queue_step="ending the drain: deploying"; eval "$(sed -n "/^queue_pipe_exit()/p" "$2")"; trap queue_pipe_exit PIPE; while :; do echo x; done' sh "$hw_pd" "$hw_st" 2>/dev/null | head -n 1 >/dev/null; }
hw_pipe
eq "a closed pipe leaves the step it ended in" "closed pipe during: ending the drain: deploying" "$(cat "$hw_pd/pipe.step" 2>/dev/null)"
eq "and a drain's end names its steps, on the two lines it ends with" "2" "$(grep -c 'queue_step="ending the drain: ' "$hw_q/../merge-queue.sh")"
rm -rf "$hw_pd"

# A drain that finished leaves with its own status when nobody reads its last line any more: the closing words fail
# their write, the shell does not die of it (a woken drain ended 141 after landing everything).
hw_xd=$(mktemp -d); mkdir -p "$hw_xd/q"
{
  printf 'set -e; flaky_dir=%s/q; log_file=%s/q/log; mode=serial; have_lock=yes; queue_step="ending the drain"; here=.\n' "$hw_xd" "$hw_xd"
  printf 'publish_now() { :; }; unlock() { have_lock=no; }; drain_retry_once() { :; }; set_repo_var() { :; }\n'
  sed -n '/^queue_pipe_exit()/p' "$hw_st"; sed -n '/^queue_exit() {/,/^}/p' "$hw_st"
  printf 'trap queue_exit EXIT; trap queue_pipe_exit PIPE\nsay() { echo "$1" || true; }\necho first; sleep 1; exit 0\n'
} > "$hw_xd/end.sh"
{ sh "$hw_xd/end.sh" 2>/dev/null; echo $? > "$hw_xd/rc"; } | head -n 1 > /dev/null
eq "a drain whose last lines nobody reads any more still ends with its own status" "0" "$(cat "$hw_xd/rc" 2>/dev/null)"
eq "and still says in its log that it is done and the lock released" "1" "$(grep -c 'queue done (exit 0); lock released' "$hw_xd/q/log" 2>/dev/null)"
rm -rf "$hw_xd"

# A line the queue says with nobody reading it does not end the run either: the line is in the log, and the work goes on
# (a woken drain's check once ended 141 on the timing line it says after unsticking, with its landing already done).
hw_sd=$(mktemp -d); mkdir -p "$hw_sd/q"
{
  printf 'set -e; flaky_dir=%s/q; log_file=%s/q/log; mode=serial; have_lock=yes; queue_step="unsticking one pull request"; here=.\n' "$hw_sd" "$hw_sd"
  printf 'publish_now() { :; }; unlock() { have_lock=no; }; drain_retry_once() { :; }; set_repo_var() { :; }\n'
  sed -n '/^queue_pipe_exit()/p;/^say()/p' "$hw_st"; sed -n '/^queue_exit() {/,/^}/p' "$hw_st"
  printf 'trap queue_exit EXIT; trap queue_pipe_exit PIPE\nsay first; sleep 1; say second; say third; exit 0\n'
} > "$hw_sd/said.sh"
{ sh "$hw_sd/said.sh" 2>/dev/null; echo $? > "$hw_sd/rc"; } | head -n 1 > /dev/null
eq "a line nobody reads in the middle of a run does not end it" "0" "$(cat "$hw_sd/rc" 2>/dev/null)"
eq "and the lines after it are still in the log" "1 1" "$(grep -c ' second$' "$hw_sd/q/log" 2>/dev/null) $(grep -c ' third$' "$hw_sd/q/log" 2>/dev/null)"
rm -rf "$hw_sd"

# A red batch's halves are asked for the same way (#4413): the half's run is asked for and the queue ends; the run's finish
# starts the next queue, which reads the half's result and goes on to the next half or names the change that broke it.
# What is left to do is kept on the half's own pull request note, never in one process's memory. Maya's rooftop-garden
# app: red batch #900 carries #40 "Water the beds", #41 "Shade the seedlings", #42 "Mulch the paths", #43 "Label the herbs".
hh_dir=$(mktemp -d)
hh_env() {
  flaky_dir=$hh_dir/q; mkdir -p "$flaky_dir"; round=1; base=main; rules=""; b_begin=""
  say() { echo "$*"; }
  batch_line() { printf 'line %s %s\n' "$1" "$2" >> "$hh_dir/calls"; }
  gh_write() { printf 'gh_write %s\n' "$*" >> "$hh_dir/calls"; return 0; }
  # As note-post.sh does when the app cannot be reached: this test loads only the files it names.
  queue_note_post() { gh_write api -X POST "repos/{owner}/{repo}/issues/$1/comments" -f body="$2"; }
  batch_suspect() { printf 'suspect %s [%s]\n' "$1" "$2" >> "$hh_dir/calls"; }
  # The fake child queue process batch_half_run starts: it records what it was handed and, when it leaves for a wake,
  # marks it as batch_leave_for_wake does.
  sh() { printf 'half [%s] chain=[%s] wake=[%s] halving=[%s] why=[%s]\n' "$*" "${QUEUE_HALF_CHAIN:-}" "${QUEUE_BATCH_WAKE:-}" "${QUEUE_HALVING:-}" "${QUEUE_HALF_WHY:-}" >> "$hh_dir/calls"; if [ -z "${hh_nowake:-}" ]; then : > "$flaky_dir/half.left"; return 0; fi; return "${hh_rc:-0}"; }
}
hh_halves() { if [ -f "$hh_dir/calls" ]; then grep -c "^half " "$hh_dir/calls" | awk "{ print \$1 }"; else echo 0; fi; }
hh_red() { ( . "$hq/rules-batch.sh"; . "$hq/halve.sh"; . "$hq/halving.sh"; . "$hq/wake-batch.sh"; hh_env
    batch_failed_test() { echo "garden-plan.test: waters the beds"; }; batch_failed_why() { :; }; batch_failed_all() { :; }
    check_lines() { :; }; main_red_issue() { :; }; red_blames() { echo yes; }; red_streak_note() { :; }; prove_once_on() { echo no; }
    red_batch_main_cause() { :; }; red_hold() { :; }; serial_one() { :; }; deploy_if_due() { :; }; red_failed_checks() { :; }
    QUEUE_IN_DRAIN=1; unset QUEUE_HALF_CHAIN QUEUE_HALVING QUEUE_BATCH_WAKE GITHUB_ACTIONS; eval "$1"
    batch_red batch-900 "$(printf '40\tWater the beds\n41\tShade the seedlings\n42\tMulch the paths\n43\tLabel the herbs\n')" "" ) 2>&1; }
hq="$hw_q"

# On a runner: only the first half's run is asked for, and what comes after it travels with it.
rm -rf "$hh_dir"/*; hh_said=$(hh_red 'GITHUB_ACTIONS=true')
eq "a red batch on a runner asks for its first half only, and the queue ends holding no machine" "1 1" "$(hh_halves) $(printf '%s\n' "$hh_said" | grep -c 'holds no machine')"
eq "the first half is the first two changes, told to end once its run is asked for, with the second half kept for after it" "yes" "$(grep -q '^half \[[^]]* --batch --base main 40 41\] chain=\[sib:42,43\] wake=\[end\] halving=\[yes\] why=\[garden-plan.test: waters the beds\]' "$hh_dir/calls" && echo yes)"
eq "nothing is judged yet: no change is named the culprit and none is told it is dropped" "0" "$(grep -c '^suspect\|dropped' "$hh_dir/calls" 2>/dev/null | awk '{ print $1 }')"
# In a terminal, as before: the halves run one after the other, in this process, with nothing carried.
rm -rf "$hh_dir"/*; hh_said=$(hh_red ':')
eq "a red batch in a terminal still runs both halves itself, one after the other, with no chain" "2 yes" "$(hh_halves) $(grep -q '^half \[[^]]* --batch --base main 42 43\] chain=\[\] wake=\[\]' "$hh_dir/calls" && echo yes)"
# A half that is itself red and halved carries the chain it was given behind its own second half.
rm -rf "$hh_dir"/*
hh_nested=$( ( . "$hq/rules-batch.sh"; . "$hq/halve.sh"; . "$hq/halving.sh"; . "$hq/wake-batch.sh"; hh_env
    batch_failed_test() { echo "garden-plan.test: waters the beds"; }; batch_failed_why() { :; }; batch_failed_all() { :; }
    check_lines() { :; }; main_red_issue() { :; }; red_blames() { echo yes; }; red_streak_note() { :; }; prove_once_on() { echo no; }
    red_batch_main_cause() { :; }; red_hold() { :; }; serial_one() { :; }; deploy_if_due() { :; }; red_failed_checks() { :; }
    QUEUE_IN_DRAIN=1; GITHUB_ACTIONS=true; unset QUEUE_HALVING QUEUE_BATCH_WAKE; QUEUE_HALF_CHAIN="sib:46,47|48"
    batch_red batch-901 "$(printf '40\tWater the beds\n41\tShade the seedlings\n')" "" ) 2>&1 )
eq "a red half asks for its own first half, behind it its second half, then what was already waiting" "yes" "$(grep -q '^half \[[^]]* --batch --base main 40\] chain=\[sib:41|sib:46,47|48\]' "$hh_dir/calls" && echo yes)"

# The chain, read by the next queue: pure steps of halving_advance.
hh_adv() { ( . "$hq/rules-batch.sh"; . "$hq/halve.sh"; . "$hq/halving.sh"; . "$hq/wake-batch.sh"; hh_env; unset GITHUB_ACTIONS QUEUE_HALVING; QUEUE_BATCH_WAKE=end; hh_nowake=; eval "$2"; halving_advance "$1" "$3" "waters the beds" ) 2>&1; }
rm -rf "$hh_dir"/*; hh_adv "sib:42,43|46" ':' 0 > /dev/null
eq "a half that landed green sends the search to its sibling: asked for, with what comes after it" "yes" "$(grep -q '^half \[[^]]* --batch --base main 42 43\] chain=\[46\]' "$hh_dir/calls" && echo yes)"
rm -rf "$hh_dir"/*; hh_said=$(hh_adv "sib:42|46" ':' 0)
eq "a lone sibling of a half that landed green is the change that broke the batch: told, held for a new push, no run asked for" "1 1 1 yes" "$(grep -c 'suspect 42 \[waters the beds\]' "$hh_dir/calls") $(grep -c 'issues/42/comments' "$hh_dir/calls") $(grep -c 'line 42 waits for a new push' "$hh_dir/calls") $(grep -q '^half \[[^]]* --batch --base main 46\]' "$hh_dir/calls" && echo yes)"
rm -rf "$hh_dir"/*; hh_adv "sib:42" ':' 1 > /dev/null
eq "a sibling after a half that went red is run, never blamed without a run" "1 0" "$(hh_halves) $(grep -c '^suspect' "$hh_dir/calls" 2>/dev/null | awk '{ print $1 }')"
rm -rf "$hh_dir"/*; hh_adv "sib:42,43|46" 'hh_nowake=yes' 0 > /dev/null
eq "a half that finished without waiting goes straight on to the next in the chain" "2" "$(hh_halves)"
rm -rf "$hh_dir"/*; hh_adv "" ':' 0 > /dev/null
eq "an empty chain starts nothing" "0" "$(hh_halves)"

# Kept on the half's pull request: its note carries the chain and the failing test, and the half is marked left.
hh_note() { ( . "$hq/wake-batch.sh"; hh_env; queue_note_post() { printf '%s|%s\n' "$1" "$2" >> "$hh_dir/notes"; }
    batch_pr=901; carried=$(printf '40\tWater the beds\n41\tShade the seedlings\n'); unset QUEUE_HALF_CHAIN QUEUE_HALF_WHY QUEUE_HALVING; QUEUE_BATCH_WAKE=end; eval "$1"; batch_leave_for_wake ) >/dev/null 2>&1; }
rm -rf "$hh_dir"/*; hh_note 'QUEUE_HALVING=yes; QUEUE_HALF_CHAIN="sib:42,43|46"; QUEUE_HALF_WHY="garden-plan.test: waters the beds"'
eq "the note on a half's pull request holds the chain and the test that failed, and the half is marked left" "1 1 1 yes" "$(grep -c 'merge-queue:halving sib:42,43|46 -->' "$hh_dir/notes") $(grep -c 'merge-queue:halving-why garden-plan.test: waters the beds -->' "$hh_dir/notes") $(grep -c 'merge-queue:wake -->' "$hh_dir/notes") $(test -f "$hh_dir/q/half.left" && echo yes)"
rm -rf "$hh_dir"/*; hh_note ':'
eq "a batch that is not a half has no chain on its note and no mark" "0 no" "$(grep -c 'merge-queue:halving' "$hh_dir/notes") $(test -f "$hh_dir/q/half.left" && echo yes || echo no)"
eq "a note's field reads back as written, and a note with none reads empty" "sib:42,43|46 |" "$(. "$hq/wake-batch.sh"; n=$(printf '<!-- merge-queue:halving sib:42,43|46 -->\n<!-- merge-queue:halving-why a test -->\n<!-- merge-queue:wake -->\n'); printf '%s ' "$(halving_note_field "$n" halving)"; printf '|%s' "$(halving_note_field "$n" nothing)")"

# The queue woken by a half's finish: green goes on from the note; red halves again with the chain handed down.
hh_after() { ( . "$hq/rules-batch.sh"; . "$hq/halve.sh"; . "$hq/halving.sh"; . "$hq/wake-batch.sh"; hh_env
    old_batch_wake_note() { printf '%s' "$1"; }; halving_advance() { printf 'advance [%s] prev=%s why=[%s]\n' "$1" "$2" "$3" >> "$hh_dir/calls"; }
    eval "$2"; halving_after_landing 901 ) >/dev/null 2>&1; }
hh_n1=$(printf '<!-- merge-queue:halving sib:42,43|46 -->\n<!-- merge-queue:halving-why waters the beds -->\n<!-- merge-queue:wake -->\n')
rm -rf "$hh_dir"/*; ( . "$hq/rules-batch.sh"; . "$hq/halve.sh"; . "$hq/halving.sh"; . "$hq/wake-batch.sh"; hh_env
    old_batch_wake_note() { printf '%s\n' "$hh_n1"; }; halving_advance() { printf 'advance [%s] prev=%s why=[%s]\n' "$1" "$2" "$3" >> "$hh_dir/calls"; }
    halving_after_landing 901 ) >/dev/null 2>&1
eq "a half that landed green goes on from its note, told it landed and why the batch went red" "advance [sib:42,43|46] prev=0 why=[waters the beds]" "$(cat "$hh_dir/calls")"
rm -rf "$hh_dir"/*; ( . "$hq/rules-batch.sh"; . "$hq/halve.sh"; . "$hq/halving.sh"; . "$hq/wake-batch.sh"; hh_env
    old_batch_wake_note() { printf '<!-- merge-queue:wake -->\n'; }; halving_advance() { echo advance >> "$hh_dir/calls"; }
    halving_after_landing 902 ) >/dev/null 2>&1
eq "a batch that was no half is landed as before: nothing goes on" "0" "$(test -f "$hh_dir/calls" && wc -l < "$hh_dir/calls" || echo 0)"
eq "old_batch_settle asks for the halves still to run after it lands a batch" "1" "$(grep -c 'halving_after_landing "\$1"' "$hw_q/old-batch.sh")"

hh_redhalf() { ( . "$hq/rules-batch.sh"; . "$hq/wake-batch.sh"; hw_dir=$hh_dir; hw_stub; flaky_dir=$hh_dir/q; mkdir -p "$flaky_dir"; carried=""
    printf 'ci\tfailure\nCI passed\tfailure\n' > "$hh_dir/checks"
    old_batch_wake_note() { printf '<!-- merge-queue:halving sib:42,43|46 -->\n<!-- merge-queue:halving-why waters the beds -->\n<!-- merge-queue:wake -->\n'; }
    batch_red() { printf 'batch_red chain=[%s] why=[%s]\n' "$QUEUE_HALF_CHAIN" "$QUEUE_HALF_WHY" >> "$hh_dir/calls"; }
    halving_advance() { printf 'advance [%s] prev=%s\n' "$1" "$2" >> "$hh_dir/calls"; }
    eval "$1"; old_batch_red 901 "40 41" shaX ) >/dev/null 2>&1; }
rm -rf "$hh_dir"/*; hh_redhalf ':'
eq "a red half is halved with the chain read from its note; when the halving ended without taking it, the chain goes on at once" "yes yes" "$(grep -q 'batch_red chain=\[sib:42,43|46\] why=\[waters the beds\]' "$hh_dir/calls" && echo yes) $(grep -q 'advance \[sib:42,43|46\] prev=1' "$hh_dir/calls" && echo yes)"
rm -rf "$hh_dir"/*; hh_redhalf 'batch_red() { printf "batch_red\n" >> "$hh_dir/calls"; : > "$flaky_dir/half.chain-taken"; }'
eq "and when the halving took the chain for its own halves, it is not run a second time" "0" "$(grep -c '^advance' "$hh_dir/calls" 2>/dev/null | awk '{ print $1 }')"
eq "the halving's code never waits in a loop for a half: no sleep, no wait in the new functions" "0" "$(sed -n '/^halving_by_wake()/,$p' "$hw_q/halving.sh" | grep -c 'sleep\|batch_wait\|batch_first_wait')"
# A change is named as the one that broke a batch only when a run showed it (#5173): in a half where a member was set
# aside as red, the half landing green says nothing of its sibling, which is run, never blamed for being the last one left.
rm -rf "$hh_dir"/*
( . "$hq/rules-batch.sh"; . "$hq/halve.sh"; . "$hq/halving.sh"; . "$hq/wake-batch.sh"; hh_env
    batch_failed_test() { echo "garden-plan.test: waters the beds"; }; batch_failed_why() { :; }; batch_failed_all() { echo x; }
    batch_culprit() { echo 41; }
    check_lines() { :; }; main_red_issue() { :; }; red_blames() { echo yes; }; red_streak_note() { :; }; prove_once_on() { echo no; }
    red_batch_main_cause() { :; }; red_hold() { :; }; serial_one() { :; }; deploy_if_due() { :; }; red_failed_checks() { :; }
    QUEUE_IN_DRAIN=1; GITHUB_ACTIONS=true; unset QUEUE_HALVING QUEUE_BATCH_WAKE; QUEUE_HALF_CHAIN="sib:46"
    batch_red batch-903 "$(printf '40\tWater the beds\n41\tShade the seedlings\n')" "" ) >/dev/null 2>&1
eq "a member set aside as red in a half takes the sibling mark off what waits behind it, so the last change left is run" "yes" "$(grep -q '^half \[[^]]* --batch --base main 40\] chain=\[46\]' "$hh_dir/calls" && echo yes)"
rm -rf "$hh_dir"

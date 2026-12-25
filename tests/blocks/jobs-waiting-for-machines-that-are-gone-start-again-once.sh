section 'jobs waiting for machines that are gone start again once'
# When the machines kept for landing change, a job already waiting still asks for the labels it asked for when it
# joined GitHub's line. Maya's rooftop-garden app has three build machines; the checks of her change "add watering
# schedule" ask for the pr label, and once the queue keeps every machine that carries it for landing, nobody can take
# them. Such a run is started again once, by itself, only while nothing in it had begun. A job some online machine
# could take, busy or idle, is only waiting its turn. gh is a stand-in that answers from files and records each call.
. "$root/templates/scripts/ci/batch-lib.sh"
sw_ci="$root/templates/scripts/ci"

# The rule, on its own.
sw_pr=$(printf 'classify\tcompleted\tsuccess\tself-hosted,windows\nchecks\tqueued\t\tself-hosted,windows,pr\nci-passed\tqueued\t\tself-hosted,windows')
sw_kept=$(printf 'online\tself-hosted,windows,kept\nonline\tself-hosted,windows,kept')
sw_busy=$(printf 'online\tself-hosted,windows,pr\nonline\tself-hosted,windows,kept')
eq "a job asking for pr while no online machine carries it: start the run again" "restart" "$(stranded_run_act "$sw_pr" "$sw_kept" classify)"
eq "a machine that carries it, even a busy one, means the job only waits its turn" "" "$(stranded_run_act "$sw_pr" "$sw_busy" classify)"
eq "an offline machine does not count" "restart" "$(stranded_run_act "$sw_pr" "$(printf 'offline\tself-hosted,windows,pr\nonline\tself-hosted,windows,kept')" classify)"
eq "a list that could not be read starts nothing" "" "$(stranded_run_act "$sw_pr" "" classify)"
eq "a run with a test part finished keeps it, and one with a job running too" "" \
  "$(stranded_run_act "$(printf 'tests (beds)\tcompleted\tsuccess\tself-hosted,windows\nchecks\tqueued\t\tself-hosted,windows,pr')" "$sw_kept" classify)$(stranded_run_act "$(printf 'app\tin_progress\t\tself-hosted,windows\nchecks\tqueued\t\tself-hosted,windows,pr')" "$sw_kept" classify)"
eq "skipped jobs are no work" "restart" "$(stranded_run_act "$(printf 'classify\tcompleted\tsuccess\tself-hosted,windows\nscreens\tcompleted\tskipped\tself-hosted,windows\nchecks\tqueued\t\tself-hosted,windows,pr')" "$sw_kept" classify)"
eq "the sign-off place's job is left to its own rescue" "" "$(stranded_run_act "$(printf 'ci-passed\tqueued\t\tsignoff')" "$sw_kept" classify)"
sw_lin=$(printf 'classify\tcompleted\tsuccess\tself-hosted,windows\ntests (beds)\tqueued\t\tself-hosted,linux,linux-build')
eq "a Linux job whose Linux machine went offline is the same case" "restart|" \
  "$(stranded_run_act "$sw_lin" "$(printf 'online\tself-hosted,windows,pr\noffline\tself-hosted,linux,linux-build')" classify)|$(stranded_run_act "$sw_lin" "$(printf 'online\tself-hosted,windows,pr\nonline\tself-hosted,linux,linux-build')" classify)"

# The queue's own function, under set -e. sw_case JOBS RUNNERS [ATTEMPT [twice|unreadable|paused]]: one open pull
# request with one run in progress; prints the calls made.
sw_case() {
  sw_dir=$(mktemp -d); mkdir -p "$sw_dir/q" "$sw_dir/state"
  cat > "$sw_dir/stubs.sh" <<'SWSTUB'
say() { printf 'say %s\n' "$1" >> ./calls; }
gh_write() { # a start (rerun) is refused while ./refuse holds a number above 0, counting it down
  printf 'gh_write %s\n' "$*" >> ./calls
  case "$*" in *"/rerun") sw_r=$(cat ./refuse 2>/dev/null || echo 0); [ "$sw_r" -gt 0 ] || return 0; echo $((sw_r - 1)) > ./refuse; return 1 ;; esac
}
gh() {
  printf 'gh %s\n' "$*" >> ./calls
  case "$*" in
    *"runs?event=pull_request&status=in_progress"*) cat ./runs.tsv ;;
    *actions/runners*) [ ! -f ./unreadable ] || return 1; cat ./runners.tsv ;;
    *"pulls?state=open"*) cat ./open.tsv ;;
    *matching-refs*) [ ! -f ./paused ] || echo "refs/queue/paused-1-501-x" ;;
    *"/jobs?"*) cat ./jobs.tsv ;;
    *actions/runs/*) case "$*" in *run_attempt*) printf 'completed\t1\n' ;; *) echo completed ;; esac ;;
  esac
}
SWSTUB
  printf '%s\n' "$1" > "$sw_dir/jobs.tsv"; printf '%s\n' "$2" > "$sw_dir/runners.tsv"
  printf '501\t%s\tabc123\t%s\n' "${SW_REF:-add-watering-schedule}" "${3:-1}" > "$sw_dir/runs.tsv"
  printf '%s\tabc123\n' "${SW_REF:-add-watering-schedule}" > "$sw_dir/open.tsv"; echo "${SW_REFUSE:-0}" > "$sw_dir/refuse"
  [ "${4:-}" != unreadable ] || : > "$sw_dir/unreadable"; [ "${4:-}" != paused ] || : > "$sw_dir/paused"
  sw_go=stranded_restart; [ "${4:-}" != twice ] || sw_go="stranded_restart; sw_last=0; stranded_restart"
  [ "${4:-}" != five ] || sw_go="stranded_restart; sw_last=0; stranded_restart; sw_last=0; stranded_restart; sw_last=0; stranded_restart; sw_last=0; stranded_restart"
  : > "$sw_dir/calls"
  (cd "$sw_dir" && HOME="$sw_dir/state" SIPNSHIP_QUEUE_STATE="$sw_dir/state" STRANDED_EVERY=0 STRANDED_SECONDS=0 sh -ec "tab=\$(printf '\t'); flaky_dir='$sw_dir/q'; log_file='$sw_dir/q/log'; gh_err=/dev/null; here='$sw_ci'; . '$sw_ci/batch-lib.sh'; . ./stubs.sh; . '$sw_ci/queue/runs.sh'; $sw_go" >/dev/null 2>&1; echo "exit $?" >> "$sw_dir/calls")
  cat "$sw_dir/calls"
}
sw_n() { printf '%s\n' "$1" | grep -c -- "$2" || true; }
sw_rr=$(printf 'online\tself-hosted,windows,kept\nonline\tself-hosted,windows,kept\nonline\tself-hosted,windows,kept')
sw_ru=$(printf 'online\tself-hosted,windows,pr\nonline\tself-hosted,windows,kept\nonline\tself-hosted,windows,kept')

sw_out=$(sw_case "$sw_pr" "$sw_rr")
eq "waiting jobs nobody can take: the run is stopped and started again, once, and the round ends well" "1|1|1|exit 0" \
  "$(sw_n "$sw_out" 'POST repos/{owner}/{repo}/actions/runs/501/cancel')|$(sw_n "$sw_out" 'POST repos/{owner}/{repo}/actions/runs/501/rerun')|$(sw_n "$sw_out" '^say runners: the checks on add-watering-schedule')|$(printf '%s\n' "$sw_out" | tail -n 1)"
sw_out=$(sw_case "$sw_pr" "$sw_rr" 1 twice)
eq "two looks in a row start it once: the claim is made before the call" "1|1" \
  "$(sw_n "$sw_out" '/cancel')|$(sw_n "$sw_out" '/rerun')"
sw_out=$(sw_case "$sw_pr" "$sw_ru")
eq "every waiting job can still be taken by some machine: nothing is started again" "0|0|exit 0" \
  "$(sw_n "$sw_out" '^gh_write')|$(sw_n "$sw_out" '/rerun')|$(printf '%s\n' "$sw_out" | tail -n 1)"
sw_out=$(sw_case "$sw_pr" "$sw_rr" 2)
eq "a run already started again by anyone is left alone" "0" "$(sw_n "$sw_out" '^gh_write')"
sw_out=$(sw_case "$sw_pr" "$sw_rr" 1 unreadable)
eq "machines that cannot be read start nothing" "0|exit 0" "$(sw_n "$sw_out" '^gh_write')|$(printf '%s\n' "$sw_out" | tail -n 1)"
sw_out=$(sw_case "$sw_pr" "$sw_rr" 1 paused)
eq "a run paused for a rushed change is left alone" "0" "$(sw_n "$sw_out" '^gh_write')"
sw_out=$(sw_case "$(printf 'tests (beds)\tcompleted\tsuccess\tself-hosted,windows\nchecks\tqueued\t\tself-hosted,windows,pr')" "$sw_rr")
eq "a run that has finished a test part is never thrown away" "0" "$(sw_n "$sw_out" '^gh_write')"
sw_out=$(sw_case "$sw_lin" "$(printf 'online\tself-hosted,windows,pr\noffline\tself-hosted,linux,linux-build')")
eq "a Linux job waiting for a Linux machine that went offline starts again too, by the same rule" "1" "$(sw_n "$sw_out" '/rerun')"

# A job that waits for a GitHub-hosted machine matches no registered runner and is not judged.
sw_host=$(printf 'classify\tcompleted\tsuccess\tself-hosted,windows\nlint\tqueued\t\tubuntu-latest')
sw_both=$(printf '%s\nchecks\tqueued\t\tself-hosted,windows,pr' "$sw_host")
eq "a hosted job waiting beside the project's own online machines starts nothing" "" "$(stranded_run_act "$sw_host" "$sw_ru" classify)"
eq "a run with both kinds is judged by its own-machine job alone" "|restart" \
  "$(stranded_run_act "$sw_both" "$sw_ru" classify)|$(stranded_run_act "$sw_both" "$sw_rr" classify)"
sw_out=$(SW_REF=batch-2026-12-15-1 sw_case "$sw_pr" "$sw_rr")
eq "a batch's own run, which the queue waits on, is left out of this look" "0" "$(sw_n "$sw_out" '^gh_write')"
sw_out=$(SW_REF=rush-add-watering sw_case "$sw_pr" "$sw_rr")
eq "and so is a rush test head's" "0" "$(sw_n "$sw_out" '^gh_write')"

# Stopped, then the start refused: nothing else is sure to start it, so the next looks try again from the claim.
sw_out=$(SW_REFUSE=1 sw_case "$sw_pr" "$sw_rr" 1 twice)
eq "a refused start is tried again at the next look and then succeeds, with the log saying what was true each time" "1|2|1|1" \
  "$(sw_n "$sw_out" '/cancel')|$(sw_n "$sw_out" '/rerun')|$(sw_n "$sw_out" 'the start was refused, so it is tried again at the next look (try 1 of 3)')|$(sw_n "$sw_out" 'started again once, nothing had run yet')"
sw_out=$(SW_REFUSE=9 sw_case "$sw_pr" "$sw_rr" 1 five)
eq "a start refused every time is tried three times in all, the run stopped once, and then says so in plain words" "1|3|1" \
  "$(sw_n "$sw_out" '/cancel')|$(sw_n "$sw_out" '/rerun')|$(sw_n "$sw_out" 'could not be started again after 3 tries; use Run it again')"
eq "a run with a place job is the place rescue's: one rule for it, not two" "" \
  "$(stranded_run_act "$(printf 'place\tcompleted\tsuccess\tself-hosted,windows\nchecks\tqueued\t\tself-hosted,windows,pr')" "$sw_rr" classify)"

# A part still waiting on Windows while a Linux machine has come free is started again, once, by the same road (#5633).
# Maya's rooftop-garden app lists "beds" for its Linux machine; its run began with every Linux machine off, so the part asked
# for Windows, and all of those are busy. The runners carry a third word, busy.
sw_lp=$(mktemp); printf '# parts for Linux\nbeds\nwatering # one more\n' > "$sw_lp"
sw_wait=$(printf 'classify\tcompleted\tsuccess\tself-hosted,windows\ntests (beds)\tqueued\t\tself-hosted,windows\nchecks\tqueued\t\tself-hosted,windows')
sw_wbusy=$(printf 'online\tself-hosted,windows\ttrue\nonline\tself-hosted,windows\ttrue')
sw_lfree=$(printf '%s\nonline\tself-hosted,linux,linux-build\tfalse' "$sw_wbusy")
eq "a Linux part waiting on busy Windows machines while a Linux machine is idle: start the run again" "restart" "$(stranded_run_act "$sw_wait" "$sw_lfree" classify "beds watering")"
eq "the part's name is read from its matrix label or as it stands" "restart" "$(stranded_run_act "$(printf 'watering\tqueued\t\tself-hosted,windows')" "$sw_lfree" classify "beds watering")"
eq "no idle Linux machine: nothing moves" "" "$(stranded_run_act "$sw_wait" "$(printf '%s\nonline\tself-hosted,linux,linux-build\ttrue' "$sw_wbusy")" classify "beds watering")"
eq "an idle Windows machine would take it at once: nothing moves" "" "$(stranded_run_act "$sw_wait" "$(printf 'online\tself-hosted,windows\tfalse\n%s' "$sw_lfree")" classify "beds watering")"
eq "a part the project does not list for Linux is left on Windows" "" "$(stranded_run_act "$sw_wait" "$sw_lfree" classify "watering")"
eq "no list of Linux parts, or no busy word: the rule is as it was" "|" "$(stranded_run_act "$sw_wait" "$sw_lfree" classify)|$(stranded_run_act "$sw_wait" "$(printf 'online\tself-hosted,windows\nonline\tself-hosted,linux,linux-build')" classify "beds")"
eq "a run with a test part finished is never thrown away for this either" "" \
  "$(stranded_run_act "$(printf 'tests (watering)\tcompleted\tsuccess\tself-hosted,windows\ntests (beds)\tqueued\t\tself-hosted,windows')" "$sw_lfree" classify "beds watering")"
LINUX_PARTS_FILE=$sw_lp; export LINUX_PARTS_FILE
sw_out=$(sw_case "$sw_wait" "$sw_lfree")
eq "the look reads the list and starts that run again: one stop, one start" "1|1" "$(sw_n "$sw_out" '/cancel')|$(sw_n "$sw_out" '/rerun')"
unset LINUX_PARTS_FILE

# A claim an earlier version left as a folder, its start still refused: the mark is found and the run started.
sw_old=$(mktemp -d); mkdir -p "$sw_old/restarted/501"; printf 'add-watering-schedule\n1\n' > "$sw_old/restarted/501/pending"
sw_out=$( . "$sw_ci/queue/stranded.sh"; say() { :; }; gh_write() { printf 'gh_write %s\n' "$*" >> "$sw_old/calls"; }
  gh() { case "$*" in *run_attempt*) printf 'completed\t1\n' ;; *) echo completed ;; esac; }
  tab=$(printf '\t'); sw_dir="$sw_old/restarted"; stranded_pending
  [ -e "$sw_dir/501.pending" ] || [ -e "$sw_dir/501/pending" ] || echo cleared >> "$sw_old/calls"
  cat "$sw_old/calls" )
eq "an earlier version's refused start is finished, and its mark cleared" "1|1" "$(sw_n "$sw_out" 'actions/runs/501/rerun')|$(sw_n "$sw_out" '^cleared')"
rm -rf "$sw_old"

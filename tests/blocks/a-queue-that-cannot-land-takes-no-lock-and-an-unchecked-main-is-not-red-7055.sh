section 'a queue that cannot land takes no lock, and an unchecked main is not a red one (queue)'
cl_q="$root/templates/scripts/ci/queue"
# cl_run SAID CMD...: CMD with a GitHub that answers the sign-in read with SAID (nothing: it accepts).
cl_run() ( cl_said=$1; shift; . "$cl_q/lock.sh"; gh() { [ -z "$cl_said" ] || { echo "$cl_said" >&2; return 1; }; }; "$@" )
eq "a sign-in GitHub refuses cannot land, said in plain words" "1" "$(cl_run 'gh: Bad credentials (HTTP 401)' queue_cannot_land | grep -c 'took no lock')"
eq "a sign-in that works says nothing" "" "$(cl_run '' queue_cannot_land)"
eq "a lost network never stops a run" "" "$(cl_run 'error connecting to api.github.com' queue_cannot_land)"
eq "on GitHub the run ends as passed, with one line" "0 1" "$(cl_out=$(GITHUB_ACTIONS=true QUEUE_LOCKED= cl_run 'HTTP 401' queue_check_can_land); printf '%s %s' "$?" "$(printf '%s\n' "$cl_out" | grep -c .)")"
eq "by hand it ends as failed" "1" "$(QUEUE_LOCKED= GITHUB_ACTIONS= cl_run 'HTTP 401' queue_check_can_land >/dev/null; echo $?)"
eq "the queue asks before it takes the lock" "yes" "$(awk '/queue_check_can_land #/ { c = NR } /^take_lock;/ { t = NR } END { if (c && c < t) print "yes" }' "$root/templates/scripts/ci/merge-queue.sh")"
# Main's check cannot be started from here: the word is "unchecked", alone on the line, and it holds nothing.
cl_dir=$(mktemp -d)
cl_main() ( . "$cl_q/state.sh"; . "$cl_q/main-run.sh"; log_file=/dev/null; gh_err=/dev/null; base=main; flaky_dir=$cl_dir; QUEUE_OWN_TOKEN=yes; QUEUE_MERGE_TOKEN=
  pr_rollup() { echo none; }; gh_write() { return 1; }; gh() { :; }; main_wait_state abc123 2>/dev/null )
eq "a main whose check could not be started reads unchecked, never pending" "unchecked" "$(cl_main)"
eq "and still unchecked at the next look" "unchecked" "$(cl_main)"
eq "an unchecked main lands as a green one does; a red one does not" "merge update" "$( . "$root/templates/scripts/ci/lib.sh"; printf '%s %s' "$(rerun_decision yes unchecked)" "$(rerun_decision yes red)")"
rm -rf "$cl_dir"

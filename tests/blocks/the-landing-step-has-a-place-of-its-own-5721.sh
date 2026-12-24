section 'the landing step has a place of its own, and is never left queued for one that has gone (#5721)'
# The queue's run takes a runner carrying only the mark "landing" while CI_LANDING_RUNNER is on, and the project's
# machines as before while it is off, unset, asked for with anywhere=true, or where QUEUE_RUNS_ON names another machine.
lp_w="$root/templates/.github/workflows/queue-drain.yml"; lp_q="$root/templates/scripts/ci"
lp_on() { node "$root/tests/runs-on-eval.js" "$lp_w" drain-windows runs-on x "$@" | tr -d ' "'; }
eq "the run takes the landing place only while the setting is on" "[landing] [self-hosted,windows] [self-hosted,windows]" "$(lp_on CI_LANDING_RUNNER=on) $(lp_on CI_LANDING_RUNNER=off) $(lp_on UNRELATED=1)"
eq "a project that named another machine for the queue keeps it" "[self-hosted,shed]" "$(lp_on CI_LANDING_RUNNER=on 'QUEUE_RUNS_ON=["self-hosted","shed"]')"
eq "the rescue's way back skips the place" "1" "$(grep -c "inputs.anywhere != 'true' &&" "$lp_w")"

# The place is never counted as a build machine, with or without a sign-off place.
lp_runners=$(printf '1\tgarden-1\tonline\tself-hosted,windows\n2\tgarden-landing\tonline\tlanding\n')
eq "the landing place is left out of the build machines" "garden-1" "$( . "$lp_q/signoff-lib.sh"; signoff_build_runners "$lp_runners" "" | cut -f2)"

# The queue keeps the setting with the machines: on while the place is online, off once it is not, nothing when it agrees.
lp_dir=$(mktemp -d "$root/../.scratch/lp.XXXXXX"); mkdir -p "$lp_dir/.github/workflows" "$lp_dir/bin"
cp "$lp_w" "$lp_dir/.github/workflows/queue-drain.yml"
lp_keep() { # CURRENT RUNNERS: the variable's writes
  (cd "$lp_dir" && . "$lp_q/signoff-lib.sh" && say() { :; } && set_repo_var() { printf '%s=%s' "$1" "$2"; } && gh_write() { printf '%s\n' "$lp_cur"; } && lp_cur=$1 && signoff_runner_keep yes "$2")
}
lp_gone=$(printf '1\tgarden-1\tonline\tself-hosted,windows\n2\tgarden-landing\toffline\tlanding\n')
eq "the setting follows the place" "CI_LANDING_RUNNER=on CI_LANDING_RUNNER=off  " "$(lp_keep '' "$lp_runners") $(lp_keep on "$lp_gone") $(lp_keep on "$lp_runners") $(lp_keep '' "$lp_gone")"

# A run left waiting for the place is asked for again on any machine, then stopped; a young one is left to wait.
cat > "$lp_dir/bin/gh" <<'LPGH'
#!/bin/sh
case "$*" in
  *"-X POST"*) printf '%s\n' "$*" >> "$LP_DIR/posts" ;;
  *runs/77/jobs*) printf '%s\tlanding\n' "$LP_SINCE" ;;
  *status=queued*) echo 77 ;;
  *workflows/queue-drain.yml/runs*) printf 'queued\t%s\n' "$LP_SINCE" ;;
esac
LPGH
chmod +x "$lp_dir/bin/gh"
lp_wake() { : > "$lp_dir/posts"; LP_DIR=$lp_dir LP_SINCE=$(date -u -d "$1" +%Y-%m-%dT%H:%M:%SZ) PATH="$lp_dir/bin:$PATH" GH_REPO=o/r REF=main sh "$lp_q/queue/wake.sh" now >/dev/null 2>&1; sed 's|.*repos/o/r/actions/||; s| -f ref=main||' "$lp_dir/posts" | tr '\n' ';'; }
eq "a run waiting ten minutes for the place starts again anywhere, and only then is stopped" "workflows/queue-drain.yml/dispatches -f inputs[anywhere]=true;runs/77/cancel;" "$(lp_wake '-10 minutes')"
eq "a run that has just been asked for is left to wait" "" "$(lp_wake '-1 minute')"

# The one administrator run adds the place with its one mark and no other, and turns the setting on.
lp_ps1="$lp_q/add-runner.ps1"
eq "the install gives the place its one mark and no default label, and turns the setting on" "1 1" "$(grep -c -F '@("--labels", "landing", "--no-default-labels")' "$lp_ps1") $(grep -c -F 'gh variable set CI_LANDING_RUNNER --repo $repo --body on' "$lp_ps1")"
eq "removing the place turns the setting off first" "1" "$(grep -c -F 'gh variable set CI_LANDING_RUNNER --repo $repo --body off' "$lp_q/remove-runner.ps1")"
rm -rf "$lp_dir"
unset lp_w lp_q lp_runners lp_dir lp_gone
unset -f lp_on lp_keep lp_wake

section 'the landing step has a place of its own, and is never left queued for one that has gone (#5721)'
# One pool (spec 009): the queue's run asks for the project's Windows machines and holds none aside, whatever a
# leftover CI_LANDING_RUNNER says, and where QUEUE_RUNS_ON names another machine it keeps that one.
lp_w="$root/templates/.github/workflows/queue-drain.yml"; lp_q="$root/templates/scripts/ci"
lp_on() { node "$root/tests/runs-on-eval.js" "$lp_w" drain-windows runs-on x "$@" | tr -d ' "'; }
eq "the run asks for any Windows machine, never a place of its own" "[self-hosted,windows] [self-hosted,windows] [self-hosted,windows]" "$(lp_on CI_LANDING_RUNNER=on) $(lp_on CI_LANDING_RUNNER=off) $(lp_on UNRELATED=1)"
eq "a project that named another machine for the queue keeps it" "[self-hosted,shed]" "$(lp_on CI_LANDING_RUNNER=on 'QUEUE_RUNS_ON=["self-hosted","shed"]')"
eq "the Linux place's way back is the one left that skips it" "1" "$(grep -c "inputs.anywhere != 'true' &&" "$lp_w")"

# A Linux label (#6983) takes a Linux place of its own while that is on, and otherwise the label, never Windows.
lp_lin() { node "$root/tests/runs-on-eval.js" "$lp_w" drain runs-on x inputs.runs_on= QUEUE_RUNS_ON=linux-build "$@" | tr -d ' "'; }
eq "a Linux queue takes the Linux place only while its setting is on" "[linux-landing] linux-build linux-build" "$(lp_lin CI_LINUX_LANDING=on) $(lp_lin CI_LINUX_LANDING=off) $(lp_lin CI_LANDING_RUNNER=on)"
eq "asked for anywhere, a Linux queue keeps its label" "linux-build" "$(lp_lin CI_LINUX_LANDING=on inputs.anywhere=true)"
eq "a Linux queue is never the Windows job's" "false" "$(node "$root/tests/runs-on-eval.js" "$lp_w" drain-windows if x inputs.runs_on= QUEUE_RUNS_ON=linux-build CI_LANDING_RUNNER=on CI_LINUX_LANDING=on | tr -d ' ')"
unset -f lp_lin
# Moved to the Linux place itself and left waiting there: asked for anywhere, it runs on Windows.
lp_moved() { node "$root/tests/runs-on-eval.js" "$lp_w" "$1" "$2" x inputs.runs_on= QUEUE_RUNS_ON=linux-landing CI_LINUX_LANDING=on "inputs.anywhere=$3" | tr -d ' "'; }
eq "a queue moved to the Linux place waits there while nothing asks otherwise" "true false" "$(lp_moved drain if false) $(lp_moved drain-windows if false)"
eq "asked for anywhere, it runs on a Windows machine" "false true [self-hosted,windows]" "$(lp_moved drain if true) $(lp_moved drain-windows if true) $(lp_moved drain-windows runs-on true)"
unset -f lp_moved

# The place is never counted as a build machine, with or without a sign-off place.
lp_runners=$(printf '1\tgarden-1\tonline\tself-hosted,windows\n2\tgarden-landing\tonline\tlanding\n3\tgarden-linux-landing\toffline\tlinux-landing\n')
eq "the landing place is left out of the build machines" "garden-1" "$( . "$lp_q/signoff-lib.sh"; signoff_build_runners "$lp_runners" "" | cut -f2)"

# The queue keeps the setting with the machines: on while the place is online, off once it is not, nothing when it agrees.
lp_dir=$(mktemp -d "$root/../.scratch/lp.XXXXXX"); mkdir -p "$lp_dir/.github/workflows" "$lp_dir/bin"
cp "$lp_w" "$lp_dir/.github/workflows/queue-drain.yml"
lp_keep() { # CURRENT RUNNERS: the variable's writes
  (cd "$lp_dir" && . "$lp_q/signoff-lib.sh" && say() { :; } && set_repo_var() { printf '%s=%s' "$1" "$2"; } && gh_write() { case "$*" in *CI_LINUX*) printf '%s\n' "$lp_lcur" ;; *) printf '%s\n' "$lp_cur" ;; esac; } && lp_cur=$1 && signoff_runner_keep yes "$2")
}
lp_gone=$(printf '1\tgarden-1\tonline\tself-hosted,windows\n2\tgarden-landing\toffline\tlanding\n')
eq "the workflow no longer names the Windows place, so nothing keeps its setting" "   " "$(lp_keep '' "$lp_runners") $(lp_keep on "$lp_gone") $(lp_keep on "$lp_runners") $(lp_keep '' "$lp_gone")"
lp_linux=$(printf '1\tgarden-7\tonline\tself-hosted,linux,linux-build\n2\tgarden-linux-landing\tonline\tlinux-landing\n')
eq "the Linux setting follows the Linux place" "CI_LINUX_LANDING=on CI_LINUX_LANDING=off" "$(lp_keep '' "$lp_linux") $(lp_lcur=on; lp_keep '' "$lp_gone")"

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

# With no check finishing and no change moving, GitHub's timer does the same, and nothing else.
lp_tick() { : > "$lp_dir/posts"; LP_DIR=$lp_dir LP_SINCE=$(date -u -d "$1" +%Y-%m-%dT%H:%M:%SZ) PATH="$lp_dir/bin:$PATH" GH_REPO=o/r REF=main sh "$lp_q/queue/wake.sh" unstick 2>&1; }
eq "the timer starts a run that waited for a gone place again" "1 2" "$(lp_tick '-10 minutes' | grep -c 'started again on any machine') $(grep -c . "$lp_dir/posts")"
eq "a run just asked for is left, and the timer starts nothing of its own" "1 0" "$(lp_tick '-1 minute' | grep -c 'No drain has waited too long') $(grep -c . "$lp_dir/posts")"
lp_wk="$root/templates/.github/workflows/queue-wake.yml"
lp_due() { node "$root/tests/runs-on-eval.js" "$lp_wk" unstick if schedule "$@" | tr -d ' '; }
eq "the timer takes a machine only where the queue lands on Linux" "true true false false false" \
  "$(lp_due QUEUE_RUNS_ON=linux-landing) $(lp_due QUEUE_RUNS_ON=linux-build CI_LINUX_LANDING=on) $(lp_due QUEUE_RUNS_ON=linux-build) $(lp_due QUEUE_RUNS_ON=windows CI_LINUX_LANDING=on) $(lp_due UNRELATED=1)"
unset lp_wk; unset -f lp_tick lp_due

# The one administrator run adds the place with its one mark and no other, and turns the setting on.
lp_ps1="$lp_q/add-runner.ps1"
eq "the install gives the place its one mark and no default label, and turns the setting on" "1 1" "$(grep -c -F '@("--labels", "landing", "--no-default-labels")' "$lp_ps1") $(grep -c -F 'gh variable set CI_LANDING_RUNNER --repo $repo --body on' "$lp_ps1")"
eq "the Linux install gives the place its one mark and no default label, and turns its setting on" "1 1" "$(grep -c -F '$only = @(if ($Labels -eq $mark) { "--no-default-labels" })' "$lp_q/add-linux-runner.ps1") $(grep -c -F 'gh variable set CI_LINUX_LANDING --repo $repo --body on' "$lp_q/add-linux-runner.ps1")"
eq "removing the place turns the setting off first" "1" "$(grep -c -F 'gh variable set CI_LANDING_RUNNER --repo $repo --body off' "$lp_q/remove-runner.ps1")"
rm -rf "$lp_dir"
unset lp_w lp_q lp_runners lp_dir lp_gone lp_linux
unset -f lp_on lp_keep lp_wake

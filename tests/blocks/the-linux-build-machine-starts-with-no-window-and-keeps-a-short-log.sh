section 'the Linux build machine starts with no window and keeps a short log'
# The task that starts the Linux build machine used to open a terminal window that stayed on the desktop. It now
# starts through conhost --headless, and the machine's output goes to a log in its folder that never grows past
# its last 200 KB. Maya's rooftop-garden app has a build machine named "garden-7". Nothing here makes a task or
# touches a Linux: the action text comes from the script's own pure part, and the launcher runs against a stand-in
# run.sh in a temporary folder.
lr_ps1="$root/templates/scripts/ci/add-linux-runner.ps1"
lr_sh="$root/templates/scripts/ci/add-linux-runner.sh"
eq "the task starts wsl.exe through a headless console" "1" "$(grep -c -F -- '--headless wsl.exe -d $Distro --exec $RunnerFolder/start.sh' "$lr_ps1")"
eq "the console host is the system one" "1" "$(grep -c -F 'conhost.exe' "$lr_ps1")"
eq "the task action is built by the function, not inline" "0" "$(grep -c -F 'New-ScheduledTaskAction -Execute "wsl.exe"' "$lr_ps1")"
eq "the log sits in the runner folder" "1" "$(grep -c -F '"$RunnerFolder/runner.log"' "$lr_ps1")"
eq "a visible task is told apart in the check" "1" "$(grep -c -F 'Test-LinuxRunnerTaskVisible' "$lr_ps1" | awk '{print ($1>=2)?1:0}')"
eq "the task-only path remakes the launcher" "1" "$(grep -c -F -- '--write-start $runnerFolder' "$lr_ps1")"
lr_ps=$(command -v pwsh || command -v powershell || true)
if [ -n "$lr_ps" ]; then
  lr_out=$(MSYS_NO_PATHCONV=1 "$lr_ps" -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$lr_ps1" 2>/dev/null || echo "$lr_ps1")" -Distro Ubuntu -ShowAction /home/maya/actions-runner-garden/garden-7 2>&1 | tr -d '\r')
  eq "the action text is headless and names the launcher" "Argument: --headless wsl.exe -d Ubuntu --exec /home/maya/actions-runner-garden/garden-7/start.sh" "$(printf '%s\n' "$lr_out" | grep '^Argument:')"
  eq "the action's program is conhost" "1" "$(printf '%s\n' "$lr_out" | grep -c '^Execute: .*conhost.exe$')"
  eq "the log path is under the runner folder" "Log: /home/maya/actions-runner-garden/garden-7/runner.log" "$(printf '%s\n' "$lr_out" | grep '^Log:')"
fi
lr_d=$(mktemp -d)
cat > "$lr_d/run.sh" <<'LRRUN'
#!/bin/sh
echo "garden-7 listening for jobs"
echo "oops, a problem" >&2
exit 3
LRRUN
chmod +x "$lr_d/run.sh"
lr_text=$(HOME=/home/maya sh "$lr_sh" --start-script "$lr_d")
eq "the launcher enters the runner folder" "1" "$(printf '%s\n' "$lr_text" | grep -c -F "cd \"$lr_d\"")"
eq "the launcher starts every job with no session bus and no display" "1" "$(printf '%s\n' "$lr_text" | grep -c '^unset DBUS_SESSION_BUS_ADDRESS DISPLAY WAYLAND_DISPLAY$')"
eq "the check names a launcher that is the old kind" "1" "$(grep -c -F 'is the old one' "$lr_sh")"
eq "the script finds its project from its own place" "1" "$(grep -c -F 'remote get-url origin' "$lr_ps1")"
eq "the launcher puts the user's own folders first" "1" "$(printf '%s\n' "$lr_text" | grep -c '^PATH=/home/maya/.local/bin:/home/maya/.local/node/bin:')"
printf '%s\n' "$lr_text" > "$lr_d/start.sh"; chmod +x "$lr_d/start.sh"
head -c 300000 /dev/zero | tr '\0' 'x' > "$lr_d/runner.log"
sh "$lr_d/start.sh"; lr_code=$?
eq "the launcher passes the runner's exit code on, so the task restarts it" "3" "$lr_code"
eq "the runner's output, errors too, is in the log" "2" "$(grep -c -E 'garden-7 listening|oops' "$lr_d/runner.log")"
lr_size=$(wc -c < "$lr_d/runner.log" | tr -d ' ')
eq "a log over 200 KB is cut at the start" "1" "$([ "$lr_size" -le 200100 ] && [ "$lr_size" -ge 190000 ] && echo 1 || echo 0)"
eq "the newest lines are the ones kept" "1" "$(tail -n 1 "$lr_d/runner.log" | grep -c 'oops')"
eq "no stray file is left by the trim" "0" "$(ls "$lr_d" | grep -c 'runner.log.new')"
mkdir -p "$lr_d/old"; printf '#!/bin/sh\nexec ./run.sh\n' > "$lr_d/old/start.sh"
HOME=/home/maya sh "$lr_sh" --write-start "$lr_d/old" > /dev/null
eq "the task-only path replaces an old launcher with the logging one" "1" "$(grep -c 'runner.log' "$lr_d/old/start.sh")"
eq "the remade launcher can be run" "1" "$([ -x "$lr_d/old/start.sh" ] && echo 1 || echo 0)"

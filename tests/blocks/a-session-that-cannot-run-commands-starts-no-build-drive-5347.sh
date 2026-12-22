section 'a session that cannot run commands starts no build agent (drive, #5347)'
. "$root/scripts/drive/commands-access-lib.sh"
# Maya's rooftop-garden app: two goals that build, one that only merges main in.
ca_goals=$(printf 'dispatch 4\tWater the beds\nmerge-main 42\tTitle\ndispatch 7 9\tShow the next watering\n')
eq "a probe of commands that run is ok" "ok" "$(commands_probe 20 'true' 'true')"
eq "a probe names the first command that is refused" "denied false" "$(commands_probe 20 'true' 'false' 'true')"
ca_denied=$(commands_access_report "denied npx")
eq "an ok probe reports ok" "ok" "$(commands_access_report ok)"
eq "a refused probe reports held, waits and detail" "held waits detail" "$(printf '%s\n' "$ca_denied" | sed 's/:.*//' | tr '\n' ' ' | sed 's/ $//')"
eq "the waits line is the plain Work tab sentence" "waits: This round's work needs a session that can run commands; it starts from the next one that can" "$(printf '%s\n' "$ca_denied" | grep '^waits:')"
eq "access fine, every goal stays" "$ca_goals" "$(hold_no_commands "$ca_goals" ok)"
eq "no access, builds are held in one line and the git-only goal goes on" "merge-main 42	Title
held: 2 goal(s) not started, no agent can be started from here yet, because this session cannot run a build's commands" "$(hold_no_commands "$ca_goals" "$ca_denied")"
# The script: a refused command holds, a passing one lets the same goals through on the next run.
eq "the script says ok when the check is off" "ok" "$(COMMANDS_ACCESS_CHECK=off sh "$root/scripts/drive/commands-access.sh")"
eq "the script holds when a command is refused" "held waits detail" "$(COMMANDS_ACCESS_CHECK= COMMANDS_ACCESS_PROBE='true;false' sh "$root/scripts/drive/commands-access.sh" | sed 's/:.*//' | tr '\n' ' ' | sed 's/ $//')"
eq "the next run with a passing probe starts the same units" "ok" "$(COMMANDS_ACCESS_CHECK= COMMANDS_ACCESS_PROBE='true;true' sh "$root/scripts/drive/commands-access.sh")"
eq "approval.sh holds builds when the probe says no" "1" "$(grep -c 'hold_no_commands_for_builds "$approved"' "$root/scripts/drive/approval.sh")"

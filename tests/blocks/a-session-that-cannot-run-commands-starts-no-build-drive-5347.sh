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
# A fix re-runs tests, so it is held like a build; merging main in still goes (#6476).
ca_fix=$(printf 'fix-pr 43\tWater the beds\nmerge-main 42\tTitle\n')
eq "no access, a fix is held and the merge goal goes on" "merge-main 42	Title
held: 1 goal(s) not started, no agent can be started from here yet, because this session cannot run a build's commands" "$(hold_no_commands "$ca_fix" "$ca_denied")"
# The script: a refused command holds,a passing one lets the same goals through on the next run.
eq "the script says ok when the check is off" "ok" "$(COMMANDS_ACCESS_CHECK=off sh "$root/scripts/drive/commands-access.sh")"
eq "the script holds when a command is refused" "held waits detail" "$(COMMANDS_ACCESS_CHECK= COMMANDS_ACCESS_PUSH=off COMMANDS_ACCESS_PROBE='true;false' sh "$root/scripts/drive/commands-access.sh" | sed 's/:.*//' | tr '\n' ' ' | sed 's/ $//')"
eq "the next run with a passing probe starts the same units" "ok" "$(COMMANDS_ACCESS_CHECK= COMMANDS_ACCESS_PUSH=off COMMANDS_ACCESS_PROBE='true;true' sh "$root/scripts/drive/commands-access.sh")"
eq "approval.sh holds builds when the probe says no" "1" "$(grep -c 'hold_no_commands_for_builds "$approved"' "$root/scripts/drive/approval.sh")"
# A push that cannot sign in holds the drive before any agent starts (#5855). The stand-in remote is a git remote
# helper that refuses the sign-in the way a remote does; Maya's rooftop-garden repository is the sample.
eq "a push-header refusal holds in plain words" "held waits detail" "$(commands_access_report 'denied push-header' | sed 's/:.*//' | tr '\n' ' ' | sed 's/ $//')"
eq "a refused push says pushes are refused on this computer" "1" "$(commands_access_report 'denied push' | grep -c '^held: .*pushes are being refused on this computer')"
pr_dir=$(mktemp -d); mkdir -p "$pr_dir/bin" "$pr_dir/maya-rooftop-garden"
printf '#!/bin/sh\necho "fatal: Authentication failed for refuse://maya/rooftop-garden" >&2\nexit 1\n' > "$pr_dir/bin/git-remote-refuse"
chmod +x "$pr_dir/bin/git-remote-refuse"
git -C "$pr_dir/maya-rooftop-garden" init -q
eq "a checkout with no remote has nothing to sign in to" "ok" "$(cd "$pr_dir/maya-rooftop-garden" && push_probe 20)"
git -C "$pr_dir/maya-rooftop-garden" remote add origin refuse://maya/rooftop-garden
eq "a remote that refuses the sign-in is denied" "denied push" "$(cd "$pr_dir/maya-rooftop-garden" && PATH="$pr_dir/bin:$PATH" push_probe 20)"
git -C "$pr_dir/maya-rooftop-garden" config http.https://example.test/.extraheader "AUTHORIZATION: basic not-a-real-value"
pr_out=$(cd "$pr_dir/maya-rooftop-garden" && PATH="$pr_dir/bin:$PATH" push_probe 20)
eq "a stored sign-in header is named as the cause" "denied push-header" "$pr_out"
pr_script=$(cd "$pr_dir/maya-rooftop-garden" && PATH="$pr_dir/bin:$PATH" COMMANDS_ACCESS_CHECK= COMMANDS_ACCESS_PROBE='true' sh "$root/scripts/drive/commands-access.sh")
eq "the script holds with held, waits and detail" "held waits detail" "$(printf '%s\n' "$pr_script" | sed 's/:.*//' | tr '\n' ' ' | sed 's/ $//')"
eq "the header's value is never printed" "0" "$(printf '%s\n' "$pr_script" | grep -c 'not-a-real-value')"
eq "the push check can be skipped" "ok" "$(cd "$pr_dir/maya-rooftop-garden" && PATH="$pr_dir/bin:$PATH" COMMANDS_ACCESS_CHECK= COMMANDS_ACCESS_PUSH=off COMMANDS_ACCESS_PROBE='true' sh "$root/scripts/drive/commands-access.sh")"
rm -rf "$pr_dir"

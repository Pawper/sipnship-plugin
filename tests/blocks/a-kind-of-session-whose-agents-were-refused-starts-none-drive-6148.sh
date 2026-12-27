section 'a kind of session whose agents were refused commands starts no more (drive, #6148)'
. "$root/scripts/drive/commands-access-lib.sh"
# Maya's rooftop-garden app: a helper is refused its commands, and the next look in the same kind of session holds.
ar_dir=$(mktemp -d); mkdir -p "$ar_dir/bin"
ar_was=${COMMANDS_REFUSED_FILE:-}; ar_kind_was=${SIPNSHIP_SESSION_KIND:-}; ar_check_was=${COMMANDS_ACCESS_CHECK:-}
COMMANDS_REFUSED_FILE="$ar_dir/refused.tsv"; SIPNSHIP_SESSION_KIND=desktop-scheduled; COMMANDS_ACCESS_CHECK=
export COMMANDS_REFUSED_FILE SIPNSHIP_SESSION_KIND COMMANDS_ACCESS_CHECK
eq "refused install and tests is a build refusal" "build" "$(commands_refused_scope 'I was refused install, search and test commands, so nothing was built')"
eq "a refused claim or merge holds merges too" "merge merge" "$(commands_refused_scope 'it was refused its claim command') $(commands_refused_scope 'the merge command was refused')"
eq "other reasons name no refused command" "" "$(commands_refused_scope 'too large, remainder is the soil probe page')$(commands_refused_scope 'the design in #9 has not landed')"
eq "a refusal is a fault of the start, no round of the issue's" "yes" "$(empty_round_fault 'I was refused the test command')"
eq "nothing known yet" "unknown" "$(commands_agents_state)"
cat > "$ar_dir/bin/gh" <<'ARGH'
#!/bin/sh
case "$*" in
  *"issues/42 --jq .state") echo open ;;
  *"issues/42 --jq"*) printf 'open\tstate:in-progress\n' ;;
  *"-X POST"*|*"-X PATCH"*|*"-X PUT"*) printf '7\n' ;;
esac
exit 0
ARGH
chmod +x "$ar_dir/bin/gh"
ar_out=$(cd "$ar_dir" && PATH="$ar_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" 42 release 9-9 'I was refused install, search and test commands' 2>/dev/null)
eq "a release for refused commands says no start-again" "0" "$(printf '%s\n' "$ar_out" | grep -c '^start-again')"
eq "and keeps what was refused for this kind of session" "build" "$(commands_agents_state)"
ar_claim=$(cd "$ar_dir" && PATH="$ar_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" 42 claim 8-8 2>/dev/null)
eq "the next look claims nothing" "1" "$(printf '%s\n' "$ar_claim" | grep -c '^taken: an agent started from this kind of session was refused commands')"
eq "the approval's check holds, with the Work tab's line" "held waits detail" "$(sh "$root/scripts/drive/commands-access.sh" | sed 's/:.*//' | tr '\n' ' ' | sed 's/ $//')"
ar_goals=$(printf 'dispatch 4\tWater the beds\nmerge-main 42\tTitle\n')
eq "a build refusal leaves the merge goal" "merge-main 42	Title" "$(hold_no_commands_for_builds "$ar_goals" "$root/scripts/drive" | grep -v '^held: ')"
eq "and a merge agent may start" "ok" "$(sh "$root/scripts/drive/commands-access.sh" merge)"
eq "another kind of session is not held" "unknown" "$(SIPNSHIP_SESSION_KIND=desktop commands_agents_state)"
sh "$root/scripts/drive/commands-access.sh" record 'it was refused its claim command' >/dev/null
eq "a refused claim holds merge goals and agents" "held held" "$(hold_no_commands_for_builds 'merge-main 42	Title' "$root/scripts/drive" | sed -n 's/:.*//p' | tr -d '\n') $(sh "$root/scripts/drive/commands-access.sh" merge | head -n 1 | sed 's/:.*//')"
sh "$root/scripts/drive/commands-access.sh" record ok >/dev/null
eq "a probe agent that runs everything clears it" "ok" "$(commands_agents_state)"
commands_record build
eq "an old refusal no longer holds" "unknown" "$(COMMANDS_REFUSED_TTL=0 commands_agents_state)"
# Held agents also hold the look's own calls for one (#6459): a red change owed a fix waits, an answer still goes.
eq "a fix agent owed is taken out and counted" "refused-ask 43 words|agents-held 1|" "$(hold_agent_lines 'fix-agent 42: Water the beds
refused-ask 43 words' | tr '\n' '|')"
eq "a hold request needs no agent and stays" "hold-agent 7 by maya|agents-held 1|" "$(hold_agent_lines 'start-next 5 by maya
hold-agent 7 by maya' | tr '\n' '|')"
ar_said=$(hold_agent_work 'fix-agent 42: Water the beds' 'start-next 5 by maya
hold-agent 7 by maya' >/dev/null; hold_agent_work 'fix-agent 42: Water the beds' 'start-next 5 by maya
hold-agent 7 by maya')
eq "the look says once that work waits for a session that can start an agent" "1" "$(printf '%s\n' "$ar_said" | grep -c '^held: no agent is started from this kind of session.* 2 piece(s) of work, a red change owed a fix among them')"
hold_agent_work 'fix-agent 42: Water the beds' 'start-next 5 by maya
hold-agent 7 by maya' >/dev/null
eq "no fix is owed and only the hold request stays" "|hold-agent 7 by maya" "$hold_fix|$hold_req"
COMMANDS_REFUSED_FILE=$ar_was; SIPNSHIP_SESSION_KIND=$ar_kind_was; COMMANDS_ACCESS_CHECK=$ar_check_was
mv "$ar_dir" "$ar_dir.done" 2>/dev/null || true

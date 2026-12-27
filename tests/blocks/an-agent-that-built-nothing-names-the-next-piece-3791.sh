section 'an agent that built nothing names the next piece, and a start fault is started again (drive)'
. "$root/tests/plan-ready-case.sh"
. "$root/scripts/drive/empty-round-lib.sh"
er_tab=$(printf '\t')
er_why='too large for one change, the remainder is the soil probe page.'
eq "a named remainder is read from the reason" "the soil probe page" "$(empty_round_left "$er_why")"
eq "a reason naming no remainder names none" "" "$(empty_round_left 'waits for the owner to answer')"
eq "the note keeps the reason and says what is left" "Nothing was built here: $er_why
Left: the soil probe page" "$(empty_round_note "$er_why")"
er_said=$(empty_round_note "$er_why" | awk 'NR > 1 { printf "\\n" } { printf "%s", $0 }')
eq "the next plan carries the remainder as its own piece" "yes" "$(plan_case "$(prc_row 41 'Soil sensors' 'Sensors and pages.')" '' "$er_said" | grep -qF '(left: the soil probe page)' && echo yes || echo no)"
eq "an agent that could not run commands is a fault of the start" "yes yes yes no" "$(empty_round_fault 'The agent could not run shell commands in this session, so nothing was built') $(empty_round_fault 'the agent could not run commands in this session') $(empty_round_fault 'no agent could start: this account cannot write to the worktrees folder') $(empty_round_fault "$er_why")"
eq "a start fault leaves no left note" "1" "$(empty_round_note 'could not run commands; remainder is all of it' | grep -c .)"
eq "the release says so, and the skill starts it again in the same tick" "1 1" "$(grep -c 'echo "start-again \$issue"' "$root/scripts/drive/claim.sh") $(grep -c 'start-again N' "$root/skills/project-drive/SKILL.md" | awk '{ print ($1 > 0) }')"
# Two rounds in a row that built nothing and named no next piece: the same round is not proposed a third time.
er_two='Nothing was built here: the agent could not tell where the soil page lives\nClaim released: 1-2\nSet back to ready at 1:10 PM.
Nothing was built here: bundle ended; another change opened'
er_row=$(prc_row 42 'Soil sensors' 'Sensors and pages.')
eq "two rounds in a row that built nothing hold the issue, in the agent's words" "hold${er_tab}42${er_tab}Soil sensors${er_tab}Two rounds in a row built nothing on it and named no next piece (the last said: Nothing was built here: bundle ended; another change opened); it is proposed again once someone writes on it" "$(plan_case "$er_row" '' "$er_two")"
eq "one round that built nothing holds the issue too, until it changes (#5212)" "hold" "$(plan_case "$er_row" '' 'Nothing was built here: bundle ended' | cut -f1)"
eq "a word written after them proposes it again" "42" "$(plan_case "$er_row" '' "$(printf '%s\n%s\n' "$er_two" 'The soil page lives in src/soil.')" | cut -f1)"
eq "one round that named a next piece is planned, not held" "yes" "$(plan_case "$er_row" '' "$er_said" | grep -qF '(left: the soil probe page)' && echo yes || echo no)"
eq "two rounds in a row hold it even with a next piece named (#6502)" "hold" "$(plan_case "$er_row" '' "$(printf '%s\n%s\n' 'Nothing was built here: x' "$er_said")" | cut -f1)"
eq "a word written after those two proposes it again" "42" "$(plan_case "$er_row" '' "$(printf '%s\n%s\n%s\n' 'Nothing was built here: x' "$er_said" 'Start with the probe list.')" | cut -f1)"
eq "a fault of the start before it is no round" "42" "$(plan_case "$er_row" '' "$(printf '%s\n%s\n' 'Nothing was built here: the agent could not run commands in this session' "$er_said")" | cut -f1)"
eq "a fault of the start is no round of the issue's" "42" "$(plan_case "$er_row" '' "$(printf '%s\n%s\n' 'Nothing was built here: x' 'Nothing was built here: the agent could not run commands in this session')" | cut -f1)"
eq "a release that says the folder was not writable is a fault of the start (#5490)" "yes yes no" "$(empty_round_fault 'could not create the worktree: permission denied') $(empty_round_fault 'the folder was not writable by this account') $(empty_round_fault 'bundle ended')"
eq "a start that failed on an unwritable folder is no round of the issue's (#5490)" "42" "$(plan_case "$er_row" '' 'Nothing was built here: could not create the worktree, permission denied' | cut -f1)"
# A release saying the agent could not make its working folder (#5745): the release says to start again, and an issue
# already held by such a note is proposed again.
ew_dir=$(mktemp -d); mkdir -p "$ew_dir/bin"
cat > "$ew_dir/bin/gh" <<'EWGH'
#!/bin/sh
case "$*" in
  *"issues/42 --jq"*) printf 'open\tstate:in-progress\n' ;;
  *"-X POST"*|*"-X PATCH"*|*"-X PUT"*) printf '7\n' ;;
esac
exit 0
EWGH
chmod +x "$ew_dir/bin/gh"
ew_out=$(cd "$ew_dir" && PATH="$ew_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" 42 release 9-9 'worktree folder not writable' 2>/dev/null)
eq "a release for a working folder that is not writable says to start again (#5745)" "start-again 42" "$(printf '%s\n' "$ew_out" | grep -x 'start-again 42')"
eq "and so do the other ways of saying it" "yes yes yes" "$(empty_round_fault 'worktree folder not writable') $(empty_round_fault 'the agent could not make its working folder') $(empty_round_fault 'cannot write to the worktree directory')"
eq "an issue already held by that note is proposed again (#5745)" "42" "$(plan_case "$er_row" '' 'Nothing was built here: worktree folder not writable' | cut -f1)"
mv "$ew_dir" "$ew_dir.done" 2>/dev/null || true

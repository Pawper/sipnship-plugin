section 'an ask with choices recommends one'
. "$root/templates/scripts/ci/ask-lib.sh"; . "$root/templates/scripts/ci/held-ask-lib.sh"
. "$root/hooks/scripts/ask-hook-lib.sh"
# The shared cases: the dashboard's reader is tested against the same list.
ak_fx="$fx/ask"
ak_cases=$(grep -v '^#' "$ak_fx/verdicts.txt" | tr -d '\r')
eq "the shared list has its cases" "18" "$(printf '%s\n' "$ak_cases" | grep -c .)"
printf '%s\n' "$ak_cases" | while read -r ak_name ak_want; do
  [ -n "$ak_name" ] || continue
  eq "the shared case $ak_name reads $ak_want" "$ak_want" "$(ask_verdict < "$ak_fx/$ak_name.md")"
done
eq "the newest comment that asks decides; a later reply that asks nothing does not" "unrecommended" \
  "$(printf 'Thinking it over.\n%s\n' "$ASK_NEXT" | cat - "$ak_fx/two-unrecommended.md" | ask_verdict)"
eq "an older comment is read only when the newer ones ask nothing" "one" \
  "$({ cat "$ak_fx/one-recommended.md"; printf '%s\n' "$ASK_NEXT"; cat "$ak_fx/two-unrecommended.md"; } | ask_verdict)"
eq "no comments: no ask" "none" "$(printf '' | ask_verdict)"
eq "a verdict that keeps the rule has nothing to fix" "" "$(ask_fix one)$(ask_fix instructions)"
eq "no ask at all says to leave one first, in plain words, then set the state" "yes" "$(ask_fix none | grep -q '^no ask or Instructions comment was left on it in the last ten minutes, so the builder would find nothing to answer. First leave one comment: what happened' && echo yes)"
eq "a question with no choices says how to turn it into choices, one recommended" "yes" "$(ask_fix question | grep -q 'question with no choices. Turn it into choices: .*your best guess first, ending "Recommended."' && echo yes)"
eq "none recommended says what to write" "yes" "$(ask_fix unrecommended | grep -q 'End the one you would pick with "Recommended."' && echo yes)"
eq "two recommended says to keep one" "yes" "$(ask_fix several | grep -q 'more than one says "Recommended"' && echo yes)"
eq "Instructions is read only as the comment's first word" "none" "$(printf 'The change is held.\n\nInstructions: Set up the hub\n\n1. Add the secret.\n' | ask_verdict)"
eq "Instructions needs no fix" "" "$(ask_fix instructions)"
eq "an action and a deferral says to write Instructions" "yes" "$(ask_fix actiondefer | grep -q 'Write it as Instructions instead' && echo yes)"
eq "a choice that is only to read it, or to decide later, is fixed by naming what to read and offering outcomes" "putoff putoff one" "$(ask_verdict < "$ak_fx/read-first.md") $(ask_verdict < "$ak_fx/decide-later.md") $(ask_verdict < "$ak_fx/read-then-land.md")"
eq "a put-off says reading is never a choice and what to write" "yes" "$(ask_fix putoff | grep -q 'Reading is never a choice' && ask_fix putoff | grep -q 'Ask for changes' && echo yes)"
eq "an ask of try again or set it aside is a loose end, and says the drive splits the issue" "looseend yes" "$(ask_verdict < "$ak_fx/try-again-or-aside.md") $(ask_fix looseend | grep -q "split by the drive" && echo yes)"
eq "the skill says a question reaches the builder only when its answers differ, and a loose end is never an ask" "1 1 1" "$(grep -c 'only when its answers lead to different products' "$root/skills/project-drive/SKILL.md") $(grep -c 'What the app can read, it shows and never asks' "$root/skills/project-drive/SKILL.md") $(grep -c "An agent's loose end is never an ask" "$root/skills/project-drive/SKILL.md")"
eq "an ask that only checks a fix works is a confirmation, and says no fix is confirmed with the builder" "confirmation yes" "$(ask_verdict < "$ak_fx/confirm-fix.md") $(ask_fix confirmation | grep -q "Never ask the builder to confirm a fix" && echo yes)"
eq "a real decision with Done in it is not a confirmation" "one" "$(printf 'Which bed first?

1. Done with the herbs, move on to the roses: Recommended, the herbs are planted.
2. Stay on the herbs.
' | ask_verdict)"
eq "Read it and let it land is reading offered as a choice, so a put-off" "putoff" "$(printf 'Should it land?\n\n1. Read it and let it land. Recommended. It waits only for your read.\n2. Tell your agent what to change first. Nothing lands.\n' | ask_verdict)"
eq "a choice that starts with another word is not reading" "one" "$(printf 'Should the beds be watered?\n\n1. Ready the hose: it runs at six. Recommended, so the beds stay damp.\n2. Wait: nothing runs.\n' | ask_verdict)"
# The words of an ask in the shape, held to what a builder who is not technical can answer (Maya's rooftop-garden app).
ap_fx="$fx/ask-plain"
ap_cases=$(grep -v '^#' "$ap_fx/checks.txt" | tr -d '\r')
eq "the plain-words list has its cases" "20" "$(printf '%s\n' "$ap_cases" | grep -c .)"
printf '%s\n' "$ap_cases" | while read -r ap_name ap_want; do
  [ -n "$ap_name" ] || continue
  eq "the plain-words case $ap_name reads $ap_want" "$ap_want" "$(ask_check < "$ap_fx/$ap_name.md")"
done
eq "a list longer than the card keeps says the limit, and the drive's skill names it" "yes yes" "$(ask_fix toomany | grep -q 'more than eight steps, and the card shows eight' && echo yes) $(grep -q 'eight at most: the card keeps no more' "$root/skills/project-drive/SKILL.md" && echo yes)"
eq "ask_verdict reads only the shape: the bad ask is still one" "one" "$(ask_verdict < "$ap_fx/bad-technical.md")"
eq "each plain-words fault says how to fix it, with an example" "yes yes yes" "$(ask_fix longname | grep -q 'Start every choice with a name of a few words' && echo yes) $(ask_fix pointer | grep -q 'Give it as their benefit' && echo yes) $(ask_fix jargon | grep -q 'Say it as a decision about their project' && echo yes)"
eq "the skill carries the bad ask and its rewrite, and both read as the check says" "2 longname one" "$(grep -c -e 'Should the watering job close both gaps at once?' -e 'Should every change to the watering schedule be tested before it is added?' "$root/skills/project-drive/SKILL.md") $(ask_check < "$ap_fx/bad-technical.md") $(ask_check < "$ap_fx/rewritten.md")"
eq "the hook refuses a put-off the same way as a missing recommendation" "yes" "$([ -n "$(ask_fix putoff)" ] && echo yes)"
# One ask is about one issue (Maya's rooftop-garden app): never two issues' work in a question, never the same question on two issues.
as_ask=$(printf 'The rain sensor is built.\n\nIs the rain sensor finished?\n\n1. Yes, finished: nothing more is built. Recommended, so you can move on.\n2. Keep it open: say what is missing.\n')
eq "ask_question reads the line before the first choice" "Is the rain sensor finished?" "$(printf '%s\n' "$as_ask" | ask_question)"
eq "ask_question reads the newest comment that has choices" "Is the rain sensor finished?" "$({ printf 'Thinking it over.\n%s\n' "$ASK_NEXT"; printf '%s\n' "$as_ask"; } | ask_question)"
as_home=$(mktemp -d "${TMPDIR:-/tmp}/asks-seen.XXXXXX")
as_run() { SIPNSHIP_HOME="$as_home" ask_scope "$1" "$2"; }
eq "a question naming another issue is refused as two pieces of work" "other" "$(as_run 5 'Is the rain sensor (#6) finished?')"
eq "a question naming its own issue is fine" "one" "$(as_run 5 'Is the rain sensor (#5) finished?')"
eq "the first posting of a question is its own" "one" "$(as_run 7 'Is the Mote notice and pinning work done?')"
eq "the same question on the same issue again is fine" "one" "$(as_run 7 'Is the Mote notice and pinning work done?')"
eq "the same question on a second issue is refused" "twice" "$(as_run 8 'Is the Mote notice and pinning work done?')"
eq "a different question on that issue is fine" "one" "$(as_run 8 'Does the pinning read well on a phone?')"
eq "each of the two says how to fix it, for this issue alone" "yes yes" "$(ask_fix other | grep -q 'say only what to look at for this one' && echo yes) $(ask_fix twice | grep -q 'Each issue gets its own ask' && echo yes)"
# The same words, written once, posted as the ask on two issues: caught by comparing signatures, not by reading them again (#1752).
sg_a="$(printf "Is the Mote's notice and pinning work done?\n\n1. Done, close both: nothing more is built for it. Recommended.\n2. Keep it open: say what is missing.\n" | ask_signature)"
sg_b="$(printf "Is the Mote's notice and pinning work done?\n\n1. Done, close both: nothing more is built for it. Recommended.\n2. Keep it open: say what is missing.\n" | ask_signature)"
eq "the same ask, written twice, signs the same" "yes" "$([ "$sg_a" = "$sg_b" ] && [ -n "$sg_a" ] && echo yes)"
eq "a differently worded ask signs apart" "no" "$([ "$sg_a" = "$(ask_signature < "$ap_fx/one-issue-own-question.md")" ] && echo yes || echo no)"
eq "Instructions, a bare question or nothing has no signature to compare" "none none none" "$(printf 'Instructions: Set up the hub\n\n1. Add the secret.\n' | ask_signature) $(printf 'Should the beds be watered?\n' | ask_signature) $(printf '' | ask_signature)"
eq "the signature leaves ask_check and ask_verdict reading what they always did" "one one" "$(ask_check < "$ap_fx/one-issue-own-question.md") $(ask_verdict < "$ap_fx/one-issue-own-question.md")"

# Which command sets an issue to waiting on the owner.
eq "gh issue edit adding the label" "207" "$(waiting_on_owner_issue 'gh issue edit 207 --add-label state:waiting-on-owner --remove-label state:in-progress')"
eq "the label with a space, quoted" "207" "$(waiting_on_owner_issue 'gh issue edit 207 --add-label "state: waiting-on-owner"')"
eq "the label in a list, the number after it" "207" "$(waiting_on_owner_issue 'gh issue edit --add-label bug,state:waiting-on-owner 207')"
eq "removing the label is not setting it" "" "$(waiting_on_owner_issue 'gh issue edit 207 --remove-label state:waiting-on-owner --add-label state:ready')"
eq "the REST labels call" "207" "$(waiting_on_owner_issue 'gh api repos/{owner}/{repo}/issues/207/labels -f "labels[]=state:waiting-on-owner"')"
# A hold put on a pull request is read the same way (#4287), in shell and in the node hook.
eq "a hold put on with gh pr edit" "312" "$(holding_pull 'gh pr edit 312 --add-label queue:hold')"
eq "a hold put on with the REST labels call" "312" "$(holding_pull 'gh api repos/{owner}/{repo}/issues/312/labels -f "labels[]=queue:hold"')"
eq "taking the hold off is not putting it on" "" "$(holding_pull 'gh pr edit 312 --remove-label queue:hold')"
eq "another label is not a hold" "" "$(holding_pull 'gh pr edit 312 --add-label ci:full')"
eq "the node hook names the same pull request" "312 312 none" "$(node -e "const R=require(process.argv[1]);console.log(R.holdingPull('gh pr edit 312 --add-label queue:hold')+' '+R.holdingPull('gh api repos/{owner}/{repo}/issues/312/labels -f labels[]=queue:hold')+' '+(R.holdingPull('gh pr edit 312 --remove-label queue:hold')||'none'))" "$root/hooks/node/reasons.js")"
eq "an ask of two questions with no recommendation on a hold says what to write" "yes" "$(printf 'Two things.\n\n**Should the bed list stay?**\n\n1. Keep it: nothing changes.\n2. Drop it: smaller page.\n' | ask_verdict | grep -q unrecommended && ask_fix unrecommended | grep -q 'End the one you would pick' && echo yes)"
eq "the REST call deleting it" "" "$(waiting_on_owner_issue 'gh api -X DELETE repos/maya/rooftop-garden/issues/207/labels/state:waiting-on-owner')"
eq "the project's state script" "207" "$(waiting_on_owner_issue 'sh scripts/state.sh 3 maya 207 "Waiting on owner"')"
eq "the state script with another state" "" "$(waiting_on_owner_issue 'sh scripts/state.sh 3 maya 207 "In progress"')"
eq "a later command in a chain" "207" "$(waiting_on_owner_issue 'gh issue comment 207 --body-file .scratch/ask.md && gh issue edit 207 --add-label state:waiting-on-owner')"
eq "filing an issue is the other rule's" "" "$(waiting_on_owner_issue 'gh issue create -t x -l state:waiting-on-owner')"

# The hook, with GitHub answering from a file.
ak_dir=$(mktemp -d)
mkdir -p "$ak_dir/bin" "$ak_dir/proj/.claude"
git -C "$ak_dir/proj" init -q
cat > "$ak_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *"issues?state=open"*) printf '207\n' ;;
  */events*) printf '2026-11-05T05:00:00Z\n' ;;
  */comments*) [ -f "$AK_COMMENTS" ] && cat "$AK_COMMENTS" || exit 1 ;;
esac
GH
chmod +x "$ak_dir/bin/gh"
ak_hook() { printf '{"command":"%s","description":"x"}' "$2" | (cd "$ak_dir/proj" && AK_COMMENTS=$1 PATH="$ak_dir/bin:$PATH" CLAUDE_PROJECT_DIR="$ak_dir/proj" HOOK_LOG=0 sh "$root/hooks/scripts/require-state-label.sh" 2>"$ak_dir/err" >/dev/null; echo $?); }
ak_set='gh issue edit 207 --add-label state:waiting-on-owner'
eq "the reproduction: two choices, none recommended, is refused" "2" "$(ak_hook "$ak_fx/two-unrecommended.md" "$ak_set")"
eq "the refusal says what to fix" "yes" "$(grep -q '^Blocked setting #207 to waiting on the owner, because its ask gives choices and none is recommended. End the one you would pick' "$ak_dir/err" && echo yes)"
eq "two recommended is refused" "2" "$(ak_hook "$ak_fx/two-recommended.md" "$ak_set")"
eq "one recommended goes through" "0" "$(ak_hook "$ak_fx/one-recommended.md" "$ak_set")"
eq "a recommended fifth goes through" "0" "$(ak_hook "$ak_fx/fifth-recommended.md" "$ak_set")"
eq "a question alone is refused" "2" "$(ak_hook "$ak_fx/question-only.md" "$ak_set")"
eq "the refusal shows how to turn it into choices" "yes" "$(grep -q '^Blocked setting #207 to waiting on the owner, because its ask is a question with no choices. Turn it into choices' "$ak_dir/err" && grep -q 'How to write an ask' "$ak_dir/err" && echo yes)"
eq "no ask in the last ten minutes is refused: the builder would have nothing to answer" "2" "$(ak_hook "$ak_fx/no-question.md" "$ak_set")"
eq "the refusal says to leave the ask first, then set the state" "yes" "$(grep -q '^Blocked setting #207 to waiting on the owner, because no ask or Instructions comment was left on it in the last ten minutes' "$ak_dir/err" && grep -q 'Then set the state again' "$ak_dir/err" && echo yes)"
eq "no comments at all is refused the same way, in all three forms" "2 2 2" "$(: > "$ak_dir/empty.md"; ak_hook "$ak_dir/empty.md" "$ak_set") $(ak_hook "$ak_dir/empty.md" 'gh api repos/{owner}/{repo}/issues/207/labels -f labels[]=state:waiting-on-owner') $(ak_hook "$ak_dir/empty.md" 'sh scripts/state.sh 3 maya 207 \"Waiting on owner\"')"
eq "an Instructions comment goes through" "0" "$(ak_hook "$ak_fx/instructions.md" "$ak_set")"
eq "an ask whose choice is cut off on the card is refused" "2" "$(ak_hook "$fx/ask-plain/bad-technical.md" "$ak_set")"
eq "the plain rewrite goes through" "0" "$(ak_hook "$fx/ask-plain/rewritten.md" "$ak_set")"
eq "an Instructions comment that tells the builder to type a command is refused at the hook" "2 2 0" "$(ak_hook "$fx/ask-plain/instructions-terminal.md" "$ak_set") $(ak_hook "$fx/ask-plain/choice-command.md" "$ak_set") $(ak_hook "$fx/ask-plain/instructions-page-only.md" "$ak_set")"
eq "GitHub not answering never refuses" "0" "$(ak_hook "$ak_dir/missing.md" "$ak_set")"
eq "the state script form is refused too" "2" "$(ak_hook "$ak_fx/two-unrecommended.md" 'sh scripts/state.sh 3 maya 207 \"Waiting on owner\"')"
# The hold itself (#5897): a well-formed ask or none at all lets it on, in the shell hook and in Node.
ak_hold='gh pr edit 312 --add-label queue:hold'
ak_node() { printf '{"tool_input":{"command":"%s","description":"x"}}' "$2" | (cd "$ak_dir/proj" && AK_COMMENTS=$1 PATH="$ak_dir/bin:$PATH" CLAUDE_PROJECT_DIR="$ak_dir/proj" HOOK_LOG=0 node "$root/hooks/node/run.js" pre-bash >/dev/null 2>&1; echo $?); }
eq "a hold with a well-formed ask on the change goes on" "0 0" "$(ak_hook "$ak_fx/one-recommended.md" "$ak_hold") $(ak_node "$ak_fx/one-recommended.md" "$ak_hold")"
eq "a hold with no ask on the change goes on" "0 0 0 0" "$(ak_hook "$ak_dir/empty.md" "$ak_hold") $(ak_node "$ak_dir/empty.md" "$ak_hold") $(ak_hook "$ak_fx/no-question.md" "$ak_hold") $(ak_node "$ak_fx/no-question.md" "$ak_hold")"
eq "a hold with an ask the app cannot read is still refused" "2 2" "$(ak_hook "$ak_fx/two-unrecommended.md" "$ak_hold") $(ak_node "$ak_fx/two-unrecommended.md" "$ak_hold")"
printf 'ask-recommends-one 2026-11-05\n' > "$ak_dir/proj/.claude/rules-off.txt"
eq "with the rule off it goes through" "0" "$(ak_hook "$ak_fx/two-unrecommended.md" "$ak_set")"
mv "$ak_dir/proj/.claude/rules-off.txt" "$ak_dir/proj/.claude/rules-off.aside"
eq "a filing without a State is still refused" "2" "$(ak_hook "$ak_fx/one-recommended.md" 'gh issue create --title x --body y')"

# The nightly audit, for an agent without hooks.
eq "the audit names the issue and what to fix" "#207: its ask gives choices and none is recommended. End the one you would pick with \"Recommended.\" and a short reason why, in the same comment." \
  "$(AK_COMMENTS="$ak_fx/two-unrecommended.md" PATH="$ak_dir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/ask-audit.sh")"
# A question added to the status note is read by its own entry's time, not the note's (Maya's rooftop-garden app).
# The note is written at 3:38 AM, the State is set at 05:00Z (the stub's events), the question is added five minutes after.
nt_q=$(printf 'Should the herb beds be watered at six?\n\n1. Water at six: the hose runs before the sun is up. Recommended, so the beds stay damp.\n2. Wait: nothing runs.\n')
nt_note() { # EDITED NEWEST_STAMP NEWEST_TEXT [OLDER_STAMP OLDER_TEXT]
  printf -- '--- comment 2026-11-04T19:38:00Z %s ---\n<!-- sipnship-status -->\n<!-- sipnship-entry %s -->\n%s\n' "$1" "$2" "$3"
  [ -z "${4:-}" ] || printf '\n<!-- sipnship-earlier -->\n<details><summary>Earlier notes</summary>\n\n<!-- sipnship-entry %s -->\n**%s**\n\n%s\n\n<!-- sipnship-earlier -->\n</details>\n<!-- sipnship-earlier-end -->\n' "$4" "$4" "$5"
}
nt_audit() { printf '%s\n' "$1" > "$ak_dir/note.md"; AK_COMMENTS="$ak_dir/note.md" PATH="$ak_dir/bin:$PATH" GH_REPO= sh "$root/templates/scripts/ci/ask-audit.sh" --verdicts 207 | cut -f2; }
eq "a question added to a note written long before the wait is in force" "one" \
  "$(nt_audit "$(nt_note 2026-11-05T05:05:00Z 'Nov 4, 9:05 PM' "$nt_q" 'Nov 4, 11:38 AM' 'Work started on the beds.')")"
eq "it stays in force when a later note is put on top of it" "one" \
  "$(nt_audit "$(nt_note 2026-11-05T07:00:00Z 'Nov 4, 11:00 PM' 'The change is waiting its turn.' 'Nov 4, 9:05 PM' "$nt_q")")"
eq "a question from hours before the wait is not, though the note was edited after it" "none" \
  "$(nt_audit "$(nt_note 2026-11-05T05:05:00Z 'Nov 4, 9:05 PM' 'The change is waiting its turn.' 'Nov 4, 11:38 AM' "$nt_q")")"
eq "a stamp from before New Year is read as the year before" "one none" \
  "$(printf '%s\n' "$(nt_note 2027-01-01T09:00:00Z 'Jan 1, 1:00 AM' 'Waiting its turn.' 'Dec 31, 11:00 PM' "$nt_q")" | ask_newest_first 2027-01-01T07:00:00Z 600 | ask_verdict) $(printf '%s\n' "$(nt_note 2027-01-01T09:00:00Z 'Jan 1, 1:00 AM' 'Waiting its turn.' 'Dec 31, 11:00 PM' "$nt_q")" | ask_newest_first 2027-01-01T08:00:00Z 600 | ask_verdict)"
eq "Instructions in an earlier entry are still read as Instructions" "instructions" \
  "$(nt_note 2026-11-05T07:00:00Z 'Nov 4, 11:00 PM' 'Waiting its turn.' 'Nov 4, 9:05 PM' "$(printf 'Instructions: Set up the hub\n\n1. Add the secret.')" | ask_newest_first | ask_verdict)"
nt_later=$(printf -- '--- comment 2026-11-05T04:00:00Z 2026-11-05T04:00:00Z ---\nWhich bed first?\n\n1. Herbs.\n2. Roses.\n')
eq "a question newer in the note wins over an older one in a comment written after the note" "one" \
  "$({ nt_note 2026-11-05T05:05:00Z 'Nov 4, 9:05 PM' "$nt_q"; printf '%s\n' "$nt_later"; } | ask_newest_first | ask_verdict)"
eq "a mark is timed by its own entry" "$(date -u -d 2026-11-05T05:05:00Z +%s)" \
  "$(nt_note 2026-11-05T07:00:00Z 'Nov 4, 11:00 PM' 'Waiting its turn.' 'Nov 4, 9:05 PM' '<!-- sipnship-held-ask #312 -->' | ask_marked_at '<!-- sipnship-held-ask #312 -->')"
printf '%s\n' "$(nt_note "$(date -u +%Y-%m-%dT%H:%M:%SZ)" 'Nov 4, 9:05 PM' "$nt_q")" > "$ak_dir/note.md"
eq "the hook lets the State be set on a question just added to the note, in shell and in Node" "0 0" "$(ak_hook "$ak_dir/note.md" "$ak_set") $(ak_node "$ak_dir/note.md" "$ak_set")"
eq "the audit names a question with no choices too" "1" \
  "$(AK_COMMENTS="$ak_fx/question-only.md" PATH="$ak_dir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/ask-audit.sh" | grep -c '^#207: its ask is a question with no choices')"
eq "the audit is quiet when the ask recommends one" "" \
  "$(AK_COMMENTS="$ak_fx/one-recommended.md" PATH="$ak_dir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/ask-audit.sh")"
eq "the audit names an issue waiting with no ask on it" "1" \
  "$(AK_COMMENTS="$ak_fx/no-question.md" PATH="$ak_dir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/ask-audit.sh" | grep -c '^#207: no ask or Instructions comment was left on it')"
eq "and an ask a builder could not answer as written" "1" \
  "$(AK_COMMENTS="$fx/ask-plain/bad-technical.md" PATH="$ak_dir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/ask-audit.sh" | grep -c '^#207: a choice has no short name')"
eq "with issue numbers it reads only those, with its words, and needs no repository named" "207	none" \
  "$(AK_COMMENTS="$ak_fx/no-question.md" PATH="$ak_dir/bin:$PATH" GH_REPO= sh "$root/templates/scripts/ci/ask-audit.sh" --verdicts 207)"
eq "with more issues than are read at once, each still gets its own one line" "201:none 202:none 203:none 204:none 205:none 206:none 207:none 208:none 209:none " \
  "$(AK_COMMENTS="$ak_fx/no-question.md" PATH="$ak_dir/bin:$PATH" GH_REPO= sh "$root/templates/scripts/ci/ask-audit.sh" --verdicts 201 202 203 204 205 206 207 208 209 | sort | tr '\t\n' ': ')"
# The drive's plan: waiting on the builder with no question is the drive's to set right.
. "$root/scripts/drive/ask-gate-lib.sh"
ak_facts=$(printf 'issue\t207\tFrost alerts\tstate:waiting-on-owner\tx\tb\nissue\t208\tSeed list\tstate:ready\tx\tb\n')
eq "the plan names an issue waiting with no question as its own goal" "unasked 207	Frost alerts (waits on you, but no question is on it for you)" \
  "$(AK_COMMENTS="$ak_fx/no-question.md" PATH="$ak_dir/bin:$PATH" unasked_goals "$ak_facts" "$root/templates/scripts/ci/ask-audit.sh")"
eq "and none when its ask is in force" "" \
  "$(AK_COMMENTS="$ak_fx/one-recommended.md" PATH="$ak_dir/bin:$PATH" unasked_goals "$ak_facts" "$root/templates/scripts/ci/ask-audit.sh")"
# #3876: a verdict is kept with the issue's last update, so an issue nobody touched since is not read again; a touched one is.
ak_cache=$(mktemp)
ak_first=$(AK_COMMENTS="$ak_fx/no-question.md" PATH="$ak_dir/bin:$PATH" ASK_VERDICTS_FILE="$ak_cache" unasked_goals "$ak_facts" "$root/templates/scripts/ci/ask-audit.sh")
ak_kept=$(AK_COMMENTS="$ak_fx/one-recommended.md" PATH="$ak_dir/bin:$PATH" ASK_VERDICTS_FILE="$ak_cache" unasked_goals "$ak_facts" "$root/templates/scripts/ci/ask-audit.sh")
ak_moved=$(AK_COMMENTS="$ak_fx/one-recommended.md" PATH="$ak_dir/bin:$PATH" ASK_VERDICTS_FILE="$ak_cache" unasked_goals "$(printf '%s\n' "$ak_facts" | sed 's/\tx\t/\ty\t/')" "$root/templates/scripts/ci/ask-audit.sh")
eq "kept while the issue is unchanged, read again once it changes" "1|1|" "$(printf '%s' "$ak_first" | grep -c '^unasked 207')|$(printf '%s' "$ak_kept" | grep -c '^unasked 207')|$ak_moved"
ak_cold=$(AK_COMMENTS="$ak_fx/no-question.md" PATH="$ak_dir/bin:$PATH" ASK_VERDICTS_FILE="$ak_cache" unasked_goals "$ak_facts" "$root/templates/scripts/ci/ask-audit.sh"; sed -i 's/\t[0-9]*$/\t1/' "$ak_cache")
eq "a verdict kept longer than half an hour is read again" "" "$(AK_COMMENTS="$ak_fx/one-recommended.md" PATH="$ak_dir/bin:$PATH" ASK_VERDICTS_FILE="$ak_cache" unasked_goals "$ak_facts" "$root/templates/scripts/ci/ask-audit.sh")"
printf '# another audit\n207\tx\tnone\n' > "$ak_cache"
eq "a verdict kept by another version of the audit is read again" "" "$(AK_COMMENTS="$ak_fx/one-recommended.md" PATH="$ak_dir/bin:$PATH" ASK_VERDICTS_FILE="$ak_cache" unasked_goals "$ak_facts" "$root/templates/scripts/ci/ask-audit.sh")"
eq "plan.sh adds those goals, and the skill says what to do with one" "1 1" "$(grep -c 'unasked_goals "\$facts"' "$root/scripts/drive/plan.sh") $(grep -c '^- \*\*`unasked N`.\*\*' "$root/skills/project-drive/SKILL.md")"
eq "the audit workflow runs it and adds its lines" "1 1" "$(grep -c 'asks=\$(sh scripts/ci/ask-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c 'if \[ -n "\$asks" \]' "$root/templates/scripts/ci/nightly-audit.sh")"

# The nightly audit names an issue In progress with nothing on it (Maya's rooftop-garden app).
ip_dir=$(mktemp -d)
mkdir -p "$ip_dir/bin"
cat > "$ip_dir/bin/gh" <<'GH'
#!/bin/sh
case "$2" in
  *labels=state:in-progress*) printf '41\tFrost alerts for the rooftop beds\t1000\n42\tWatering schedule\t1000\n43\tSoil sensors\t9000\n' ;;
  *pulls\?*) printf 'Part of #42. Adds the schedule screen.\n' ;;
esac
GH
chmod +x "$ip_dir/bin/gh"
ip_run() { NOW=$1 PATH="$ip_dir/bin:$PATH" GH_REPO=maya/rooftop-garden sh "$root/templates/scripts/ci/in-progress-audit.sh"; }
eq "the audit names an issue In progress for hours with no pull request, and not one a pull request names or a recent one" "#41: Frost alerts for the rooftop beds, quiet for 3 hours." "$(ip_run 11800)"
eq "the audit is quiet before the two hours are up" "" "$(ip_run 5000)"
eq "the audit workflow runs it and adds its lines" "1 1" "$(grep -c 'idle=\$(sh scripts/ci/in-progress-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c 'if \[ -n "\$idle" \]' "$root/templates/scripts/ci/nightly-audit.sh")"
eq "the plugin owns the script" "1" "$(grep -c '^scripts/ci/in-progress-audit.sh$' "$root/templates/OWNED.txt")"
eq "the plugin owns both scripts" "2" "$(grep -cE '^scripts/ci/ask-(lib|audit)\.sh$' "$root/templates/OWNED.txt")"


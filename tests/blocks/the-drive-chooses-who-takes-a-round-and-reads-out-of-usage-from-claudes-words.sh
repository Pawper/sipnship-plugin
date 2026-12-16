# Who takes a round (console/workflow-rules.js turnFor, console/usage-words.js): the first choice, or the second with
# its reason when Claude is out of usage or the computer is busy; a project that saved nothing gets none; a computer
# whose busyness cannot be read starts no Hermes agent. Out of usage is read only from a failed run, from Claude Code's
# own words, with the reset time kept when it can be read. No model runs and nothing calls these yet.
section 'the drive chooses who takes a round and reads out of usage from Claude'"'"'s words'
eq "the first or second choice is picked with its reason from the saved workflow alone; out of usage is read only from a failed run line, never from prose, an ordinary 429 or a sign-out, and its reset is kept only when it can be read and is within eight days" \
  "weekly=ok weekly-dated=ok monthly=ok monthly-dated=ok credits=ok ran-out=ok session=ok too-far=ok bad-zone=ok next-day=ok not-failed=ok too-many=ok overloaded=ok only-prose=ok quoted-mid-line=ok empty=ok signed-out-is-not=ok busy=ok free=ok unreadable=ok nothing-saved=ok unknown-kind=ok table-rows=ok table=ok table-never-returns-a-choice-that-cannot-work=ok claude-keeps-it-on-a-busy-computer=ok both-cannot-says-both=ok claude-takes-it-when-unread=ok reset-sooner-than-an-hour=ok" \
  "$(node "$(command -v cygpath >/dev/null 2>&1 && cygpath -m "$root/tests/hermes-choice-cases.js" || printf '%s' "$root/tests/hermes-choice-cases.js")" 2>&1 | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"

section 'a hook that runs out of time is named, bounded and logged'
. "$root/hooks/scripts/session-brief-hooks.sh"
ht_now=$(date +%s)
ht_at() { date -u -d "@$(( ht_now - $1 ))" +%Y-%m-%dT%H:%M:%SZ; }
ht_log=$(printf 'start\t%s\tblock-delete\t10\t11\nend\t%s\tblock-delete\t10\t120\t11\nstart\t%s\trequire-gh-budget\t10\t12\nend\t%s\trequire-gh-budget\t10\t6200\t12\nstart\t%s\trequire-state-label\t10\t13\n' "$(ht_at 3000)" "$(ht_at 3000)" "$(ht_at 2000)" "$(ht_at 2000)" "$(ht_at 1000)")
ht_say=$(slow_hooks_line "$ht_log" "$ht_now")
eq "a hook past half its limit is named with its slowest time and its limit" "yes" "$(printf '%s' "$ht_say" | grep -q 'require-gh-budget (6.2 s of 10)' && echo yes)"
eq "a hook that started and never ended is named as timed out" "yes" "$(printf '%s' "$ht_say" | grep -q 'require-state-label (timed out)' && echo yes)"
eq "a quick hook is not named" "no" "$(printf '%s' "$ht_say" | grep -q 'block-delete' && echo yes || echo no)"
eq "a day with only quick hooks says nothing" "" "$(slow_hooks_line "$(printf 'start\t%s\tblock-delete\t10\t11\nend\t%s\tblock-delete\t10\t90\t11\n' "$(ht_at 60)" "$(ht_at 60)")" "$ht_now")"
eq "a slow hook from two days ago says nothing" "" "$(slow_hooks_line "$(printf 'start\t%s\tblock-delete\t10\t11\nend\t%s\tblock-delete\t10\t9000\t11\n' "$(ht_at 172800)" "$(ht_at 172800)")" "$ht_now")"
eq "an empty log says nothing" "" "$(slow_hooks_line '' "$ht_now")"
# The wrapper passes stdin and the exit status through, and logs a start and an end line.
ht_dir=$(mktemp -d)
mkdir -p "$ht_dir/hooks" "$ht_dir/proj/.git"
cp "$root/hooks/scripts/hook-timed.sh" "$root/hooks/scripts/hook-gate.sh" "$ht_dir/hooks/"
mark_set_up "$ht_dir/proj"
printf '#!/bin/sh\ncat\nexit 2\n' > "$ht_dir/hooks/fake.sh"
ht_out=$(printf 'garden' | CLAUDE_PROJECT_DIR="$ht_dir/proj" sh "$ht_dir/hooks/hook-timed.sh" 10 fake.sh); ht_rc=$?
eq "the wrapper hands its input to the hook and returns the hook's exit status" "garden 2" "$ht_out $ht_rc"
eq "the wrapper writes one start line and one end line with the milliseconds" "start end 1" "$(cut -f1 "$ht_dir/proj/.scratch/hooks/timing.log" | tr '\n' ' ' | sed 's/ $//') $(awk -F'\t' '$1 == "end" && $5 ~ /^[0-9]+$/' "$ht_dir/proj/.scratch/hooks/timing.log" | wc -l | tr -d ' ')"
HOOK_LOG=0 CLAUDE_PROJECT_DIR="$ht_dir/proj" sh "$ht_dir/hooks/hook-timed.sh" 10 fake.sh < /dev/null > /dev/null
eq "with the log turned off nothing more is written" "2" "$(wc -l < "$ht_dir/proj/.scratch/hooks/timing.log" | tr -d ' ')"
eq "every registered hook runs through the wrapper, with its limit" "0" "$(grep '"command": ' "$root/hooks/hooks.json" | grep -v 'hook-node.sh[^ ]* pre-bash' | grep -vc 'hook-timed.sh[^ ]* [0-9]')"
# A check marked --refuse-late that cannot finish refuses the call, with words, instead of letting it by.
if command -v timeout >/dev/null 2>&1; then
  printf '#!/bin/sh\nsleep 6\nexit 0\n' > "$ht_dir/hooks/slow.sh"
  ht_late=$(printf 'garden' | HOOK_LOG=0 CLAUDE_PROJECT_DIR="$ht_dir/proj" sh "$ht_dir/hooks/hook-timed.sh" 3 --refuse-late slow.sh 2>&1; echo "rc=$?")
  eq "a model check that runs out of time refuses the dispatch and says why" "yes rc=2" "$(printf '%s' "$ht_late" | grep -q 'could not finish in time' && echo yes) $(printf '%s' "$ht_late" | tail -n 1)"
  ht_fast=$(printf 'garden' | HOOK_LOG=0 CLAUDE_PROJECT_DIR="$ht_dir/proj" sh "$ht_dir/hooks/hook-timed.sh" 10 --refuse-late fake.sh 2>&1; echo "rc=$?")
  eq "a check marked refuse-late that finishes keeps its own answer" "gardenrc=2" "$(printf '%s' "$ht_fast" | tr '\n' ' ' | sed 's/ $//')"
fi
eq "the model check is registered to refuse when it cannot finish" "1" "$(grep -c -e '--refuse-late require-agent-model.sh' "$root/hooks/hooks.json")"
# Without Node the brief says once, in plain words, that the checks before a command are off.
hn_shdir=$(dirname "$(command -v sh)")
if ! PATH="$hn_shdir" command -v node >/dev/null 2>&1; then
  eq "with no Node the brief says the checks are off and the pull request still holds the rules" "yes" "$(PATH="$hn_shdir" sh -c '. "$1/hooks/scripts/session-brief-hooks.sh"; node_off_line' sh "$root" 2>/dev/null | grep -q 'checks before each command are off.*still hold' && echo yes)"
fi
eq "with Node present the brief says nothing about it" "" "$(sh -c '. "$1/hooks/scripts/session-brief-hooks.sh"; node_off_line' sh "$root" 2>/dev/null)"
if command -v timeout >/dev/null 2>&1; then
  ht_b=$(CLAUDE_PROJECT_DIR="$ht_dir/proj" sh -c '. "$1/hooks/scripts/lib.sh"; . "$1/hooks/scripts/bounded-lib.sh"; hook_bounded 1 sleep 5; echo $?' sh "$root" 2>/dev/null)
  eq "a network read past its own bound is stopped and says so in the log" "124 yes" "$ht_b $(grep -q '^bound' "$ht_dir/proj/.scratch/hooks/timing.log" && echo yes)"
fi
eq "the hooks that read the network bound each read (the ask check reads twice: an issue, and a held pull request) and load the bound" "2 1 1 1" "$(grep -c 'hook_bounded' "$root/hooks/scripts/ask-hook-lib.sh") $(grep -c 'hook_bounded "' "$root/hooks/scripts/lib.sh") $(grep -c 'bounded-lib.sh' "$root/hooks/scripts/require-gh-budget.sh") $(grep -c 'bounded-lib.sh' "$root/hooks/scripts/require-state-label.sh")"
eq "the brief reads the slow hooks' slot" "1" "$(grep -c 'slot s20 s_hooks' "$root/hooks/scripts/session-brief.sh")"


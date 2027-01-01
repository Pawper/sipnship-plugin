section 'hooks in node: the same verdicts and words'
# specs/027-hooks-in-node: every case is fed to the shell hook and to the Node program.
. "$root/tests/hooks-node-lib.sh"
eq "every fixture was fed to both versions, and both kinds of verdict are among them" "yes" "$([ "$hn_cases" -ge 200 ] && [ "$hn_refused" -ge 60 ] && [ "$hn_allowed" -ge 60 ] && echo yes || echo "cases $hn_cases, refused $hn_refused, allowed $hn_allowed")"
printf 'info  %s cases fed to both versions: %s refused, %s let through\n' "$hn_cases" "$hn_refused" "$hn_allowed"
# A tidy from a checkout with the older worktree script is refused; the newer one, and a run that moves nothing, go.
hn_tidy=$(hn_project tidy-verdicts)
hn_tidy_rc() { printf '{"cwd":"%s","tool_input":{"command":"cd %s && sh scripts/ci/merge-queue.sh --drain","description":"Land what is green"}}' "$hn_tidy" "$1" | HOOK_LOG=0 CLAUDE_PROJECT_DIR=$hn_tidy node "$root/hooks/node/run.js" pre-bash --only block-loose-ends >/dev/null 2>&1; printf '%s' "$?"; }
eq "a queue run from a checkout with the older tidy is refused, from the newer one let through" "2 0" "$(hn_tidy_rc old) $(hn_tidy_rc new)"
# The same records: the refusal log, the pending list and the timing record, as the shell wrote them.
hn_lg="$hn_base/logged"; mkdir -p "$hn_lg/.git"; mark_set_up "$hn_lg"
hn_rm='{"session_id":"maya-session","cwd":".","tool_input":{"command":"rm -rf beds","description":"Clear the beds"}}'
printf '%s' "$hn_rm" | CLAUDE_PROJECT_DIR=$hn_lg node "$root/hooks/node/run.js" pre-bash >/dev/null 2>&1
printf '%s' "$hn_rm" | CLAUDE_PROJECT_DIR=$hn_lg node "$root/hooks/node/run.js" pre-bash >/dev/null 2>&1
eq "a refusal is noted with the hook's name and the session, and the second settles the first as retried" "block-delete maya-session 2 1" "$(awk -F'\t' '{print $2, $3}' "$hn_lg/.scratch/hooks.log" | sort -u | tr -d '\n') $(wc -l < "$hn_lg/.scratch/hooks.log" | tr -d ' ') $(awk -F'\t' '$5 == "retried"' "$hn_lg/.scratch/hooks-resolved.log" | wc -l | tr -d ' ')"
eq "the pending list holds the one still open" "1" "$(wc -l < "$hn_lg/.scratch/hooks/pending" | tr -d ' ')"
# Inside an agent a session started, the refusal is logged under SESSION/AGENT, in Node and in shell (spec 013, "An agent's mark").
hn_ag="$hn_base/agentlog"; mkdir -p "$hn_ag/.git"
hn_rma='{"session_id":"maya-session","agent_id":"a7f3-b2","cwd":".","tool_input":{"command":"rm -rf beds","description":"Clear the beds"}}'
printf '%s' "$hn_rma" | CLAUDE_PROJECT_DIR=$hn_ag node "$root/hooks/node/run.js" pre-bash >/dev/null 2>&1
printf '%s' "$hn_rma" | CLAUDE_PROJECT_DIR=$hn_ag sh "$root/hooks/scripts/block-delete.sh" >/dev/null 2>&1
eq "an agent's refusal is logged under its own id, by Node and by shell" "maya-session/a7f3-b2 maya-session/a7f3-b2" "$(awk -F'\t' '{print $3}' "$hn_ag/.scratch/hooks.log" | tr '\n' ' ' | sed 's/ $//')"
eq "each of the nine checks leaves a start and an end line, with the same fields as the shell wrapper" "36 18 18 6" "$(wc -l < "$hn_lg/.scratch/hooks/timing.log" | tr -d ' ') $(grep -c '^start	' "$hn_lg/.scratch/hooks/timing.log") $(grep -c '^end	' "$hn_lg/.scratch/hooks/timing.log" | tr -d ' ') $(grep '^end	' "$hn_lg/.scratch/hooks/timing.log" | head -n 1 | awk -F'\t' '{print NF}')"
eq "HOOK_LOG=0 writes nothing" "" "$(hn_q="$hn_base/quiet"; mkdir -p "$hn_q/.git"; printf '%s' "$hn_rm" | HOOK_LOG=0 CLAUDE_PROJECT_DIR=$hn_q node "$root/hooks/node/run.js" pre-bash >/dev/null 2>&1; ls -A "$hn_q" | grep -v '^.git$')"
# A rule switched off lets its call through and notes it, as in shell.
printf 'never-delete 2026-11-17\n' > "$hn_lg/.claude-off"
eq "a switched-off rule lets the call through and notes it" "0 1" "$(printf '%s' "$hn_rm" | RULES_OFF_FILE="$hn_lg/.claude-off" CLAUDE_PROJECT_DIR=$hn_lg node "$root/hooks/node/run.js" pre-bash >/dev/null 2>&1; printf '%s' "$?") $(grep -c 'never-delete' "$hn_lg/.scratch/hooks-off.log")"
# No Node, or one below the floor: the checks are skipped, with no output and no error.
hn_nonode="$hn_base/nonode"; mkdir -p "$hn_nonode"
eq "with no Node on the path the wrapper says nothing and passes" "0|" "$(printf '%s' "$hn_rm" | PATH="$hn_nonode" /bin/sh "$root/hooks/scripts/hook-node.sh" pre-bash 2>&1; printf '%s|' "$?")"
hn_floor="$hn_base/floor"; mkdir -p "$hn_floor/hooks"; cp -r "$root/hooks/node" "$hn_floor/hooks/node"; printf '{"engines":{"node":">=999"}}\n' > "$hn_floor/package.json"
eq "a Node below the floor in package.json ends at once, quietly" "0|" "$(printf '%s' "$hn_rm" | HOOK_LOG=0 node "$hn_floor/hooks/node/run.js" pre-bash 2>&1; printf '%s|' "$?")"
eq "the floor is the one in the plugin's package.json, 18 today" "18" "$(node -e 'console.log(parseInt(require(process.argv[1]).engines.node.replace(/[^0-9]/g, ""), 10))' "$root/package.json")"
eq "the wrapper hands the program the event and its exit status" "2" "$(printf '%s' "$hn_rm" | HOOK_LOG=0 CLAUDE_PROJECT_DIR=$hn_lg sh "$root/hooks/scripts/hook-node.sh" pre-bash >/dev/null 2>&1; printf '%s' "$?")"


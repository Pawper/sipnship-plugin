section 'a change drops the parts with no chosen block, a miss is named and the replay reads past red runs'
# A pull request that touches this machinery runs its parts as their own choice (SUITE_BLOCKS, SUITE_DEALT_PART); the cases below set what they need.
unset TOUCHED_OWN TEST_TOUCHED_FILES SUITE_BLOCKS SUITE_DEALT_PART
# Spec 009, "A change runs only the blocks whose files it touched": what is built beside the choice itself. Every
# part of it stays off until classes.txt has the "!touched-blocks" line.
dp_tool="$root/tests/block-files.mjs"
dp_dir=$(mktemp -d)
# The matrix cases name a part with many blocks and ask for one second a job, so the measured times never decide them (#6299).
dp_yes() { if "$@"; then echo yes; else echo no; fi; }
eval "$(sed -n '/^switch_on()/p;/^block_tool()/,/^}/p;/^block_cmd()/,/^}/p;/^deal_jobs()/,/^}/p;/^deal_blocks()/,/^}/p;/^parts_with_blocks()/,/^}/p;/^blocks_miss()/,/^}/p' "$root/templates/scripts/ci/test-parts.sh")"
printf 'packages/service/src/handler.ts\n' > "$dp_dir/service.files"
dp_parts=$(printf 'queue-console\tcd plugin && sh tests/run.sh --fail-fast --part queue && sh tests/run.sh --fail-fast --part console\nconsole-only\tcd plugin && sh tests/run.sh --fail-fast --part console\nshell-3\tcd plugin && sh tests/run.sh --fail-fast --part shell-3\npackages\tnpx vitest run packages/service')
dp_names() { printf '%s\n' "$1" | cut -f1 | tr '\n' ' '; }
dp_off=$(rules=''; unset CI_FULL_RUN; TEST_TOUCHED_FILES="$dp_dir/service.files" BLOCK_FILES_TOOL="$dp_tool" parts_with_blocks "$dp_parts")
eq "switched off, every part stays in the matrix" "queue-console console-only shell-3 packages " "$(dp_names "$dp_off")"
dp_on=$(rules='!touched-blocks'; unset CI_FULL_RUN; TOUCHED_DEAL_TARGET=1 TEST_TOUCHED_FILES="$dp_dir/service.files" BLOCK_FILES_TOOL="$dp_tool" parts_with_blocks "$dp_parts")
eq "switched on, the part that only the queue console runs is dealt over the others, and a job that is not a plugin one stays" "queue-console shell-3 packages " "$(dp_names "$(printf '%s\n' "$dp_on" | grep -v '^console-only')")"
dp_full=$(rules='!touched-blocks'; CI_FULL_RUN=yes; TEST_TOUCHED_FILES="$dp_dir/service.files" BLOCK_FILES_TOOL="$dp_tool" parts_with_blocks "$dp_parts")
eq "main's full check never drops a part" "queue-console console-only shell-3 packages " "$(dp_names "$dp_full")"
dp_nofile=$(rules='!touched-blocks'; unset CI_FULL_RUN TEST_TOUCHED_FILES; BLOCK_FILES_TOOL="$dp_tool" parts_with_blocks "$dp_parts")
eq "with no list of touched files every part stays" "queue-console console-only shell-3 packages " "$(dp_names "$dp_nofile")"
printf 'plugin/tests/run.sh\n' > "$dp_dir/run.files"
dp_run=$(rules='!touched-blocks'; unset CI_FULL_RUN; TOUCHED_DEAL_TARGET=1 TEST_TOUCHED_FILES="$dp_dir/run.files" BLOCK_FILES_TOOL="$dp_tool" parts_with_blocks "$dp_parts")
eq "a change to the runner keeps every part" "queue-console console-only shell-3 packages " "$(dp_names "$dp_run")"
# Dealing over fewer jobs: the chosen blocks go to as few jobs as their measured seconds need.
# The blocks that always run are dealt too and grow with the suite, so "a few short blocks" asks with seconds to spare.
printf 'plugin/tests/blocks/json-field.sh\nplugin/tests/blocks/daemon-stop-reason.sh\n' > "$dp_dir/two.files"
printf '5 json_field\n5 daemon_stop_reason\n' > "$dp_dir/secs.txt"
dp_jobs="queue-console=queue,console;shell-2=shell-2;shell-3=shell-3;shell-5=shell-5;"
dp_deal=$(BLOCK_SECONDS="$dp_dir/secs.txt" node "$dp_tool" deal --file "$dp_dir/two.files" --jobs "$dp_jobs" --target 100000 2> /dev/null)
eq "a few short blocks go to one job, however many parts held them" "1" "$(printf '%s\n' "$dp_deal" | cut -f1 | sort -u | grep -c .)"
eq "and every chosen block is dealt" "yes" "$(dp_yes [ "$(printf '%s\n' "$dp_deal" | grep -c .)" -ge 1 ])"
dp_two=$(BLOCK_SECONDS="$dp_dir/secs.txt" node "$dp_tool" deal --file "$dp_dir/two.files" --jobs "$dp_jobs" --target 5 2> /dev/null | cut -f1 | sort -u | grep -c .)
eq "a short target asks for more jobs, never more than hold a chosen block" "yes" "$(dp_yes [ "$dp_two" -ge 1 ] && [ "$dp_two" -le 4 ])"
dp_a=$(BLOCK_SECONDS="$dp_dir/secs.txt" node "$dp_tool" deal --file "$dp_dir/two.files" --jobs "$dp_jobs" 2> /dev/null)
dp_b=$(BLOCK_SECONDS="$dp_dir/secs.txt" node "$dp_tool" deal --file "$dp_dir/two.files" --jobs "$dp_jobs" 2> /dev/null)
eq "the same change is dealt the same way at the matrix and at the run" "$dp_a" "$dp_b"
dp_mx=$(rules='!touched-blocks'; unset CI_FULL_RUN; TOUCHED_DEAL_TARGET=100000 TEST_TOUCHED_FILES="$dp_dir/two.files" BLOCK_FILES_TOOL="$dp_tool" parts_with_blocks "$(printf 'queue-console\tcd plugin && sh tests/run.sh --fail-fast --part queue && sh tests/run.sh --fail-fast --part console\nshell-2\tcd plugin && sh tests/run.sh --fail-fast --part shell-2\nshell-3\tcd plugin && sh tests/run.sh --fail-fast --part shell-3\npackages\tnpx vitest run packages/service')")
eq "with seconds to spare the plugin blocks go to one job, and a job that is not a plugin one stays" "1 yes" "$(printf '%s\n' "$dp_mx" | grep -vc '^packages') $(if printf "%s\n" "$dp_mx" | grep -q "^packages"; then echo yes; else echo no; fi)"
# The runner: the first part of a job runs the chosen blocks dealt to it from any part; its other parts run none.
dp_src=$(. "$root/tests/parts-lib.sh"; printf "section 'session brief'\necho A\n" | SUITE_BLOCKS='session brief' SUITE_DEALT_PART='console' part_script console)
eq "the part named for the dealt blocks runs a chosen block of any part" "yes" "$(if printf "%s" "$dp_src" | grep -q "echo A"; then echo yes; else echo no; fi)"
dp_src2=$(. "$root/tests/parts-lib.sh"; printf "section 'session brief'\necho A\n" | SUITE_BLOCKS='session brief' SUITE_DEALT_PART='console' part_script queue)
eq "another part of the job runs none" "no" "$(if printf "%s" "$dp_src2" | grep -q "echo A"; then echo yes; else echo no; fi)"
# The failed blocks of a log, and a miss.
printf '\n# json_field\nok    a\nFAIL  b\n      expected: 1\n      actual:   2\n\n# daemon_stop_reason\nok    c\n\n# session brief\nFAIL  d\n' > "$dp_dir/part.log"
eq "the failed blocks are read from a part's log" "json_field session brief" "$(node "$dp_tool" failed "$dp_dir/part.log" | tr '\n' ' ' | sed 's/ $//')"
printf '# json_field\nFAIL  b\nStopped at the first failing block: json_field\n' > "$dp_dir/ff.log"
eq "a stopped run names its block once" "json_field" "$(node "$dp_tool" failed "$dp_dir/ff.log")"
node "$dp_tool" miss --file "$dp_dir/service.files" --log "$dp_dir/part.log" > "$dp_dir/miss.out" 2>&1; dp_rc=$?
eq "a failed block the lists left out for that change is a miss" "1" "$dp_rc"
eq "and the miss is named" "yes" "$(dp_yes grep -q '^Block miss: json_field' "$dp_dir/miss.out")"
eq "while a block that always runs is not one" "no" "$(dp_yes grep -q 'Block miss: session brief' "$dp_dir/miss.out")"
eq "the count line is the one the Cost tab reads" "Block misses: 1 of 2 failed blocks" "$(grep '^Block misses' "$dp_dir/miss.out")"
printf 'plugin/tests/blocks/json-field.sh\n' > "$dp_dir/jf.files"
dp_rc=0; node "$dp_tool" miss --file "$dp_dir/jf.files" json_field > "$dp_dir/hit.out" 2>&1 || dp_rc=$?
eq "a failed block whose own file changed is no miss" "0 Block misses: 0 of 1 failed blocks" "$dp_rc $(cat "$dp_dir/hit.out")"
dp_m=$(rules=''; BLOCK_FILES_TOOL="$dp_tool" TEST_TOUCHED_FILES="$dp_dir/service.files" blocks_miss "$dp_dir/part.log")
eq "main's full check says the miss in the part's log" "yes" "$(dp_yes grep -q '^Block miss: json_field' <<EOT
$dp_m
EOT
)"
# The same count as one notice on the part's job, which the service reads for Cost and the Main card.
dp_n=$(rules=''; GITHUB_ACTIONS=true BLOCK_FILES_TOOL="$dp_tool" TEST_TOUCHED_FILES="$dp_dir/service.files" blocks_miss "$dp_dir/part.log")
eq "main's full check leaves the count as a notice titled Block misses" "::notice title=Block misses::1 of 2 failed blocks" "$(printf '%s\n' "$dp_n" | grep '^::notice')"
dp_q=$(rules=''; unset GITHUB_ACTIONS; BLOCK_FILES_TOOL="$dp_tool" TEST_TOUCHED_FILES="$dp_dir/service.files" blocks_miss "$dp_dir/part.log")
eq "and off GitHub it leaves none" "0" "$(printf '%s\n' "$dp_q" | grep -c '^::notice')"
# The replay of past red runs.
printf '%s\n' '{"run": 11, "files": ["plugin/tests/blocks/json-field.sh"], "blocks": ["json_field"]}' '{"run": 12, "files": ["packages/service/src/handler.ts"], "blocks": ["json_field"]}' '{"run": 13, "files": ["x"], "blocks": []}' > "$dp_dir/runs.jsonl"
node "$dp_tool" replay "$dp_dir/runs.jsonl" > "$dp_dir/replay.out" 2>&1; dp_rc=$?
eq "the replay says how many red runs it read, how many were caught and how many missed" "red runs read: 3; with a failed block named: 2; caught: 1; missed: 1" "$(sed -n 1p "$dp_dir/replay.out")"
eq "and names each miss, failing when there is one" "miss  run 12: json_field 1" "$(sed -n 2p "$dp_dir/replay.out") $dp_rc"
# Collecting the red runs: a stand-in for gh answers the run list, the jobs, one failed log and the commits' files.
cat > "$dp_dir/fakegh.mjs" <<'EOT'
const path = process.argv[3]
const say = (o) => process.stdout.write(typeof o === 'string' ? o : JSON.stringify(o))
if (/workflows\/ci\.yml\/runs/.test(path)) say({ workflow_runs: [{ id: 501, head_sha: 'aaa', event: 'pull_request', head_branch: 'b1', created_at: '2026-12-01T00:00:00Z' }, { id: 502, head_sha: 'bbb', event: 'pull_request', head_branch: 'b2', created_at: '2026-12-01T00:00:00Z' }, { id: 503, head_sha: 'ccc', event: 'push', head_branch: 'main', created_at: '2026-12-01T00:00:00Z' }] })
else if (/runs\/501\/jobs/.test(path)) say({ jobs: [{ id: 91, conclusion: 'failure' }, { id: 92, conclusion: 'success' }] })
else if (/runs\/502\/jobs/.test(path)) say({ jobs: [] })
else if (/jobs\/91\/logs/.test(path)) say('\n# json_field\nFAIL  x\n')
else if (/commits\?sha=main&until=2026-12-01/.test(path)) say([{ sha: 'base0' }])
else if (/compare\/base0\.\.\.aaa/.test(path)) say({ files: [{ filename: 'packages/service/src/handler.ts' }] })
else if (/compare\/base0\.\.\.bbb/.test(path)) say({ files: [{ filename: 'plugin/tests/blocks/json-field.sh' }] })
else process.exit(1)
EOT
GH="$dp_dir/fakegh.mjs" node "$dp_tool" collect 21 > "$dp_dir/collected.jsonl" 2>&1
eq "the red runs of the last weeks are collected with their files and failed blocks" '{"run":501,"event":"pull_request","branch":"b1","full":false,"files":["packages/service/src/handler.ts"],"blocks":["json_field"]} {"run":502,"event":"pull_request","branch":"b2","full":false,"files":["plugin/tests/blocks/json-field.sh"],"blocks":[]} {"run":503,"event":"push","branch":"main","full":true,"files":[],"blocks":[]}' "$(tr '\n' ' ' < "$dp_dir/collected.jsonl" | sed 's/ $//')"
node "$dp_tool" replay "$dp_dir/collected.jsonl" > "$dp_dir/replay2.out" 2>&1
eq "and the replay reads what was collected" "red runs read: 3; with a failed block named: 1; caught: 0; missed: 1" "$(sed -n 1p "$dp_dir/replay2.out")"
# A change that could not be read runs every block; a data file a script reads reaches the blocks that run the script.
printf '' > "$dp_dir/none.files"
eq "a change with no file read runs every block" "yes" "$(dp_yes [ "$(node "$dp_tool" count --file "$dp_dir/none.files")" -ge 100 ])"
printf 'scripts/ci/classes.txt\n' > "$dp_dir/data.files"
node "$dp_tool" select --file "$dp_dir/data.files" 2> /dev/null > "$dp_dir/data.names"
eq "a data file the queue reads selects the block that runs the queue" "yes" "$(dp_yes grep -qxF 'proven once: the landing rules, with gh and git stubbed' "$dp_dir/data.names")"
# The narrower reading: a file reaches only what it runs or sources.
printf 'scripts/ci/queue/state.sh\n' > "$dp_dir/hub.files"
node "$dp_tool" select --file "$dp_dir/hub.files" 2> /dev/null | sort > "$dp_dir/wide.names"
node "$dp_tool" select --reading narrow --file "$dp_dir/hub.files" 2> /dev/null | sort > "$dp_dir/narrow.names"
eq "the narrow reading never runs a block the wide one leaves out" "0" "$(comm -13 "$dp_dir/wide.names" "$dp_dir/narrow.names" | wc -l | tr -d ' ')"
eq "and runs no more blocks than the wide one" "yes" "$(dp_yes [ "$(wc -l < "$dp_dir/narrow.names")" -le "$(wc -l < "$dp_dir/wide.names")" ])"
node "$dp_tool" select --reading narrow --file "$dp_dir/jf.files" 2> /dev/null > "$dp_dir/jfn.names"
eq "a block's own file still selects it when read narrowly" "yes" "$(dp_yes grep -qxF json_field "$dp_dir/jfn.names")"
# The log words of a change that is checked: the shipped copy and this project's own say the same.
eq "the shipped test-parts.sh is this project's" "yes" "$(dp_yes cmp -s "$root/templates/scripts/ci/test-parts.sh" "$root/../scripts/ci/test-parts.sh")"
rm -rf "$dp_dir"

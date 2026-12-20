section 'a change runs only the blocks whose files it touched'
# Spec 009, "A change runs only the blocks whose files it touched". The lists are derived at each read; none is committed, so none can be stale.
bf_tool="$root/tests/block-files.mjs"
bf_dir=$(mktemp -d)
# A pull request that touches this machinery runs its parts as their own choice (TOUCHED_OWN, SUITE_BLOCKS, SUITE_DEALT_PART); the cases below set what they need.
unset TOUCHED_OWN SUITE_BLOCKS SUITE_DEALT_PART
yes_no() { if "$@"; then echo yes; else echo no; fi; }
node "$bf_tool" check > "$bf_dir/check.out" 2>&1; bf_rc=$?
eq "every block list covers what its block names, and names no missing file" "0" "$bf_rc"
# A block naming a file that is gone fails the check, and so does a list that has fallen short.
{ BLOCK_FILES_LIST="$bf_dir/derived.txt" node "$bf_tool" derive --write > /dev/null; sed -n '/^\*\t/p' "$bf_dir/derived.txt"; printf 'daemon_stop_reason\tplugin/scripts/gone-for-good.sh\n'; } > "$bf_dir/gone.txt"
BLOCK_FILES_LIST="$bf_dir/gone.txt" node "$bf_tool" check > "$bf_dir/gone.out" 2>&1; bf_rc=$?
eq "a block that names a missing file fails the check" "1" "$bf_rc"
eq "and the check names the file" "yes" "$(yes_no grep -q 'names a file that is gone: plugin/scripts/gone-for-good.sh' "$bf_dir/gone.out")"
eq "a block whose list has fallen short fails the check" "yes" "$(yes_no grep -q 'does not name it' "$bf_dir/gone.out")"
# What a change runs.
printf 'packages/service/src/handler.ts\n' > "$bf_dir/service.files"
node "$bf_tool" select --file "$bf_dir/service.files" > "$bf_dir/service.names" 2> "$bf_dir/service.say"
eq "a change that touches no block's files runs only the blocks that always run" "yes" "$(yes_no grep -q '(0 whose files changed' "$bf_dir/service.say")"
eq "and says why the rest are left out" "yes" "$(yes_no grep -q 'left out: none of their files changed' "$bf_dir/service.say")"
printf 'plugin/tests/blocks/daemon-stop-reason.sh\n' > "$bf_dir/one.files"
node "$bf_tool" select --file "$bf_dir/one.files" > "$bf_dir/one.names" 2> /dev/null
eq "a block's own file selects that block" "yes" "$(yes_no grep -qxF 'daemon_stop_reason' "$bf_dir/one.names")"
eq "and not a block that reads nothing of it" "no" "$(yes_no grep -qxF 'json_field' "$bf_dir/one.names")"
printf 'plugin/tests/run.sh\n' > "$bf_dir/run.files"
node "$bf_tool" select --file "$bf_dir/run.files" > "$bf_dir/run.names" 2> /dev/null
eq "a change to the runner runs every block" "$(suite_text "$root/tests/run.sh" | suite_blocks | wc -l | tr -d ' ')" "$(wc -l < "$bf_dir/run.names" | tr -d ' ')"
eq "a block the lists do not name always runs" "yes" "$(yes_no grep -qxF 'session brief' "$bf_dir/service.names")"
# The part is made from only those blocks.
bf_all=$(suite_text "$root/tests/run.sh" | part_script shell-2 | grep -c "^section '")
bf_some=$(suite_text "$root/tests/run.sh" | SUITE_BLOCKS=$(cat "$bf_dir/service.names") part_script shell-2 | grep -c "^section '")
eq "a part made from the chosen blocks holds fewer than the whole part" "yes" "$(yes_no [ "$bf_some" -lt "$bf_all" ])"
bf_none=$(suite_text "$root/tests/run.sh" | SUITE_BLOCKS= part_script shell-2 | grep -c "^section '")
eq "with no block chosen the part holds none" "0" "$bf_none"
# The step in test-parts.sh: off until classes.txt says so, never in main's full check.
eval "$(sed -n '/^switch_on()/p;/^block_tool()/,/^}/p;/^block_cmd()/,/^}/p;/^deal_jobs()/,/^}/p;/^deal_blocks()/,/^}/p;/^touched_blocks()/,/^}/p;/^class_parts()/,/^}/p' "$root/templates/scripts/ci/test-parts.sh")"
bf_cmd='cd plugin && sh tests/run.sh --fail-fast --part shell-2'
bf_off=$(rules=''; unset SUITE_BLOCKS CI_FULL_RUN; TEST_TOUCHED_FILES="$bf_dir/service.files" BLOCK_FILES_TOOL="$bf_tool" touched_blocks "$bf_cmd"; echo "set=${SUITE_BLOCKS+yes}")
eq "switched off, every block runs and the run says what it would leave out" "yes" "$(yes_no grep -q 'recorded only' <<EOT
$bf_off
EOT
)"
eq "switched off, no blocks are chosen" "yes" "$(yes_no grep -qx 'set=' <<EOT
$bf_off
EOT
)"
bf_on=$(rules='!touched-blocks'; unset SUITE_BLOCKS CI_FULL_RUN; TEST_TOUCHED_FILES="$bf_dir/service.files" BLOCK_FILES_TOOL="$bf_tool" touched_blocks "$bf_cmd"; echo "set=${SUITE_BLOCKS+yes}")
eq "switched on, the blocks are chosen and the run says how many were left out" "yes" "$(yes_no grep -q 'left out: none of their files changed' <<EOT
$bf_on
EOT
)"
eq "switched on, the choice is handed to the part" "yes" "$(yes_no grep -qx 'set=yes' <<EOT
$bf_on
EOT
)"
bf_full=$(rules='!touched-blocks'; unset SUITE_BLOCKS; CI_FULL_RUN=yes TEST_TOUCHED_FILES="$bf_dir/service.files" BLOCK_FILES_TOOL="$bf_tool" touched_blocks "$bf_cmd"; echo "set=${SUITE_BLOCKS+yes}")
eq "main's full check runs every block, switched on or not" "yes" "$(yes_no grep -qx 'set=' <<EOT
$bf_full
EOT
)"
# Two changes that each add a block, met one after the other: no committed list exists to go stale, so the check
# stays green with no hand step. A small repository stands in: main, two branches that each add a block, both merged.
bf_two="$bf_dir/two"
mkdir -p "$bf_two/plugin/tests/blocks" && cp "$bf_tool" "$bf_two/plugin/tests/block-files.mjs"
printf 'x\n' > "$bf_two/plugin/tests/parts.txt"
printf '#!/bin/sh\nroot=x\n. "$root/tests/blocks/base.sh"\n# --- end of blocks: the summary\n' > "$bf_two/plugin/tests/run.sh"
printf "section 'base'\nsh base-helper.sh\n" > "$bf_two/plugin/tests/blocks/base.sh"
: > "$bf_two/plugin/base-helper.sh"
bf_g() { git -C "$bf_two" -c user.name=t -c user.email=t@t "$@" > /dev/null 2>&1; }
bf_g init -q -b main && bf_g add -A && bf_g commit -qm base
for bf_n in one two; do
  bf_g checkout -q -b "add-$bf_n" main
  printf "section '%s'\nsh %s-helper.sh\n" "$bf_n" "$bf_n" > "$bf_two/plugin/tests/blocks/$bf_n.sh"
  : > "$bf_two/plugin/$bf_n-helper.sh"
  sed -i "s|^# --- end of blocks|. \"\$root/tests/blocks/$bf_n.sh\"\n# --- end of blocks|" "$bf_two/plugin/tests/run.sh"
  bf_g add -A && bf_g commit -qm "add $bf_n"
done
bf_g checkout -q main && bf_g merge -q add-one -m m1 && bf_g merge -q add-two -m m2
(cd "$bf_two" && node plugin/tests/block-files.mjs check > "$bf_dir/two.out" 2>&1); bf_rc=$?
eq "two changes that each add a block land one after the other and the check stays green" "0" "$bf_rc"
eq "and the list names both new blocks" "3 blocks: 3 name their fil" "$(cd "$bf_two" && node plugin/tests/block-files.mjs derive | cut -d, -f1 | cut -c1-26)"
# A change that adds a block adds a line to the parts file: that is not a change to every block.
bf_parts=$(cd "$bf_two" && node plugin/tests/block-files.mjs select plugin/tests/parts.txt plugin/tests/blocks/one.sh 2>/dev/null)
eq "a change to the parts file and one new block runs that block and no other" "one" "$(printf '%s
' "$bf_parts" | tr '
' ' ' | sed 's/ $//')"
eq "no committed list file exists to go stale" "" "$(git -C "$root/.." ls-files plugin/tests/block-files.txt 2>/dev/null)"
rm -rf "$bf_dir"

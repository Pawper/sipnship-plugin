section 'a part of the suite runs each block in a shell of its own (6838)'
# A made-up suite of a garden's three blocks, run by the suite's own runner: the second ends its shell.
ps_d=$(mktemp -d); mkdir -p "$ps_d/tests" "$ps_d/scripts"
echo BEDS=six > "$ps_d/scripts/beds.sh"; echo FROST=yes > "$ps_d/scripts/frost.sh"
sed 's/^|//' > "$ps_d/tests/run.sh" <<'PSEOF'
#!/bin/sh
pass=0; fail=0; block_fails=; root=$RUN_ROOT
section() { printf '# %s\n' "$1"; }
|section 'garden beds'
|. "$root/scripts/beds.sh"
bed=tomatoes; pass=$((pass + 2)); printf 'beds in %s\n' "${SUITE_BLOCK_TMP##*/}"
printf 'beds see the frost library: %s\n' "${FROST:-not loaded}"
|section 'watering schedule'
printf 'the bed is %s\n' "${bed:-not known here}"; exit 7
|section 'frost warning'
|. "$root/scripts/frost.sh"
fail=1; block_fails='FAIL  frost was missed'; printf 'frost in %s\n' "${SUITE_BLOCK_TMP##*/}"
printf 'frost sees the beds library: %s\n' "${BEDS:-not loaded}"
|# --- end of blocks
if [ -n "$SUITE_RESULT_FILE" ]; then
  printf '%s\n%s\n1\n\n%s' "$pass" "$fail" "$block_fails" > "$SUITE_RESULT_FILE"; exit 0
fi
{ IFS= read -r pass; IFS= read -r fail; IFS= read -r count; } < "$SUITE_TOTALS_FILE"
printf '%s passed, %s failed over %s blocks\n' "$pass" "$fail" "$count"; [ "$fail" -eq 0 ]
PSEOF
printf '%s\n' 'roof garden beds' 'roof watering schedule' 'roof frost warning' > "$ps_d/parts.txt"
ps_run() { bounded 120 env SUITE_TURN=off SIPNSHIP_TEST_PLACE=usual node "$root/tests/run.mjs" part "$ps_d" "$ps_d/parts.txt" roof "$1" 2>&1; echo "rc $?"; }
ps_out=$(ps_run no)
eq "nothing a block sets reaches the next one" "1" "$(printf '%s\n' "$ps_out" | grep -c '^the bed is not known here$')"
eq "a block that ends its shell fails by name" "1" "$(printf '%s\n' "$ps_out" | grep -c '^FAIL  the block "watering schedule" ended its shell (exit 7) before it finished$')"
eq "and the blocks after it still run, with every count added up" "2 passed, 2 failed over 3 blocks rc 1" "$(printf '%s\n' "$ps_out" | tail -n 2 | tr '\n' ' ' | sed 's/ $//')"
eq "each block has a temporary folder of its own" "2" "$(printf '%s\n' "$ps_out" | grep -E '^(beds|frost) in b-' | awk '{ print $3 }' | sort -u | grep -c .)"
eq "a block has what an earlier block loads, and not what only a later one does" "1 1" "$(printf '%s\n' "$ps_out" | grep -c '^frost sees the beds library: six$') $(printf '%s\n' "$ps_out" | grep -c '^beds see the frost library: not loaded$')"
ps_out=$(ps_run yes)
eq "stopping at the first red names the block and runs nothing after it" "1 0 2 passed, 1 failed (stopped early)" "$(printf '%s\n' "$ps_out" | grep -c '^Stopped at the first failing block: watering schedule$') $(printf '%s\n' "$ps_out" | grep -c '^frost in') $(printf '%s\n' "$ps_out" | grep 'stopped early')"
eq "a chosen list runs only its blocks" "1 0" "$(ps_out=$(SUITE_BLOCKS='garden beds' ps_run no); printf '%s ' "$(printf '%s\n' "$ps_out" | grep -c '^beds in')"; printf '%s\n' "$ps_out" | grep -c '^frost in')"
# The real suite, with two of its quick blocks dealt to a part of their own.
printf '%s\n' 'tiny json_field' 'tiny split_commands' > "$ps_d/tiny.txt"
ps_out=$(bounded 600 env -u SUITE_TMP_ROOT -u RUN_PART -u RUN_ROOT PARTS_FILE="$ps_d/tiny.txt" SUITE_TURN=off SIPNSHIP_TEST_PLACE=usual sh "$root/tests/run.sh" --part tiny 2>&1; echo "rc $?")
eq "a part of the real suite passes, one summary for both blocks" "rc 0 1 1" "$(printf '%s\n' "$ps_out" | tail -n 1) $(printf '%s\n' "$ps_out" | grep -c '^total  [0-9]*s over 2 blocks') $(printf '%s\n' "$ps_out" | grep -Ec '^[1-9][0-9]* passed, 0 failed$')"
eq "the checks on the whole run are made once, after the last block" "1 1" "$(printf '%s\n' "$ps_out" | grep -c '^ok    no test wrote into') $(printf '%s\n' "$ps_out" | grep -c '^ok    no process started by this suite is still running$')"
# The runner starts a block's shell with the pipe signal at its default, though the run that started the runner
# ignored it, as a Linux CI step does: a writer into a closed pipe ends, so no shell starts itself again for it (#6838).
if [ "$(uname -s)" = Linux ]; then
  ps_sig=$( trap '' PIPE; node -e 'process.stdout.write(require("child_process").spawnSync("sh", ["-c", "grep SigIgn /proc/self/status"]).stdout)' | awk '{ print $2 }' )
  eq "a shell the runner starts does not inherit an ignored pipe signal" "0" "$(( 0x${ps_sig:-1000} & 0x1000 ))"
fi

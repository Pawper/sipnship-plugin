# A block that called a helper it had not loaded printed "not found", ran none of its cases and passed (#6402). The
# suite reads what each block writes to stderr, and a command the shell did not find fails the block.
section 'a block that calls a command that does not exist fails and names it (6402)'
mc_dir=$(mktemp -d)
cat > "$mc_dir/suite.sh" <<'EOF'
pass=0; fail=0; block=; block_fails=; fail_fast=no
. "$PARTS_LIB"
suite_err=$MC_ERR
  section 'watering the beds'
water_the_beds
  section 'weeding'
mc_said=$(pull_the_weeds)
  section 'the shade map'
a_probe_that_expects_nothing 2>/dev/null
echo 'the rooftop file was not found' >&2
  section 'done'
block_end
echo "$fail failed"
EOF
mc_out=$(PARTS_LIB="$root/tests/parts-lib.sh" MC_ERR="$mc_dir/err" root=$root sh "$mc_dir/suite.sh" 2>"$mc_dir/seen")
eq "each block with a missing command fails, naming it, also inside a command substitution" \
  "FAIL  the block calls a command that does not exist: water_the_beds|FAIL  the block calls a command that does not exist: pull_the_weeds|2 failed" \
  "$(printf '%s\n' "$mc_out" | grep -E '^FAIL|failed$' | tr '\n' '|' | sed 's/|$//')"
eq "what the blocks wrote to stderr is still printed there" "1 1 1" \
  "$(grep -c 'water_the_beds' "$mc_dir/seen") $(grep -c 'pull_the_weeds' "$mc_dir/seen") $(grep -c '^the rooftop file was not found$' "$mc_dir/seen")"
eq "both shells' wordings are read, and only for the suite and the files under its folder" "pour_water|fill_can" \
  "$(printf '%s\n' '/s/run.sh: line 4: pour_water: command not found' '/p/tests/blocks/beds.sh: 9: fill_can: not found' '/tmp/elsewhere.sh: line 2: other: command not found' '/s/run.sh: 5: .: map.sh: not found' | missing_commands /s/run.sh /p | tr '\n' '|' | sed 's/|$//')"
printf 'a line a block left\n' > "$mc_dir/left"
eq "what a block that never ended left is printed, once" "a line a block left" "$( { err_left "$mc_dir/left"; err_left "$mc_dir/left"; } 2>&1 )"

# A block's time limit and the commands it called that do not exist were read by two awk programs; one Node program
# reads both now (tests/suite-watch.mjs, #6430).
section 'the limit of a block and its missing commands are read by one Node program (6430)'
sw_lim=$(printf '%s\n' '# slow ones' '' '90 watering schedule' '120 the shade map' '30 compost')
eq "a block the limits file names gets its limit, whatever else the file holds" "90 120" \
  "$(block_limit 'watering schedule' "$sw_lim") $(block_limit 'the shade map' "$sw_lim")"
eq "a block it does not name, or only names in part, gets 60" "60 60" \
  "$(block_limit 'water' "$sw_lim") $(block_limit 'compost heap' "$sw_lim")"
eq "a limits file with carriage returns is read the same" "30" \
  "$(block_limit 'compost' "$(printf '30 compost\r\n')")"
printf '%s\n' '45 compost' > "$SUITE_TMP_ROOT/sw-limits.txt"
eq "a limit read from the file itself, and 60 where the file is missing" "45 60" \
  "$(block_limit_file compost "$SUITE_TMP_ROOT/sw-limits.txt") $(block_limit_file compost "$SUITE_TMP_ROOT/none.txt")"
eq "a command not found twice is named once, in order, and a line with a reason after the name is not a command" "pour_water|fill_can" \
  "$(printf '%s\n' '/s/run.sh: line 4: pour_water: command not found' '/s/run.sh: 6: fill_can: not found' '/s/run.sh: line 8: pour_water: command not found' '/p/x.sh: line 3: a: b: command not found' | missing_commands /s/run.sh /p | tr '\n' '|' | sed 's/|$//')"
eq "lines are joined by one space, with none at the end" "tomatoes basil mint" \
  "$(printf '%s\n' tomatoes basil mint | join_lines)"
eq "a process row has its runs of spaces and tabs made one space, and none at the ends" "Sun Dec 27 bash" \
  "$(printf '  Sun  Dec\t27   bash  \n' | squeeze_spaces)"
eq "a block's starts are counted in Node: the rise less the reading, and nothing for a reading that does not rise or is not a number" "6||" \
  "$(block_starts 100 107)|$(block_starts 107 100)|$(block_starts 1 x)"

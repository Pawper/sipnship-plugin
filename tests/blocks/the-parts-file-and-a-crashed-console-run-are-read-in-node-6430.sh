# Which part a block is in, a part's blocks and whether a console run only crashed were read by pipes of tr, grep
# and awk; the suite's Node programs read them now (tests/suite-script.mjs, tests/suite-watch.mjs, #6430).
section 'the parts file and a crashed console run are read in node (6430)'
pf_dir=$(mktemp -d)
printf '# the shares\r\n\r\nbeds garden beds\r\n  # a note\nwet watering / drain (5)\nbeds shade map\nwet shade map\n' > "$pf_dir/parts.txt"
pf() { ( PARTS_FILE="$pf_dir/parts.txt"; "$@" | tr '\n' '|' | sed 's/|$//' ); }
eq "the file is read without comments, blank lines and carriage returns" \
  "beds garden beds|wet watering / drain (5)|beds shade map|wet shade map" "$(pf parts_data)"
eq "each part is named once, in the file's order" "beds|wet" "$(pf part_names)"
eq "a part's blocks come in the file's order, a slash in a name kept" "watering / drain (5)|shade map" "$(pf part_blocks wet)"
eq "a block's part is the first line that names it, and a piece of a name is no name" "beds|wet|" \
  "$(pf part_of 'shade map')|$(pf part_of 'watering / drain (5)')|$(pf part_of 'watering')"
eq "a parts file that is not there is said, and fails" "1 yes" \
  "$(said=$(PARTS_FILE="$pf_dir/none.txt" part_names 2>&1); rc=$?; case "$said" in *'cannot be read'*) echo "$rc yes" ;; *) echo "$rc $said" ;; esac)"
eq "a console log that is not there is no crash" "no" "$(console_crash_only "$pf_dir/none.log")"
mv "$pf_dir" "$pf_dir.done" 2>/dev/null || true

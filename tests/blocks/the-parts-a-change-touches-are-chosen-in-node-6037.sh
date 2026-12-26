section 'the parts a change touches are chosen by one Node program (6037)'
# Maya's rooftop-garden app: a made-up suite of three blocks in three parts.
nt=$(mktemp -d)
printf '%s\n' '# a comment' 'beds name the beds'"'"' soil' 'water watering' 'console the console' > "$nt/parts.txt"
printf '%s\n' '. "$root/hooks/scripts/shared.sh"' "section 'name the beds'\"'\"' soil'" 'eq "a" "$(sh "$root/scripts/soil.sh")"' \
  "section 'watering'" 'eq "b" "$(sh "$root/scripts/water.sh")"' '. "$root/templates/scripts/tank.sh"' "section 'the console'" 'node console' '# --- end of blocks' 'echo done.sh' > "$nt/suite.sh"
nt_of() { (unset SUITE_BLOCKS SUITE_DEALT_PART; PARTS_FILE="$nt/parts.txt"; parts_touching "$@" < "$nt/suite.sh" | tr '\n' ' ' | sed 's/ $//'); }
eq "the part whose block names the file, with or without the plugin folder" "beds|water" "$(nt_of plugin/scripts/soil.sh)|$(nt_of ./scripts/water.sh)"
eq "what every part keeps (the shared lines and the summary) selects every part" "beds water console|beds water console|beds water console" \
  "$(nt_of hooks/scripts/shared.sh)|$(nt_of templates/scripts/tank.sh)|$(nt_of done.sh)"
eq "a console file selects the console, several files their parts in the parts file's order, and an unnamed file nothing" "console|beds water|" \
  "$(nt_of plugin/console/cli.js)|$(nt_of scripts/water.sh scripts/soil.sh)|$(nt_of scripts/none.sh)"
rm -rf "$nt"

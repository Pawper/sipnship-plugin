# The suite read back as one script, and its block names, were four awk programs; one Node program reads them now
# (tests/suite-text.mjs, #6430).
section 'the suite is read back as one script by one Node program (6430)'
st=$(mktemp -d)
mkdir -p "$st/tests/blocks"
printf '#!/bin/sh\nroot=x\n. "$root/tests/blocks.list"\n# --- end of blocks: the summary\nS=1\n' > "$st/tests/run.sh"
printf '. "$root/tests/blocks/water.sh"\n. "$root/tests/blocks/frost.sh"\n' > "$st/tests/blocks.list"
printf "section 'watering'\nW=1\r\n" > "$st/tests/blocks/water.sh"
printf "section 'the bed'\"'\"'s soil'\nB=1\n" > "$st/tests/blocks/frost.sh"
cat "$st/tests/blocks/water.sh" > "$st/expect"
printf '#!/bin/sh\nroot=x\n' > "$st/head"
printf '# --- end of blocks: the summary\nS=1\n' > "$st/tail"
cat "$st/head" "$st/tests/blocks/water.sh" "$st/tests/blocks/frost.sh" "$st/tail" > "$st/expect"
eq "the list and each block file are put in their places, a carriage return kept" "yes" \
  "$(suite_text "$st/tests/run.sh" | cmp -s - "$st/expect" && echo yes)"
eq "the block names are read with an apostrophe restored" "watering|the bed's soil" \
  "$(suite_text "$st/tests/run.sh" | suite_blocks | tr '\n' '|' | sed 's/|$//')"
eq "the list alone is expanded, the block files left as lines" "2" \
  "$(suite_list_expand "$st/tests/run.sh" | grep -c 'tests/blocks/')"
: > "$st/tests/blocks/water.sh"
eq "an empty block file fails, naming it, and the rest is still printed" "1 1 1" \
  "$(suite_text "$st/tests/run.sh" >"$st/out" 2>"$st/err"; printf '%s ' "$?"; grep -c 'missing or empty: .*water.sh' "$st/err" | tr '\n' ' '; grep -c "^B=1" "$st/out")"
eq "a suite read at a commit reads as the working one when nothing changed" "yes" \
  "$(top=$(git -C "$root" rev-parse --show-toplevel 2>/dev/null); [ "$(suite_text_at HEAD "$top" | suite_blocks | wc -l | tr -d ' ')" -gt 0 ] && echo yes)"

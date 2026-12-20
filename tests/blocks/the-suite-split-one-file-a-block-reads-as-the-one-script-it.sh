section 'the suite split one file a block reads as the one script it was'
# A pull request that touches this machinery runs its parts as their own choice (SUITE_BLOCKS, SUITE_DEALT_PART); the cases below set what they need.
unset TOUCHED_OWN TEST_TOUCHED_FILES SUITE_BLOCKS SUITE_DEALT_PART
# A small suite of its own, split by the splitter, read back by the library.
ss=$(mktemp -d); ss_node=$(command -v node)
ss_one() {
  mkdir -p "$1/tests"
  printf '#!/bin/sh\nroot=x\n\n# garden blocks\n\nsection '\''watering'\''\nW=1\n# the next block\nsection '\''the bed'\''"'\''"'\''s soil'\''\nB=1\n. "$root/hooks/scripts/lib.sh"\nsection '\''frost'\''\nF=1\n# --- end of blocks: the summary\nS=1\n' > "$1/tests/run.sh"
}
ss_one "$ss/a"; cp "$ss/a/tests/run.sh" "$ss/one.sh"
printf '# parts\nwet watering\ndry the bed'\''s soil\ndry frost\n' > "$ss/parts.txt"
eq "an unsplit suite reads as it is" "yes" "$(suite_text "$ss/a/tests/run.sh" | cmp -s - "$ss/one.sh" && echo yes)"
if [ -n "$ss_node" ]; then
  ss_out=$(node "$root/tests/split-suite.mjs" --root "$ss/a" 2>&1; echo "rc=$?")
  eq "the splitter writes one file a block and says so" "rc=0 3" "$(printf '%s\n' "$ss_out" | tail -n 1) $(ls "$ss/a/tests/blocks" | wc -l | tr -d ' ')"
  eq "run.sh keeps the prelude and the summary and sources the blocks in order" "3 1 1" "$(grep -c '^\. "\$root/tests/blocks/' "$ss/a/tests/run.sh") $(grep -c '^root=x$' "$ss/a/tests/run.sh") $(grep -c '^S=1$' "$ss/a/tests/run.sh")"
  eq "the files take readable names from the block names" "frost.sh the-beds-soil.sh watering.sh" "$(ls "$ss/a/tests/blocks" | tr '\n' ' ' | sed 's/ $//')"
  eq "a comment right above a section line goes with its block" "# the next block" "$(head -n 1 "$ss/a/tests/blocks/the-beds-soil.sh")"
  eq "the split reads back as the one file, byte for byte" "yes" "$(suite_text "$ss/a/tests/run.sh" | cmp -s - "$ss/one.sh" && echo yes)"
  eq "a part, and one block, come out the same from both" "yes yes" "$(PARTS_FILE=$ss/parts.txt; [ "$(suite_text "$ss/a/tests/run.sh" | part_script dry)" = "$(part_script dry < "$ss/one.sh")" ] && echo yes) $([ "$(suite_text "$ss/a/tests/run.sh" | block_script frost)" = "$(block_script frost < "$ss/one.sh")" ] && echo yes)"
  eq "the block names read the same" "watering|the bed's soil|frost" "$(suite_text "$ss/a/tests/run.sh" | suite_blocks | tr '\n' '|' | sed 's/|$//')"
  eq "a split suite is not split again" "2 1" "$(node "$root/tests/split-suite.mjs" --root "$ss/a" >/dev/null 2>&1; printf '%s ' "$?"; node "$root/tests/split-suite.mjs" --root "$ss/a" 2>&1 | grep -c 'already split')"
  eq "a block's own file selects its part" "dry" "$(PARTS_FILE=$ss/parts.txt; root=$ss/a; suite_text "$ss/a/tests/run.sh" | parts_touching plugin/tests/blocks/frost.sh)"
  mv "$ss/a/tests/blocks/frost.sh" "$ss/frost.off"
  eq "a listed block file that is missing fails, naming it" "1 1" "$(suite_text "$ss/a/tests/run.sh" >/dev/null 2>"$ss/err"; printf '%s ' "$?"; grep -c 'missing or empty: .*frost.sh' "$ss/err")"
  # A branch made before the split carries its change over after it.
  ss_g="$ss/g"; mkdir -p "$ss_g/plugin"; ss_one "$ss_g/plugin"
  ( cd "$ss_g" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false && git add -A && git commit -q -m base
    git checkout -q -b mine && sed -i 's/^B=1$/B=2/' plugin/tests/run.sh && sed -i "s/^F=1$/F=1\nsection 'hail'\nH=1/" plugin/tests/run.sh && git commit -q -am mine
    git checkout -q main && node "$root/tests/split-suite.mjs" --root plugin >/dev/null && sed -i 's/^W=1$/W=9/' plugin/tests/blocks/watering.sh && git add -A && git commit -q -m split
    git checkout -q mine && git merge -q main >/dev/null 2>&1; node "$root/tests/split-suite.mjs" --root plugin --carry ) > "$ss/carry" 2>&1
  eq "carrying puts the branch's change and new block in the split files, beside main's" "B=2 W=9 hail.sh 0" "$(grep '^B=' "$ss_g/plugin/tests/blocks/the-beds-soil.sh") $(grep '^W=' "$ss_g/plugin/tests/blocks/watering.sh") $(ls "$ss_g/plugin/tests/blocks" | grep hail) $(grep -c '^<<<<<<<' "$ss_g/plugin/tests/run.sh")"
  eq "the carried suite reads in the branch's order" "watering|the bed's soil|frost|hail" "$(suite_text "$ss_g/plugin/tests/run.sh" 2>/dev/null | suite_blocks | tr '\n' '|' | sed 's/|$//')"
fi
mv "$ss" "$ss.done" 2>/dev/null || true


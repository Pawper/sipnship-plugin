# A part's script and a block's were put together by two awk programs beside a third copy of the same rule in
# tests/parts-touching.mjs. One Node program does it now (tests/suite-script.mjs, #6260).
section 'the script of a part or a block is put together by one Node program (6260)'
ss_suite() {
  printf '%s\n' 'pass=0' '. "$root/scripts/drive/beds-lib.sh"' "  section 'not a block'" "section 'beds/frost: the '\"'\"'north'\"'\"' one'" 'A=1' \
    '. "$root/scripts/drive/frost-lib.sh"' "section 'compost'" 'B=1' '# --- end of blocks' 'E=1'
}
eq "a block's name with a slash, a colon and a quote is found, with the prelude, every block's libraries and the summary" \
  "pass=0|. \"\$root/scripts/drive/beds-lib.sh\"|  section 'not a block'|. \"\$root/scripts/drive/frost-lib.sh\"|section 'compost'|B=1|# --- end of blocks|E=1" \
  "$(ss_suite | block_script 'compost' | tr '\n' '|' | sed 's/|$//')"
eq "a block whose name starts with a slash is not read as a path" "1" \
  "$(printf "section '/beds status'\nC=1\n" | block_script '/beds status' | grep -c '^C=1$')"
eq "the quoted name is chosen as its section line gives it" "1 0" \
  "$(t=$(ss_suite | block_script "beds/frost: the 'north' one"); printf '%s ' "$(printf '%s\n' "$t" | grep -c '^A=1$')"; printf '%s\n' "$t" | grep -c '^B=1$')"

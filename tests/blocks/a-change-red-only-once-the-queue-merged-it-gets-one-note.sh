section 'a change red only once the queue merged it gets one note for its head and is left alone until it or main moves (#7035)'
# The case: "Frost alerts" in Maya's rooftop-garden app was green on its own checks, went red in every batch, was tried
# again each time and nobody was asked to fix it.
. "$root/templates/scripts/ci/queue/red-merged.sh"; . "$root/templates/scripts/ci/queue/passed.sh"; . "$root/scripts/drive/refused-lib.sh"
rm_t=$(printf '\t'); rm_dir=$SUITE_TMP_ROOT/red-merged; mkdir -p "$rm_dir/q"
printf '%s\n' '⎯⎯⎯⎯ Failed Tests 1 ⎯⎯⎯⎯' '' ' FAIL  test/frost.test.ts > warns before a frost' "Error: ENOENT: no such file, open 'beds.json'" ' ❯ test/frost.test.ts:4:10' ' ❯ node_modules/vitest/run.js:1:1' '⎯⎯⎯⎯⎯⎯⎯⎯[1/1]⎯' > "$rm_dir/test.err"
printf '%s\n' ' Test Files  1 failed (1)' '   Duration  1.2s' > "$rm_dir/test.out"
eq "the error itself is kept, without the reporter's rules, footer and library lines" " FAIL  test/frost.test.ts > warns before a frost|Error: ENOENT: no such file, open 'beds.json'| ❯ test/frost.test.ts:4:10" "$(redmerged_error "$rm_dir/test.err" "$rm_dir/test.out" | tr '\n' '|' | sed 's/|$//')"
eq "output that names no error is still said" "exit 1 from the runner" "$(printf 'exit 1 from the runner\n\n' | redmerged_error)"
rm_note=$(redmerged_note "test/frost.test.ts went red after merging it" "$(QUEUE_TEST_COMMAND= redmerged_command test/frost.test.ts)" abc188 "Error: ENOENT" "")
rm_flat="1764084480${rm_t}$(printf '%s' "$rm_note" | tr '\n' ' ')"
eq "the note names the failing file, the error, the command and the head" "1 1 1 1" "$(for w in 'test/frost.test.ts went red' 'Error: ENOENT' 'node scripts/ci/run-test-file.mjs test/frost.test.ts' '<!-- queue-refused red-merged abc188 -->'; do printf '%s ' "$(printf '%s\n' "$rm_note" | grep -cF "$w")"; done | sed 's/ $//')"
rm_read=$(refused_of "$rm_flat" abc188)
eq "the drive reads it as a refusal an agent can fix" "red-merged|fix-refused 188:" "$(printf '%s' "$rm_read" | cut -f1)|$(refused_owed 188 red-merged 0 no no words | cut -d' ' -f1,2)"
eq "the builder's ask carries the plain words and not the error" "1 0 one" "$(. "$root/templates/scripts/ci/ask-lib.sh"; b=$(refused_ask_body 'Frost alerts' "$(printf '%s' "$rm_read" | cut -f3)"); printf '%s %s %s' "$(printf '%s\n' "$b" | grep -c 'went red after merging it')" "$(printf '%s\n' "$b" | grep -c ENOENT)" "$(printf '%s\n' "$b" | ask_check)")"

# The drop, then the looks after it, against a stand-in for GitHub and git.
rm_world() (
  flaky_dir=$rm_dir/q; base=main; wt=$rm_dir/garden-wt-batch; carried=""
  gitb() { case "$*" in *ls-remote*) printf '%s\trefs/heads/main\n' "$(cat "$rm_dir/main")" ;; *) cat "$rm_dir/main" ;; esac; }
  red_refs() { cat "$rm_dir/refs" 2>/dev/null; }
  red_ref_drop() { grep -v "^$1$rm_t" "$rm_dir/refs" > "$rm_dir/refs.new"; mv "$rm_dir/refs.new" "$rm_dir/refs"; }
  red_heads() { printf '188\t%s\n' "$(cat "$rm_dir/head")"; }
  gh_write() { for a; do case "$a" in ref=*) r=${a#ref=} ;; sha=*) s=${a#sha=} ;; esac; done; printf '%s\t%s\n' "$r" "$s" >> "$rm_dir/refs"; }
  gh() { cat "$rm_dir/posted" 2>/dev/null; }
  queue_note_post() { printf '%s\n' "$2" >> "$rm_dir/posted"; }
  "$@"
)
echo m1 > "$rm_dir/main"; echo abc188 > "$rm_dir/head"; : > "$rm_dir/refs"
printf '%s\n' "Error: cannot open $rm_dir/garden-wt-batch/beds.json" > "$rm_dir/test.err"
rm_drop() { redmerged_tell 188 "$(cat "$rm_dir/head")" "test/frost.test.ts went red after merging it" "node x" "$rm_dir/test.err" >/dev/null; }
rm_world rm_drop; rm_world rm_drop
eq "one note for a head, however often it drops, with the batch folder left out of its paths" "1 1 0" "$(grep -c '^<!-- queue-refused red-merged abc188' "$rm_dir/posted") $(grep -c '^Error: cannot open beds.json' "$rm_dir/posted") $(grep -c garden-wt-batch "$rm_dir/posted")"
eq "that head is held on the main it was red on" "188" "$(rm_world redmerged_held | cut -f1)"
rm_round() (
  round=1; open="188${rm_t}false${rm_t}MERGEABLE${rm_t}green${rm_t}main"; pick=188; tried=""; rush_now=${1:-}; rm_issue=""
  say() { :; }
  passed_round
  printf '%s|%s' "$pick" "$(cut -f2 "$flaky_dir/passed.tsv")"
)
eq "a drain does not pick it again, and says why with no retry time" "|Could not land: it went red after merging it, and is left alone until this change or main moves" "$(rm_world rm_round)"
eq "one a person asks to land now is still tried" "188|" "$(rm_world rm_round 188)"
echo m2 > "$rm_dir/main"
eq "main moving lets it be tried again" "" "$(rm_world redmerged_held)"
echo m1 > "$rm_dir/main"; echo def999 > "$rm_dir/head"
eq "and so does a push, which drops the old record" "|0" "$(rm_world redmerged_held)|$(grep -c redmerged "$rm_dir/refs")"
eq "the batch leaves the note at both drops" "2" "$(grep -o 'redmerged_tell "\$pr"' "$root/templates/scripts/ci/queue/batch.sh" | wc -l | tr -d ' ')"

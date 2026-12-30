section 'a release of only its own files lands on the proof main already has, with no second full run (#4805)'
# Everything this block defines, sources or makes lives in a subshell, so nothing leaks into the next block of the part
# (gitb, say, pr_rollup, release_gate_last, a git folder): eq there only writes what it would say, and the part's own eq says it.
ra_res=$(mktemp); (
ra_c=0; eq() { ra_c=$((ra_c + 1)); printf 'EQ\037%s\037%s\037%s\n' "$1" "$(printf '%s' "$2" | tr '\n' '\036')" "$(printf '%s' "$3" | tr '\n' '\036')"; }
nt="$root/templates/scripts/ci"
. "$nt/queue/choose.sh"; . "$nt/queue/release-alone.sh"
ra_t=$(printf '\t')
# The files a release writes, from the release script itself: the plugin's manifest and package file, its README badge, the
# known-hashes list (bump.sh), and the shipped manifest the queue makes.
eq "bump.sh writes the manifest, the package file, the README badge and the known-hashes list" "1 1 1 1" "$(for p in 'plugin/.claude-plugin/plugin.json' 'plugin/package.json' 'plugin/README.md' 'plugin/templates/KNOWN.txt'; do b=${p##*/}; grep -q "$b" "$root/scripts/release/bump.sh" && printf '1 ' || printf '0 '; release_quiet_paths | grep -qx "$p" || printf 'x'; done | sed 's/ $//')"
ra_rel=$(printf 'plugin/.claude-plugin/plugin.json\nplugin/package.json\nplugin/README.md\nplugin/templates/KNOWN.txt\nplugin/shipped-manifest.json\n')
eq "a diff of only a release's files, with its version file, is a release's" "yes" "$(release_files_only "$ra_rel")"
eq "the version file alone is enough" "yes" "$(release_files_only 'plugin/.claude-plugin/plugin.json')"
eq "one more file, a script, makes it an ordinary change" "no" "$(release_files_only "$(printf '%s\nplugin/scripts/drive/plan.sh\n' "$ra_rel")")"
eq "a change to the release script itself is not a release's files" "no" "$(release_files_only "$(printf '%s\nplugin/scripts/release/bump.sh\n' "$ra_rel")")"
eq "a diff with no version file (only the generated lists) is no release" "no" "$(release_files_only "$(printf 'plugin/templates/KNOWN.txt\nplugin/shipped-manifest.json\n')")"
eq "an empty diff is no release" "no" "$(release_files_only '')"
# Main, as Maya's rooftop-garden project would keep it: three commits, the last two moving only a release's files and then code.
ra_dir=$(mktemp -d); ra_g() { git -C "$ra_dir" -c user.name=t -c user.email=t@t "$@"; }; gitb() { ra_g "$@"; }
ra_g init -q -b main; mkdir -p "$ra_dir/plugin/.claude-plugin" "$ra_dir/plugin/scripts"
# ra_pj VERSION [hook] [script]: the manifest and the package file as a release leaves them, with a hook or a script added when asked.
ra_pj() {
  printf '{\n  "name": "garden",\n  "version": "0.43.%s"%s\n}\n' "$1" "$([ "${2:-}" = hook ] && printf ',\n  "hooks": {"PreToolUse": "water.sh"}')" > "$ra_dir/plugin/.claude-plugin/plugin.json"
  printf '{\n  "name": "garden",\n  "version": "0.43.%s"%s\n}\n' "$1" "$([ "${3:-}" = script ] && printf ',\n  "scripts": {"postinstall": "water.sh"}')" > "$ra_dir/plugin/package.json"
}
ra_pj 1; printf 'a\n' > "$ra_dir/plugin/scripts/watering.sh"; ra_g add -A; ra_g commit -q -m proven; ra_proven=$(ra_g rev-parse HEAD)
ra_pj 2; ra_g add -A; ra_g commit -q -m "release 2"; ra_after_release=$(ra_g rev-parse HEAD)
printf 'b\n' > "$ra_dir/plugin/scripts/watering.sh"; ra_g add -A; ra_g commit -q -m "code lands"; ra_moved=$(ra_g rev-parse HEAD)
# The stand-in for gate.sh last: the newest run that ran its tests.
RA_LAST=""; release_gate_last() { printf '%s' "$RA_LAST"; }
RA_LAST="$ra_proven${ra_t}success${ra_t}1000"
eq "main's head is proven by a full run on exactly that commit" "$ra_proven" "$(release_main_proof "$ra_proven")"
eq "and by an earlier commit's run when only a release's files came after it" "$ra_proven" "$(release_main_proof "$ra_after_release")"
eq "when code has landed since the run, main moved past its proof: nothing proves it" "" "$(release_main_proof "$ra_moved")"
RA_LAST="$ra_proven${ra_t}failure${ra_t}1000"
eq "a failed full run proves nothing" "" "$(release_main_proof "$ra_proven")"
RA_LAST=""
eq "no run that ran its tests proves nothing" "" "$(release_main_proof "$ra_proven")"
RA_LAST="0000000000000000000000000000000000000000${ra_t}success${ra_t}1000"
eq "a run on a commit that is not on main's line proves nothing" "" "$(release_main_proof "$ra_proven")"
# Under prove-once main's own check does not run on a batch's landing, so no run on main ran its tests (RA_LAST empty): the
# proof is the batch's full run, read as the queue reads it (batch_proves: the merge's second parent has the very same tree
# and passed its checks; pr_rollup is the stand-in for the recorded checks).
. "$nt/queue/old-batch.sh"; RA_ROLL=green; pr_rollup() { printf '%s' "$RA_ROLL"; }
RA_LAST=""
ra_g checkout -q -b batch-a; printf 'c\n' > "$ra_dir/plugin/scripts/pruning.sh"; ra_g add -A; ra_g commit -q -m "batch head"; ra_bhead=$(ra_g rev-parse HEAD)
ra_g checkout -q main; ra_g merge -q --no-ff -m "Merge batch-a" batch-a; ra_batch=$(ra_g rev-parse HEAD)
ra_pj 3; ra_g add -A; ra_g commit -q -m "release 3"; ra_batch_rel=$(ra_g rev-parse HEAD)
eq "main's head is a batch's merge whose full run passed: that batch's head is the proof" "$ra_bhead" "$(release_main_proof "$ra_batch")"
eq "and a release's files after it keep the same proof" "$ra_bhead" "$(release_main_proof "$ra_batch_rel")"
RA_ROLL=red
eq "a batch whose checks did not pass proves nothing" "" "$(release_main_proof "$ra_batch")"
RA_ROLL=green
ra_g checkout -q -b batch-b "$ra_batch~1"; printf 'd\n' > "$ra_dir/plugin/scripts/mulch.sh"; ra_g add -A; ra_g commit -q -m "stale batch head"
ra_g checkout -q main; printf 'e\n' > "$ra_dir/plugin/scripts/compost.sh"; ra_g add -A; ra_g commit -q -m "code lands meanwhile"; ra_g merge -q --no-ff -m "Merge batch-b" batch-b; ra_stale=$(ra_g rev-parse HEAD)
eq "a batch merged onto a main that had moved (a different tree) proves nothing" "" "$(release_main_proof "$ra_stale")"
printf 'f\n' > "$ra_dir/plugin/scripts/compost.sh"; ra_g add -A; ra_g commit -q -m "code after the batch"; ra_after_code=$(ra_g rev-parse HEAD)
eq "code landed after a proven batch's merge moves main past its proof" "" "$(release_main_proof "$ra_after_code")"
eq "a serial landing (no merge commit) proves nothing here" "" "$(release_main_proof "$ra_proven")"
say() { printf 'said %s\n' "$1"; }
eq "a release onto a proven batch's merge is missing no proof, and the log names the batch's head" "1 0" "$(ra_o=$(release_proof_waive "$ra_batch" "$ra_batch_rel" "$ra_batch" "tests (shell-1): not run" 2>&1); echo "$(printf '%s' "$ra_o" | grep -c "$(printf '%s' "$ra_bhead" | cut -c1-9)") $(printf '%s' "$ra_o" | grep -c 'not run')")"
# The decision, from the diff and main's proof: a change branched from the proven main, as a release and as one that says it is one.
say() { :; }
ra_g checkout -q -b release "$ra_proven"; ra_pj 3; ra_g add -A; ra_g commit -q -m "Release the plugin as 0.43.299"; ra_release=$(ra_g rev-parse HEAD)
ra_g checkout -q -b liar "$ra_proven"; ra_pj 3; printf 'c\n' > "$ra_dir/plugin/scripts/watering.sh"; ra_g add -A; ra_g commit -q -m "Release the plugin as 0.43.299"; ra_liar=$(ra_g rev-parse HEAD)
ra_miss="tests: its parts did not run on this head"
RA_LAST="$ra_proven${ra_t}success${ra_t}1000"
eq "a release of only its own files, on a proven main, is missing no proof" "" "$(release_proof_waive "$ra_proven" "$ra_release" "$ra_proven" "$ra_miss")"
eq "and it says which run stands as the proof, once, in the log" "1" "$(say() { printf 'said %s\n' "$1"; }; release_proof_waive "$ra_proven" "$ra_release" "$ra_proven" "$ra_miss" 2>&1 | grep -c "stands as the proof")"
say() { :; }
eq "a change called a release that touches anything else keeps its proof missing, so it gets the full run" "$ra_miss" "$(release_proof_waive "$ra_proven" "$ra_liar" "$ra_proven" "$ra_miss")"
eq "a release onto a main that moved past its proof keeps it missing" "$ra_miss" "$(release_proof_waive "$ra_proven" "$ra_release" "$ra_moved" "$ra_miss")"
RA_LAST="$ra_proven${ra_t}failure${ra_t}1000"
eq "a release onto a main whose last full run failed keeps it missing" "$ra_miss" "$(release_proof_waive "$ra_proven" "$ra_release" "$ra_proven" "$ra_miss")"
RA_LAST="$ra_proven${ra_t}success${ra_t}1000"
eq "a release onto a main that only a release moved is still proven by the older run" "" "$(release_proof_waive "$ra_proven" "$ra_release" "$ra_after_release" "$ra_miss")"
# The decision reads the diff and main's runs, never the title, the author or a label.
# The manifest and the package file can carry more than a version (a hook, a server, a script, a dependency): only a change
# of the "version" value alone is a release's.
ra_g checkout -q -b bump-both "$ra_proven"; ra_pj 4; ra_g add -A; ra_g commit -q -m "bump both"; ra_bump=$(ra_g rev-parse HEAD)
ra_g checkout -q -b with-hook "$ra_proven"; ra_pj 4 hook; ra_g add -A; ra_g commit -q -m "Release the plugin as 0.43.4"; ra_hook=$(ra_g rev-parse HEAD)
ra_g checkout -q -b with-script "$ra_proven"; ra_pj 4 "" script; ra_g add -A; ra_g commit -q -m "Release the plugin as 0.43.4"; ra_script=$(ra_g rev-parse HEAD)
ra_g checkout -q -b one-liner "$ra_proven"; printf '{"version":"0.43.4"}\n' > "$ra_dir/plugin/.claude-plugin/plugin.json"; ra_g add -A; ra_g commit -q -m "one line"; ra_oneline=$(ra_g rev-parse HEAD)
RA_LAST="$ra_proven${ra_t}success${ra_t}1000"
eq "a plain version bump in both files is a release's" "yes" "$(release_version_only "$ra_proven" "$ra_bump")"
eq "and it is missing no proof on a proven main" "" "$(release_proof_waive "$ra_proven" "$ra_bump" "$ra_proven" "$ra_miss")"
eq "a release that also adds a hook to the manifest is an ordinary change" "no" "$(release_version_only "$ra_proven" "$ra_hook")"
eq "and gets the full run, its proof still missing" "$ra_miss" "$(release_proof_waive "$ra_proven" "$ra_hook" "$ra_proven" "$ra_miss")"
eq "a release that also adds a script to the package file is an ordinary change" "no" "$(release_version_only "$ra_proven" "$ra_script")"
eq "and gets the full run, its proof still missing" "$ra_miss" "$(release_proof_waive "$ra_proven" "$ra_script" "$ra_proven" "$ra_miss")"
eq "a manifest rewritten to one line is more than a version, so a full run" "no" "$(release_version_only "$ra_proven" "$ra_oneline")"
eq "no change in either file is nothing but a version change" "yes" "$(release_version_only "$ra_proven" "$ra_proven")"
eq "the rule asks nothing of a title, a body, an author or a label" "0" "$(grep -cE "gh api|pr_field|labels" "$nt/queue/release-alone.sh")"
eq "serial_one asks it only where the proof is missing, after the line's own read, and the queue loads it" "1 1 1" "$(grep -c 'release_proof_waive' "$nt/queue/serial.sh") $(grep -c 'queue/release-alone.sh' "$nt/merge-queue.sh") $(grep -c 'po_miss=$(line_proof_missing' "$nt/queue/serial.sh")"
# Which lone changes keep landing at once (#6880): a release of only its own files, and docs alone; code does not.
. "$nt/required-parts-lib.sh"; . "$nt/queue/lone-full-check.sh"
eq "a release of only its own files keeps landing at once" "yes" "$(lone_release "$ra_proven" "$ra_release" && echo yes || echo no)"
eq "one that carries code, or a hook in the manifest, has its full check before it lands" "no no" "$(lone_release "$ra_proven" "$ra_liar" && echo yes || echo no) $(lone_release "$ra_proven" "$ra_hook" && echo yes || echo no)"
ra_rules=$(printf '!parts app web=true\napp    src/*\ndocs   docs/* *.md')
eq "docs alone keeps landing at once, and code does not" "yes no" "$(lone_docs docs "$ra_rules" && echo yes || echo no) $(lone_docs app "$ra_rules" && echo yes || echo no)"
eq "the repository's scripts and the templates' are the same files" "" "$(for f in queue/release-alone.sh queue/serial.sh queue/lone-full-check.sh merge-queue.sh; do cmp -s "$nt/$f" "$root/../scripts/ci/$f" || echo "$f differs"; done)"
rm -rf "$ra_dir"; printf 'END\037%s\n' "$ra_c"
) > "$ra_res" 2>/dev/null
ra_us=$(printf '\037'); ra_rs=$(printf '\036')
grep '^EQ' "$ra_res" | while IFS="$ra_us" read -r ra_k ra_n ra_e ra_a; do printf '%s\n' "$ra_n$ra_us$ra_e$ra_us$ra_a"; done > "$ra_res.lines"
while IFS="$ra_us" read -r ra_n ra_e ra_a; do eq "$ra_n" "$(printf '%s' "$ra_e" | tr "$ra_rs" '\n')" "$(printf '%s' "$ra_a" | tr "$ra_rs" '\n')"; done < "$ra_res.lines"
ra_end=$(sed -n "s/^END.//p" "$ra_res"); ra_said=$(grep -c "^EQ" "$ra_res")
eq "the block ran to its end, and said every check it ran" "ended with $ra_said checks" "$([ -n "$ra_end" ] && [ "$ra_end" = "$ra_said" ] && echo "ended with $ra_said checks" || echo "stopped before its end: said ${ra_said:-0}, counted ${ra_end:-none}")"
rm -f "$ra_res" "$ra_res.lines"; unset ra_res ra_us ra_rs ra_n ra_e ra_a ra_k ra_end ra_said

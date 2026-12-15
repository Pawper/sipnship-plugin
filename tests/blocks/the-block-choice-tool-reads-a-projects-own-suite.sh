section 'the block-choice tool reads a project'"'"'s own suite'
# Spec 009, "A change runs only the blocks whose files it touched": a project whose suite has another runner, another
# way to open a block and its own parts file points the tool at it with scripts/ci/block-files.conf beside its copy.
# The fixture is a small rooftop-garden suite (tests/fixtures/project-suite), copied into a repository of its own.
bp_dir=$(mktemp -d)
bp_yes() { if "$@"; then echo yes; else echo no; fi; }
bp_proj="$bp_dir/garden"
mkdir -p "$bp_proj" && cp -R "$root/tests/fixtures/project-suite/." "$bp_proj/"
cp "$root/tests/block-files.mjs" "$bp_proj/scripts/ci/block-files.mjs"
bp_g() { git -C "$bp_proj" -c user.name=t -c user.email=t@t "$@" > /dev/null 2>&1; }
bp_g init -q -b main && bp_g add -A && bp_g commit -qm garden
bp_tool="$bp_proj/scripts/ci/block-files.mjs"
bp_run() { (cd "$bp_proj" && node scripts/ci/block-files.mjs "$@"); }
eq "the project's three blocks are found from its own runner and cases" "3 blocks: 3 name their fil" "$(bp_run derive | cut -d, -f1 | cut -c1-26)"
eq "the check passes on the project's suite" "0" "$(bp_run check > /dev/null 2>&1; echo $?)"
printf 'src/watering.sh\n' > "$bp_dir/water.files"
bp_run select --file "$bp_dir/water.files" > "$bp_dir/water.names" 2> /dev/null
eq "a change to one script runs only the block that names it" "watering schedule" "$(cat "$bp_dir/water.names")"
printf 'src/weather-lib.sh\n' > "$bp_dir/lib.files"
bp_run select --file "$bp_dir/lib.files" > "$bp_dir/lib.names" 2> /dev/null
eq "a change to a file a script loads runs the block of that script" "frost warning" "$(cat "$bp_dir/lib.names")"
printf 'test/cases/layout.sh\n' > "$bp_dir/case.files"
bp_run select --file "$bp_dir/case.files" > "$bp_dir/case.names" 2> /dev/null
eq "a block's own file selects that block" "bed layout" "$(cat "$bp_dir/case.names")"
printf 'test/lib.sh\n' > "$bp_dir/prelude.files"
eq "a change to what every block loads runs every block" "3" "$(bp_run select --file "$bp_dir/prelude.files" 2> /dev/null | wc -l | tr -d ' ')"
printf 'README.md\n' > "$bp_dir/none.files"
eq "a change that touches no block's files runs none" "0" "$(bp_run select --file "$bp_dir/none.files" 2> /dev/null | grep -c . | tr -d ' ')"
printf 'src/watering.sh\nsrc/layout.sh\n' > "$bp_dir/two.files"
eq "the project's parts file narrows a part to its own blocks" "bed layout" "$(bp_run select --part b --file "$bp_dir/two.files" 2> /dev/null)"
bp_run deal --jobs 'one=a;two=b' --file "$bp_dir/two.files" > "$bp_dir/deal.out" 2> /dev/null
eq "the chosen blocks are dealt over the project's jobs" "2" "$(wc -l < "$bp_dir/deal.out" | tr -d ' ')"
# Without the config, the tool reads the plugin's layout and says plainly that this project has none.
rm_conf="$bp_proj/scripts/ci/block-files.conf"; mv "$rm_conf" "$rm_conf.aside"
bp_run derive > "$bp_dir/noconf.out" 2>&1; bp_rc=$?
eq "with no config the tool says where to set the runner" "yes" "$(bp_yes grep -q 'no suite runner at plugin/tests/run.sh' "$bp_dir/noconf.out")"
eq "and fails, so a run falls back to every block" "2" "$bp_rc"
mv "$rm_conf.aside" "$rm_conf"
# The environment wins over the file.
eq "an environment value wins over the config file" "yes" "$(cd "$bp_proj" && BLOCK_SUITE_RUNNER=test/gone.sh node scripts/ci/block-files.mjs derive 2>&1 | bp_yes grep -q 'no suite runner at test/gone.sh')"
# The project's copy is the plugin's tool, byte for byte, so there is one implementation.
eq "the copy a project is given is the plugin's tool" "yes" "$(bp_yes cmp -s "$root/tests/block-files.mjs" "$root/templates/scripts/ci/block-files.mjs")"

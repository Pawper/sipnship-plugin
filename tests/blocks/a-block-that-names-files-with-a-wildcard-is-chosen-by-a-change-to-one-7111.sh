section 'a block that names files with a wildcard is chosen by a change to one of them (7111)'
# Maya's rooftop-garden app. A block that runs "$root"/console/test/*.test.js names every file that pattern matches, so a
# change to one of them, or to a file they load, runs it; a pattern that matches nothing, or a test file no block runs, fails
# the check; and a part a change chose no block for says so. A small repository stands in for the plugin.
wc_dir=$(mktemp -d)
wc_one="$wc_dir/garden"
mkdir -p "$wc_one/plugin/tests/blocks" "$wc_one/plugin/console/test"
cp "$root/tests/block-files.mjs" "$wc_one/plugin/tests/block-files.mjs"
printf 'x\n' > "$wc_one/plugin/tests/parts.txt"
printf '#!/bin/sh\nroot=x\n. "$root/tests/blocks/beds.sh"\n# --- end of blocks: the summary\n' > "$wc_one/plugin/tests/run.sh"
printf "section 'watering beds'\nnode --test \"\$root\"/console/test/*.test.js\n" > "$wc_one/plugin/tests/blocks/beds.sh"
printf "const w = require('../watering.js')\n" > "$wc_one/plugin/console/test/beds.test.js"
printf 'module.exports = 1\n' > "$wc_one/plugin/console/watering.js"
wc_g() { git -C "$wc_one" -c user.name=Maya -c user.email=maya@example.com "$@" > /dev/null 2>&1; }
wc_g init -q -b main && wc_g add -A && wc_g commit -qm garden
wc_run() { (cd "$wc_one" && node plugin/tests/block-files.mjs "$@" 2>/dev/null); }
eq "a change to one file under console/test/ runs the block that runs them all" "watering beds" "$(wc_run select plugin/console/test/beds.test.js)"
eq "a change to a file under console/ that they load runs it too" "watering beds" "$(wc_run select plugin/console/watering.js)"
eq "a change to a file nothing runs runs no block" "" "$(wc_run select plugin/README.md)"
eq "the check passes when every pattern matches a file and every test file belongs to a block" "0" "$(cd "$wc_one" && node plugin/tests/block-files.mjs check > /dev/null 2>&1; echo $?)"
printf 'module.exports = 2\n' > "$wc_one/plugin/console/test/sprinkler.test.js"
wc_g add -A && wc_g commit -qm "a second test file"
eq "a test file the pattern matches is a file of the block" "watering beds" "$(wc_run select plugin/console/test/sprinkler.test.js)"
mkdir -p "$wc_one/plugin/hooks"
printf 'module.exports = 3\n' > "$wc_one/plugin/hooks/lonely.test.js"
wc_g add -A && wc_g commit -qm "a test file no block runs"
eq "a test file that no block runs fails the check" "1" "$(cd "$wc_one" && node plugin/tests/block-files.mjs check > "$wc_dir/lonely.out" 2>&1; echo $?)"
eq "and the check names it" "yes" "$(if grep -q 'hooks/lonely.test.js is a test file that no block runs' "$wc_dir/lonely.out"; then echo yes; else echo no; fi)"
git -C "$wc_one" rm -q -f plugin/hooks/lonely.test.js
printf "section 'watering beds'\nnode --test \"\$root\"/console/test/*.test.js \"\$root\"/console/gone/*.test.js\n" > "$wc_one/plugin/tests/blocks/beds.sh"
wc_g add -A && wc_g commit -qm "a pattern that matches nothing"
eq "a pattern that matches no file fails the check" "1" "$(cd "$wc_one" && node plugin/tests/block-files.mjs check > "$wc_dir/gone.out" 2>&1; echo $?)"
eq "and the check names the pattern" "yes" "$(if grep -q 'console/gone/\*.test.js, which matches no file' "$wc_dir/gone.out"; then echo yes; else echo no; fi)"
# The real plugin: its own lists hold, and a change under console/ runs the owner console block.
eq "the plugin's own blocks name files that exist and every one of its test files belongs to a block" "0" "$(node "$root/tests/block-files.mjs" check > /dev/null 2>&1; echo $?)"
eq "a change to a file under plugin/console/ runs the console tests" "yes" "$(if node "$root/tests/block-files.mjs" select plugin/console/billing.js 2>/dev/null | grep -qxF 'owner console (node)'; then echo yes; else echo no; fi)"
eq "a change to one console test file runs them too" "yes" "$(if node "$root/tests/block-files.mjs" select plugin/console/test/billing.test.js 2>/dev/null | grep -qxF 'owner console (node)'; then echo yes; else echo no; fi)"
# A part the change chose no block for says so, never a bare pass.
eq "a part with no chosen block says there is nothing to run" "nothing to run for this change" "$(env -u RUN_PART SUITE_BLOCKS= sh "$root/tests/run.sh" --part shell-1 2>&1 | tail -n 1)"
rm -rf "$wc_dir"

section 'the listener starts no program with a visible window'
# The listener runs with no window of its own, so on Windows a program it started without asking for a hidden one
# opened a new window and took the screen from whatever the person was doing (#7033). Every start now goes through
# console/child.js. The second half proves the look finds a start that goes round it, in a made-up folder for
# Maya's rooftop-garden app.
eq "no program is started with a window that can show" "" "$(node "$root/tests/windows-hidden.js" "$root" 2>&1)"
wh_d=$(mktemp -d)
mkdir -p "$wh_d/console" "$wh_d/garden"
cp "$root/console/child.js" "$wh_d/console/child.js"
cat > "$wh_d/console/plot.js" <<'WHPLOT'
const { execFileSync } = require('child_process');
require('../garden/water');
execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' });
WHPLOT
printf "%s\n" "const run = require('node:child_process');" > "$wh_d/garden/water.js"
printf "%s\n" "require('./child').spawn('node', [], { windowsHide: false });" > "$wh_d/console/roof.js"
wh_out=$(node "$root/tests/windows-hidden.js" "$wh_d" 2>&1); wh_code=$?
eq "a folder with a start that goes round the helper is refused" "1" "$wh_code"
eq "the file that goes to child_process itself is named with its line" "1" "$(printf '%s\n' "$wh_out" | grep -c '^console/plot.js:1 ')"
eq "a file it requires from another folder is read too" "1" "$(printf '%s\n' "$wh_out" | grep -c '^garden/water.js:1 ')"
eq "a window asked to show is refused" "1" "$(printf '%s\n' "$wh_out" | grep -c '^console/roof.js:1 asks for a window')"

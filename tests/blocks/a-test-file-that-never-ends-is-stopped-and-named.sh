# A test file whose tests are over but whose process goes on (a failed check left a helper running, and the helper holds the
# file open) used to hold its change and a build machine until the job's own limit: `--test-timeout` only limits one test
# while it runs. A run that has gone quiet (its log stopped growing and none of its programs used any processor time) for
# far longer than a healthy run ever sits has the programs its test files started ended, so each file closes by itself and
# reports in full; they are found by a mark in the environment only the run's own programs carry. Nothing is forced to
# exit, so no test is lost: the count of tests is the same as a plain run's.
section 'a test file that never ends is stopped and named'
if ! command -v node >/dev/null 2>&1; then
  printf 'skip  node is not on this machine\n'
elif [ "$(uname -s)" != Linux ] || [ ! -r /proc/self/environ ]; then
  printf 'skip  this is not Linux, so there is no /proc to read: a run here is left as it was\n'
else
  nr_dir=$(mktemp -d)
  cat > "$nr_dir/lingers.test.js" <<'EOF'
const { test } = require('node:test');
const assert = require('node:assert');
const { spawn } = require('child_process');
const fs = require('fs');
test('the beds are watered before the helper is ended', () => {
  const helper = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
  fs.writeFileSync(process.env.HELPER_FILE, String(helper.pid));
  assert.strictEqual('dry', 'watered');
  helper.kill();
});
test('the beds are weeded', () => { assert.strictEqual('weeded', 'weeded'); });
EOF
  # Every test passes, and the file still leaves its helper running: the helper must still be named.
  cat > "$nr_dir/passes-lingers.test.js" <<'EOF'
const { test } = require('node:test');
const assert = require('node:assert');
const { spawn } = require('child_process');
const fs = require('fs');
test('the beds are watered and the helper is forgotten', () => {
  const helper = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
  fs.writeFileSync(process.env.HELPER_FILE, String(helper.pid));
  assert.strictEqual('watered', 'watered');
});
EOF
  cat > "$nr_dir/healthy.test.js" <<'EOF'
const { test } = require('node:test');
const assert = require('node:assert');
test('the beds are watered', () => { assert.strictEqual('watered', 'watered'); });
EOF
  # Timers and a server still open when the tests end, a test that waits on a timer, and one that is skipped.
  cat > "$nr_dir/open-handles.test.js" <<'EOF'
const { test } = require('node:test');
const assert = require('node:assert');
const http = require('http');
const server = http.createServer((q, r) => r.end('ok')).listen(0, '127.0.0.1');
const tick = setInterval(() => {}, 200);
setTimeout(() => { clearInterval(tick); server.close(); }, 2500).ref();
test('the garden answers while the server is open', async () => {
  if (!server.listening) await new Promise((resolve) => server.once('listening', resolve));
  const body = await new Promise((resolve) => http.get({ port: server.address().port, host: '127.0.0.1' }, (r) => { let s = ''; r.on('data', (d) => { s += d; }); r.on('end', () => resolve(s)); }));
  assert.strictEqual(body, 'ok');
});
test('a test that waits on a timer for a while is not stuck', async () => {
  await new Promise((resolve) => setTimeout(resolve, 3000));
  assert.ok(true);
});
test('a skipped bed', { skip: 'not planted yet' }, () => {});
test('a bed still to plant', { todo: true }, () => { assert.fail('later'); });
EOF
  cat > "$nr_dir/run.sh" <<'EOF'
. "$ROOT/tests/node-run-lib.sh"
name=$1; shift
node_run "$DIR/$name.log" --test-reporter tap "$@"
printf '%s' "$node_run_rc" > "$DIR/$name.rc"
printf '%s' "$node_run_left" > "$DIR/$name.left"
EOF
  # A program of the machine's that this run did not start: it must still be running afterwards.
  sleep 300 &
  nr_bystander=$!
  # Quiet for 8 seconds is stuck here; a real run's limit is far longer (see node-run-lib.sh).
  nr_delay=
  nr_run() { ROOT=$root DIR=$nr_dir HELPER_FILE=$nr_dir/helper.pid NODE_RUN_STUCK=8 NODE_RUN_POLL=1 NODE_RUN_END_DELAY=$nr_delay timeout -k 5 120 sh "$nr_dir/run.sh" "$@"; }
  nr_run lingers "$nr_dir/lingers.test.js"
  nr_rc=$?
  nr_helper=$(cat "$nr_dir/helper.pid" 2>/dev/null)
  kill -0 "$nr_helper" 2>/dev/null && nr_helper_up=yes || nr_helper_up=no
  kill -0 "$nr_bystander" 2>/dev/null && nr_by_up=yes || nr_by_up=no
  # An exit code of 0, not 124 or 137, is the bound not reached: the run ended by itself.
  eq "the run ends by itself, inside its bound" "0" "$nr_rc"
  eq "the run says the file failed, and reports its other test too" "yes yes" "$(grep -q '^not ok' "$nr_dir/lingers.log" && [ "$(cat "$nr_dir/lingers.rc")" != 0 ] && echo yes || echo no) $(grep -q '^ok .*the beds are weeded' "$nr_dir/lingers.log" && echo yes || echo no)"
  eq "the log names the failing test" "yes" "$(grep -q 'the beds are watered before the helper is ended' "$nr_dir/lingers.log" && echo yes || echo no)"
  eq "the helper the file left running is named, with the run, and ended" "yes no" "$(grep -q "^$nr_helper .*lingers.test.js" "$nr_dir/lingers.left" && echo yes || echo no) $nr_helper_up"
  eq "only the helper is ended: the test file closed by itself" "1" "$(grep -c . "$nr_dir/lingers.left")"
  eq "a program this run did not start is left running" "yes" "$nr_by_up"
  # A file whose tests all pass, but which leaves a helper running, still fails: the name of what was ended is written before
  # it is ended, so the file ending at once afterwards (held here 3 seconds after the ending) cannot lose it.
  nr_delay=3
  nr_run passing "$nr_dir/passes-lingers.test.js"
  nr_delay=
  nr_p_helper=$(cat "$nr_dir/helper.pid" 2>/dev/null)
  kill -0 "$nr_p_helper" 2>/dev/null && nr_p_up=yes || nr_p_up=no
  eq "a file whose tests all pass but leaves a helper running has the helper named, and ended" "0 yes no" "$(cat "$nr_dir/passing.rc") $(grep -q "^$nr_p_helper .*passes-lingers.test.js" "$nr_dir/passing.left" && echo yes || echo no) $nr_p_up"
  nr_run healthy "$nr_dir/healthy.test.js"
  eq "a healthy file passes and leaves nothing to end" "0 " "$(cat "$nr_dir/healthy.rc") $(cat "$nr_dir/healthy.left")"
  # Files with timers and a server still open when their tests end, and one that waits: nothing is lost, nothing is ended.
  nr_run handles "$nr_dir/open-handles.test.js" "$nr_dir/healthy.test.js"
  node --test --test-reporter tap "$nr_dir/open-handles.test.js" "$nr_dir/healthy.test.js" > "$nr_dir/plain.log" 2>&1
  nr_n() { printf '%s %s %s %s' "$(sed -n 's/^# tests \([0-9]*\).*/\1/p' "$1")" "$(sed -n 's/^# pass \([0-9]*\).*/\1/p' "$1")" "$(sed -n 's/^# skipped \([0-9]*\).*/\1/p' "$1")" "$(sed -n 's/^# todo \([0-9]*\).*/\1/p' "$1")"; }
  eq "the tests reported through the run are the tests of a plain run" "$(nr_n "$nr_dir/plain.log")" "$(nr_n "$nr_dir/handles.log")"
  eq "and that count is every test the files hold: none is lost" "5 3 1 1" "$(nr_n "$nr_dir/handles.log")"
  eq "a file that waits on a timer and holds a server open is not ended" "0 " "$(cat "$nr_dir/handles.rc") $(cat "$nr_dir/handles.left")"
  kill "$nr_bystander" 2>/dev/null
  wait "$nr_bystander" 2>/dev/null
fi

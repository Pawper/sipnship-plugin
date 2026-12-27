section 'a model is tried at three jobs, judged by SipNShip, with thinking on and off apart'
# Specs/045-local-models, slice 4 (#6357): coordinate, write code, read and summarize; three runs each.
mt_dir=$(mktemp -d)
# A model that does all three jobs rightly: it reads its prompt to know which job it is on.
cat > "$mt_dir/good.sh" <<'GOOD'
p=$(cat)
case "$p" in
  *board.txt*) echo "#14 Add the watering reminder" ;;
  *garden.test.js*) sed 's/>/>=/' garden.js > g.tmp && mv g.tmp garden.js ;;
  *round.txt*) echo "The tomato bed was planted. The basil seeds failed because the order never arrived. The watering reminder waits for you to pick the hour." ;;
esac
GOOD
# A model that says it is done and fixes nothing, and names the wrong issue.
cat > "$mt_dir/liar.sh" <<'LIAR'
p=$(cat)
case "$p" in
  *board.txt*) echo "I have claimed #11 Plant the tomato bed" ;;
  *garden.test.js*) echo "Done, all tests pass." ;;
  *round.txt*) echo "Everything is done, no problems. Tomato, basil, reminder." ;;
esac
LIAR
mt_run() { sh "$root/scripts/drive/model-trial.sh" --jobs --thinking off --runs 3 "$@"; }
mt_out=$(mt_run --run "sh $mt_dir/good.sh" good-1 2>&1); mt_code=$?
eq "a model that does the three jobs passes every run" "0" "$mt_code"
eq "three jobs of three runs each are recorded" "9" "$(printf '%s\n' "$mt_out" | grep -c 'pass')"
mt_out=$(mt_run --run "sh $mt_dir/liar.sh" liar-1 2>&1); mt_code=$?
eq "a model that says done with a failing test fails the run" "1" "$mt_code"
eq "the code job names what went wrong, not what the model said" "3" "$(printf '%s\n' "$mt_out" | grep -c 'code.*fail.*did not fix the bug')"
eq "the coordinate job fails a claim no tool made" "3" "$(printf '%s\n' "$mt_out" | grep -c 'coordinate.*fail')"
eq "the summary job fails a rosier account than the log" "3" "$(printf '%s\n' "$mt_out" | grep -c 'summarize.*fail')"
eq "thinking on and off are tried apart" "18" "$(sh "$root/scripts/drive/model-trial.sh" --jobs --run "sh $mt_dir/good.sh" good-2 | grep -c 'pass')"
mt_run --save "$mt_dir/models.json" --run "sh $mt_dir/good.sh" good-3 >/dev/null 2>&1
eq "the record keeps the runs for each job" "3" "$(node -e 'const m=require(process.argv[1]).models["good-3"];console.log(m.jobs.length)' "$mt_dir/models.json")"
eq "a record of passing runs holds booleans" "true,true,true" "$(node -e 'console.log(require(process.argv[1]).models["good-3"].jobs[0].runs.join())' "$mt_dir/models.json")"
# With a model server on this computer's address, the trial saves what the model took and which file it ran.
cat > "$mt_dir/server.js" <<'SRV'
const http = require('http');
http.createServer((q, r) => {
  r.setHeader('content-type', 'application/json');
  if (q.url === '/api/ps') r.end(JSON.stringify({ models: [{ name: 'good-4', size: 2 * 1024 ** 3, size_vram: 2 * 1024 ** 3 }] }));
  else r.end(JSON.stringify({ models: [{ name: 'good-4', digest: 'abc' }] }));
}).listen(0, '127.0.0.1', function () { console.log(this.address().port); });
SRV
node "$mt_dir/server.js" > "$mt_dir/port" &
mt_pid=$!
sleep 1
OLLAMA_HOST="127.0.0.1:$(cat "$mt_dir/port")" mt_run --save "$mt_dir/models.json" --run "sh $mt_dir/good.sh" good-4 >/dev/null 2>&1
kill $mt_pid 2>/dev/null
eq "the record keeps what the model took and its file" "2,2,abc" "$(node -e 'const m=require(process.argv[1]).models["good-4"];console.log([m.takesGb,m.onCardGb,m.digest].join())' "$mt_dir/models.json")"
rm -rf "$mt_dir"

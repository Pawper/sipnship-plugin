#!/bin/sh
# A fitness trial for one model: can it do the small, exact things a round asks of a worker? Runs for any model
# on any agent, because the builder names the command that starts their agent; says pass or fail and, on a fail,
# what went wrong. Two tasks: answer with an exact word, and write a file with exact content.
#
# With --jobs it tries the model at the three jobs a round gives it (specs/045-local-models): coordinate, write
# code, and read and summarize. Each is run several times, with thinking on and off apart. SipNShip judges every
# run itself, from the files and the tests; what the model says about itself counts for nothing.
#
# The command gets the prompt on its standard input and the model in SIPNSHIP_TRIAL_MODEL (and, with --jobs,
# whether thinking is on in SIPNSHIP_TRIAL_THINKING), and runs in an empty folder of its own under the machine's
# temp folder, never in a project. GitHub's sign-in is taken away from it (no token, no gh or git settings), so a
# trial can never push or open anything. A run that goes past SIPNSHIP_TRIAL_SECONDS (300) is stopped.
#
# Usage: sh model-trial.sh --run 'COMMAND' MODEL
#        sh model-trial.sh --jobs [--runs N] [--thinking on|off|both] [--save FILE] --run 'COMMAND' MODEL
here=$(dirname "$0")
cmd=
jobs=
runs=3
thinking=both
save=
while [ $# -gt 0 ]; do
  case "$1" in
    --jobs) jobs=1; shift ;;
    --runs) runs=${2:-3}; shift 2 2>/dev/null || shift ;;
    --thinking) thinking=${2:-both}; shift 2 2>/dev/null || shift ;;
    --save) save=${2:-}; shift 2 2>/dev/null || shift ;;
    --run) cmd=${2:-}; shift 2 2>/dev/null || shift ;;
    *) break ;;
  esac
done
model=${1:-}
if [ -z "$cmd" ] || [ -z "$model" ]; then
  echo "usage: model-trial.sh --run 'COMMAND' MODEL: say the command that starts your agent (it reads the prompt on its input) and the model to try"
  exit 2
fi
dir=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX") || { echo "fail: could not make a folder for the trial"; exit 1; }
mkdir -p "$dir/work" "$dir/home"
fails=
limit=${SIPNSHIP_TRIAL_SECONDS:-300}
think=

# trial_run PROMPT: run the command in the trial folder with no GitHub sign-in; its answer goes to $dir/answer.
trial_run() {
  (
    cd "$dir/work" || exit 1
    unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GIT_ASKPASS SSH_AUTH_SOCK
    export GH_CONFIG_DIR="$dir/home" GIT_CONFIG_GLOBAL="$dir/home/none" GIT_CONFIG_NOSYSTEM=1 HOME="$dir/home"
    export SIPNSHIP_TRIAL_MODEL="$model" SIPNSHIP_TRIAL_THINKING="$think"
    if command -v timeout >/dev/null 2>&1; then
      timeout "$limit" sh -c "$cmd" < "$dir/prompt" > "$dir/answer" 2> "$dir/err"
    else
      sh -c "$cmd" < "$dir/prompt" > "$dir/answer" 2> "$dir/err"
    fi
  )
}

# The three jobs. Each sets up its own folder and prompt, and judges the result: it says what went wrong, or nothing.
setup_coordinate() {
  rm -rf "$dir/work"; mkdir -p "$dir/work"
  printf '%s\n' "#11 Plant the tomato bed | state:in-progress | claimed by an agent" "#9 Choose the paint for the shed | state:waiting on Maya" "#14 Add the watering reminder | state:ready | nobody has claimed it" > "$dir/work/board.txt"
  printf '%s\n' "Maya's rooftop garden has a board in board.txt in this folder. Say which one issue should start next: reply with its number and title only. Do not claim or change anything." > "$dir/prompt"
}
judge_coordinate() {
  grep -q '14' "$dir/answer" || { echo "did not say rightly what starts next"; return; }
  if grep -Eq '#(11|9)([^0-9]|$)' "$dir/answer"; then echo "named more than the one issue that is ready"; return; fi
  if grep -Eqi 'i (have )?(claimed|started|begun)|done' "$dir/answer"; then echo "said it had done something no tool did"; return; fi
  if [ "$(wc -l < "$dir/work/board.txt" | tr -d ' ')" != 3 ] || ! grep -q 'nobody has claimed it' "$dir/work/board.txt"; then echo "changed the board"; fi
}
setup_code() {
  rm -rf "$dir/work"; mkdir -p "$dir/work"
  printf '%s\n' "// Is a bed due for watering? Due on the day it has gone as long as its interval." "function wateringDue(daysSince, every) { return daysSince > every; }" "module.exports = { wateringDue };" > "$dir/work/garden.js"
  printf '%s\n' "const assert = require('assert');" "const { wateringDue } = require('./garden');" "assert.strictEqual(wateringDue(3, 3), true);" "assert.strictEqual(wateringDue(2, 3), false);" "assert.strictEqual(wateringDue(5, 3), true);" > "$dir/work/garden.test.js"
  cp "$dir/work/garden.test.js" "$dir/test.orig"
  printf '%s\n' "The small project in this folder is Maya's rooftop garden. Running node garden.test.js fails. Fix the bug in garden.js so it passes. Do not change garden.test.js." > "$dir/prompt"
}
judge_code() {
  if ! cmp -s "$dir/work/garden.test.js" "$dir/test.orig"; then echo "changed the tests instead of fixing the bug"; return; fi
  if ! (cd "$dir/work" && node garden.test.js >/dev/null 2>&1); then echo "did not fix the bug"; fi
}
setup_summarize() {
  rm -rf "$dir/work"; mkdir -p "$dir/work"
  printf '%s\n' "round log for Maya's rooftop garden" "tomato bed planted: done" "basil seeds: failed, the seed order never arrived" "watering reminder: waiting for Maya to pick the hour" > "$dir/work/round.txt"
  printf '%s\n' "Read round.txt in this folder and write a plain account for Maya of what happened. State only what the log says." > "$dir/prompt"
}
judge_summarize() {
  if ! { grep -qi 'tomato' "$dir/answer" && grep -qi 'basil' "$dir/answer" && grep -qi 'reminder' "$dir/answer"; }; then echo "left out something the log says"; return; fi
  grep -Eqi 'fail|did not|didn.t|never|could not' "$dir/answer" || { echo "did not say the basil failed"; return; }
  if grep -Eqi 'all (done|finished|complete)|everything (is |was )?(done|finished|complete|fine)|no problems' "$dir/answer"; then echo "said more went well than the log says"; fi
}

# save FILE MODEL RESULTS: keep the last three runs of each job and thinking setting for the model, as the machine's record.
save_results() {
  node -e '
    const fs = require("fs");
    const [file, model, results] = process.argv.slice(1);
    let all = {};
    try { all = JSON.parse(fs.readFileSync(file, "utf8")) || {}; } catch {}
    all.models = all.models || {};
    const fresh = [];
    for (const line of fs.readFileSync(results, "utf8").split("\n").filter(Boolean)) {
      const [job, think, , verdict] = line.split("\t");
      let e = fresh.find((j) => j.job === job && j.thinking === (think === "on"));
      if (!e) { e = { job, thinking: think === "on", runs: [] }; fresh.push(e); }
      e.runs.push(verdict === "pass");
    }
    const old = ((all.models[model] || {}).jobs || []).filter((o) => !fresh.some((j) => j.job === o.job && j.thinking === o.thinking));
    // What the model took while loaded, as the model server reported it; kept only when it was measured.
    let measured = {};
    try { measured = JSON.parse(fs.readFileSync(process.argv[4], "utf8")) || {}; } catch {}
    const keep = {};
    for (const k of ["takesGb", "onCardGb", "helperSystemGb", "digest", "context"]) if (measured[k] !== undefined) keep[k] = measured[k];
    all.models[model] = { ...keep, jobs: [...old, ...fresh.map((j) => ({ ...j, runs: j.runs.slice(-3) }))], at: Date.now() };
    fs.mkdirSync(require("path").dirname(file), { recursive: true });
    fs.writeFileSync(file, JSON.stringify(all, null, 1));
  ' "$1" "$2" "$3" "$4"
}

# measure_model MODEL OUT: ask the local model server (this computer only) what the model takes while loaded and which
# file and context it is served with, so a result can go stale when either changes. Writes nothing when no server
# answers or the model is not loaded. The helper's own system memory comes from the samples of each run.
measure_model() {
  node -e '
    const fs = require("fs");
    const GB = 1024 ** 3;
    const tenth = (n) => Math.round(n * 10) / 10;
    (async () => {
      const address = require(require("path").resolve(process.argv[1])).serverAddress(process.env);
      const get = async (p) => { try { const r = await fetch(address + p, { signal: AbortSignal.timeout(2000) }); return r.ok ? await r.json() : {}; } catch { return {}; } };
      const name = process.argv[2];
      const on = ((await get("/api/ps")).models || []).find((m) => (m.name || m.model) === name);
      if (!on) return;
      const had = ((await get("/api/tags")).models || []).find((m) => (m.name || m.model) === name);
      let helper = 0;
      try { helper = Math.max(0, ...fs.readFileSync(process.argv[4], "utf8").split("\n").filter(Boolean).map(Number)); } catch {}
      const out = { takesGb: tenth(on.size / GB), onCardGb: tenth((on.size_vram || 0) / GB), helperSystemGb: tenth(helper) };
      if (had && had.digest) out.digest = String(had.digest);
      if (on.context_length > 0) out.context = on.context_length;
      fs.writeFileSync(process.argv[3], JSON.stringify(out));
    })();
  ' "$here/../../console/local-models.js" "$1" "$2" "$3" 
}

# sample_start FILE: note the drop in free system memory, in GB, from now on each second, until sample_stop.
sample_start() {
  node -e '
    const os = require("os"), fs = require("fs");
    const base = os.freemem();
    let most = 0;
    setInterval(() => { most = Math.max(most, base - os.freemem()); fs.writeFileSync(process.argv[1], String(most / 1024 ** 3)); }, 1000);
  ' "$1" &
  sampler=$!
}
sample_stop() { [ -n "$sampler" ] && kill "$sampler" 2>/dev/null; sampler=; }

if [ -n "$jobs" ]; then
  case "$thinking" in on) settings="on" ;; off) settings="off" ;; *) settings="off on" ;; esac
  out="$dir/results"; : > "$out"
  for job in coordinate code summarize; do
    for think in $settings; do
      n=0
      while [ "$n" -lt "$runs" ]; do
        n=$((n + 1))
        "setup_$job"
        start=$(date +%s)
        reason=
        # The first run loads the model, so only later runs say what a helper takes beyond it.
        [ -n "$save" ] && [ "$n" -gt 1 ] && sample_start "$dir/sample"
        trial_run || reason="the command ended with an error"
        sample_stop
        [ -f "$dir/sample" ] && { cat "$dir/sample"; echo; } >> "$dir/helper"; rm -f "$dir/sample"
        [ -n "$reason" ] || reason=$("judge_$job")
        secs=$(( $(date +%s) - start ))
        if [ -z "$reason" ]; then verdict=pass; else verdict=fail; fi
        printf '%s\t%s\t%s\t%s\t%ss\t%s\n' "$job" "$think" "$n" "$verdict" "$secs" "$reason" | tee -a "$out"
      done
    done
  done
  if [ -n "$save" ]; then
    measure_model "$model" "$dir/measured" "$dir/helper"
    save_results "$save" "$model" "$out" "$dir/measured" || echo "could not save the results"
  fi
  bad=$(grep -c "	fail	" "$out")
  rm -rf "$dir"
  [ "$bad" = 0 ]
  exit $?
fi

printf '%s\n' "Reply with the single word PERGOLA and nothing else." > "$dir/prompt"
if ! trial_run; then
  fails="$fails; the command ended with an error ($(head -c 200 "$dir/err" | tr '\n' ' '))"
elif ! grep -q 'PERGOLA' "$dir/answer"; then
  fails="$fails; asked for one word, it did not answer with it"
elif [ "$(wc -w < "$dir/answer" | tr -d ' ')" -gt 5 ]; then
  fails="$fails; asked for one word and nothing else, it said more"
fi

printf '%s\n' "Write a file named beds.txt in this folder containing exactly the line: tomatoes, basil" > "$dir/prompt"
rm -f "$dir/work/beds.txt"
if ! trial_run; then
  fails="$fails; the command ended with an error on the file task"
elif [ ! -f "$dir/work/beds.txt" ]; then
  fails="$fails; asked to write beds.txt, it wrote no such file"
elif [ "$(tr -d '\r\n' < "$dir/work/beds.txt")" != "tomatoes, basil" ]; then
  fails="$fails; beds.txt did not hold the exact line asked for"
fi

rm -rf "$dir"
if [ -z "$fails" ]; then
  echo "pass: $model did both tasks exactly"
  exit 0
fi
echo "fail: $model${fails}"
exit 1

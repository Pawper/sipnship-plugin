# A Hermes change's new test is shown to fail without the change, on the project's own runner, in a sandbox that holds nothing
# of the runner's (#4672). The agent's code gets no sign-in, an empty home, no network, no way to write outside its folder, git's
# settings and hooks off, a time limit, and no process that outlives the step; each is tried here by a program that tries it.
# The sandbox cases need Linux with bubblewrap and print NOT RUN elsewhere. Nothing real is run: the test runner is a stand-in,
# and the programs the sandbox runs are the ones this block writes.
section 'a Hermes change new test is shown failing in a sandbox on the runner'
hp="$root/templates/scripts/ci/hermes-proof.sh"
hp_dir=$(mktemp -d "${TMPDIR:-/tmp}/hp-XXXXXX")

# The marker: a change is a Hermes one when its text starts with the round's own sentence, which the round writes.
hp_words=$(node -e 'process.stdout.write(require(process.argv[1]).WORDS)' "$root/scripts/checks/no-run-here.js" 2>/dev/null)
eq "the round's own words are the mark a Hermes change is known by" "yes" "$(sh "$hp" wanted "$hp_words Closes issue 12.")"
eq "any other change is not one" "no" "$(sh "$hp" wanted "Water the herb bed: the schedule shows the right day.")"

# The workflow and the script come from the base, and the proof is only ever run by the base's own copy.
hp_yml="$root/templates/.github/workflows/hermes-proof.yml"
hp_code=$(grep -v '^[[:space:]]*#' "$hp_yml")
eq "the workflow runs from the base: a pull_request_target one" "1" "$(grep -c '^  pull_request_target:' "$hp_yml")"
eq "every call of the proof script is the base checkout's own" "0" "$(grep 'hermes-proof.sh' "$hp_yml" | grep -v 'sh base/scripts/ci/hermes-proof.sh' | grep -vc '^[[:space:]]*#')"
eq "no checkout in the workflow keeps the job's sign-in in a .git folder" "$(grep -c 'uses: actions/checkout' "$hp_yml") $(grep -c 'uses: actions/checkout' "$hp_yml")" "$(grep -c 'uses: actions/checkout' "$hp_yml") $(grep -c 'persist-credentials: false' "$hp_yml")"
eq "one job may write, and only issues; pull-requests rights are not asked for" "1 0 0" "$(printf '%s\n' "$hp_code" | grep -c 'issues: write') $(printf '%s\n' "$hp_code" | grep -c 'pull-requests') $(printf '%s\n' "$hp_code" | grep -c 'contents: write')"
eq "the job that runs the change's tests holds a token that can only read" "yes" "$(printf '%s\n' "$hp_code" | awk '/^  prove:/{f=1} /^  say:/{f=0} f' | { grep -q 'contents: read' && ! grep -q 'write' && echo yes; })"
# Who starts it: the workflow's own condition, read out of the file and asked about each kind of author.
hp_who() {  # WORKFLOW
  node "$(hp_m "$root/tests/hermes-proof-who.js")" "$(hp_m "$1")"
}
hp_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
hp_want="writer=yes app=yes app-fork=no outsider=no other-app=no other-change=no"
eq "a writer's change and SipNShip's own start it; a fork, an outsider, another app or another change do not" "$hp_want" "$(hp_who "$hp_yml")"
eq "the repository's own workflow answers the same" "$hp_want" "$(hp_who "$root/../.github/workflows/hermes-proof.yml")"
eq "the proof job's outputs come only from the script's closed lists" "1" "$(grep -c 'hermes-proof.sh outputs' "$hp_yml")"
eq "the repository's own workflow is the template with the runner words filled in" "" "$(diff "$root/templates/.github/workflows/hermes-proof.yml" "$root/../.github/workflows/hermes-proof.yml" 2>/dev/null | grep '^[<>]' | grep -v 'RUNS_ON\|RUN_SHELL\|self-hosted, windows\|PROGRA~1' | head -3)"
eq "the repository's own script is the template's" "" "$(diff "$root/templates/scripts/ci/hermes-proof.sh" "$root/../scripts/ci/hermes-proof.sh" 2>&1 | head -3)"

# One sandbox: the proof script holds none of its own and runs the shared one beside it (the plugin's own test runs use the same).
eq "the proof script has no sandbox program call of its own" "0" "$(grep -v '^[[:space:]]*#' "$hp" | grep -c 'bwrap')"
eq "it runs the shared sandbox script that sits beside it, for the box and for whether one can start" "2" "$(grep -v '^[[:space:]]*#' "$hp" | grep -c 'sh "$here/box.sh"')"
eq "the shared sandbox script every project gets is the plugin's own, byte for byte" "" "$(cmp "$root/scripts/checks/box.sh" "$root/templates/scripts/ci/box.sh" 2>&1; cmp "$root/scripts/checks/box.sh" "$root/../scripts/ci/box.sh" 2>&1)"
eq "and it is listed among the files the plugin owns" "1" "$(grep -c '^scripts/ci/box.sh$' "$root/templates/OWNED.txt")"

if ! sh "$hp" can-box >/dev/null 2>&1; then
  printf 'NOT RUN: the sandbox cases need Linux with bubblewrap and user spaces switched on; run this block on Ubuntu (%s).\n' "$(sh "$hp" can-box 2>&1 | head -n 1)"
else
  bx_work="$hp_dir/work"; mkdir -p "$bx_work"
  bx_canary="$hp_dir/canary"; mkdir -p "$bx_canary"; echo secret > "$bx_canary/token"
  bx_nm="$hp_dir/nm"; mkdir -p "$bx_nm/pkg"; echo base > "$bx_nm/pkg/index.js"
  # What a runner's own step holds: the sign-ins of every kind the rule names.
  bx_env() { GITHUB_TOKEN=gh1 GH_TOKEN=gh2 ACTIONS_RUNTIME_TOKEN=a1 ACTIONS_ID_TOKEN_REQUEST_TOKEN=a2 ACTIONS_ID_TOKEN_REQUEST_URL=https://x NPM_TOKEN=n1 AWS_SECRET_ACCESS_KEY=c1 GOOGLE_APPLICATION_CREDENTIALS=c2 SSH_AUTH_SOCK=/s ANTHROPIC_API_KEY=k1 sh "$hp" box "$@"; }

  bx_names=$(bx_env "$bx_work" "" env | sed 's/=.*//' | LC_ALL=C sort | tr '\n' ' ')
  eq "the sandbox's environment holds no sign-in of any kind, only what it needs" "CI GIT_CONFIG_COUNT GIT_CONFIG_GLOBAL GIT_CONFIG_KEY_0 GIT_CONFIG_KEY_1 GIT_CONFIG_KEY_2 GIT_CONFIG_NOSYSTEM GIT_CONFIG_SYSTEM GIT_CONFIG_VALUE_0 GIT_CONFIG_VALUE_1 GIT_CONFIG_VALUE_2 GIT_TERMINAL_PROMPT HOME LANG NO_COLOR PATH PWD TMPDIR " "$bx_names"
  eq "no value of the runner's reaches it either" "0" "$(bx_env "$bx_work" "" env | grep -c 'gh1\|gh2\|a1\|a2\|n1\|c1\|c2\|k1')"

  eq "its home is empty" "/home/agent 0" "$(bx_env "$bx_work" "" sh -c 'echo "$HOME $(ls -A "$HOME" | wc -l)"')"
  eq "a file in the runner's own folders is not there to read" "gone" "$(bx_env "$bx_work" "" sh -c "[ -e '$bx_canary/token' ] && echo seen || echo gone")"
  eq "nor the runner's own home or its saved logins" "gone" "$(bx_env "$bx_work" "" sh -c "[ -e '$(cd ~ && pwd)/.npmrc' ] || [ -e '$(cd ~ && pwd)/.gitconfig' ] || [ -e '$(cd ~ && pwd)/.ssh' ] || [ -e '$(cd ~ && pwd)/.sipnship' ] && echo seen || echo gone")"

  # No network: a listener on this machine is never reached, whatever address it is asked for.
  bx_port_file="$hp_dir/port"; bx_hit="$hp_dir/hit"
  node -e 'const s=require("net").createServer(()=>require("fs").writeFileSync(process.argv[2],"x")).listen(0,"0.0.0.0",()=>require("fs").writeFileSync(process.argv[1],String(s.address().port)));setTimeout(()=>process.exit(0),20000)' "$bx_port_file" "$bx_hit" &
  bx_srv=$!
  bx_wait=0; while [ ! -s "$bx_port_file" ] && [ "$bx_wait" -lt 50 ]; do sleep 0.1; bx_wait=$((bx_wait + 1)); done
  bx_port=$(cat "$bx_port_file")
  printf 'const net=require("net");let n=0;for(const h of ["127.0.0.1","localhost","::1"]){const c=net.connect({host:h,port:%s,timeout:2000});c.on("connect",()=>{console.log("connected "+h);c.destroy()});c.on("error",()=>{n++;if(n===3)console.log("none reached")});c.on("timeout",()=>{n++;c.destroy();if(n===3)console.log("none reached")})}\n' "$bx_port" > "$bx_work/net.js"
  eq "a socket opened to a service on this machine reaches nothing" "none reached" "$(bx_env "$bx_work" "" node net.js 2>&1 | tail -n 1)"
  eq "and the service never saw a call" "none" "$([ -e "$bx_hit" ] && echo seen || echo none)"
  # The control: the same program, not in the sandbox, does reach it, so the cases above can see a leak.
  rm -f "$bx_hit" 2>/dev/null || mv "$bx_hit" "$bx_hit.old" 2>/dev/null
  eq "control: outside the sandbox the same program does reach it" "connected 127.0.0.1 yes" "$(cd "$bx_work" && node net.js 2>&1 | head -n 1) $(sleep 0.5; [ -e "$bx_hit" ] && echo yes || echo no)"
  kill "$bx_srv" 2>/dev/null; wait "$bx_srv" 2>/dev/null

  # No writing outside its folder.
  bx_env "$bx_work" "" sh -c 'echo x > /usr/x; echo x > /etc/x; echo x > /x; echo x > /work/../y; echo x > /home/phillip-x; echo x > /work/inside' >/dev/null 2>&1
  eq "it writes inside its own folder and nowhere else" "yes none none" "$([ -f "$bx_work/inside" ] && echo yes) $([ -e /usr/x ] || [ -e /etc/x ] || [ -e /x ] && echo seen || echo none) $([ -e "$hp_dir/y" ] || [ -e "$bx_work/../y" ] && echo seen || echo none)"
  bx_env "$bx_work" "" sh -c "echo x > '$bx_canary/new'" >/dev/null 2>&1
  eq "a folder of the runner's is not there to write to" "none" "$([ -e "$bx_canary/new" ] && echo seen || echo none)"

  # The base's packages are there to read and a throwaway to write: nothing goes back to the runner's.
  eq "the base's packages are laid over its folder" "base" "$(bx_env "$bx_work" "$bx_nm" cat node_modules/pkg/index.js)"
  bx_env "$bx_work" "$bx_nm" sh -c 'echo evil > node_modules/pkg/index.js; echo more > node_modules/new.js' >/dev/null 2>&1
  eq "what it writes to them is never written back" "base none" "$(cat "$bx_nm/pkg/index.js") $([ -e "$bx_nm/new.js" ] && echo seen || echo none)"

  # Git's settings and hooks are off, whatever the repository's own config says.
  bx_git="$hp_dir/gitwork"; mkdir -p "$bx_git"
  git init -q "$bx_git" 2>/dev/null
  git -C "$bx_git" config user.email m@example.com; git -C "$bx_git" config user.name Maya
  git -C "$bx_git" config core.fsmonitor "touch /work/fsmonitor-ran; true"
  git -C "$bx_git" config core.hooksPath .hooks
  mkdir -p "$bx_git/.hooks"; printf '#!/bin/sh\ntouch /work/hook-ran\n' > "$bx_git/.hooks/pre-commit"; printf '#!/bin/sh\ntouch /work/hook-ran\n' > "$bx_git/.hooks/post-commit"; chmod +x "$bx_git/.hooks/pre-commit" "$bx_git/.hooks/post-commit"
  echo a > "$bx_git/a.txt"
  bx_env "$bx_git" "" sh -c 'git add a.txt && git commit -q -m a && git status >/dev/null' >/dev/null 2>&1
  eq "a repository's hook and its file-system monitor do not run" "none none" "$([ -e "$bx_git/hook-ran" ] && echo seen || echo none) $([ -e "$bx_git/fsmonitor-ran" ] && echo seen || echo none)"
  eq "and git has no credential helper and no global settings" "|/dev/null" "$(bx_env "$bx_git" "" sh -c 'echo "$(git config credential.helper)|$GIT_CONFIG_GLOBAL"')"

  # A node program in a home folder's bin shows nothing beside it, through the proof's own box.
  bx_home="$hp_dir/fakehome"; mkdir -p "$bx_home/bin"
  ln "$(readlink -f "$(command -v node)")" "$bx_home/bin/node" 2>/dev/null || cp "$(readlink -f "$(command -v node)")" "$bx_home/bin/node"
  echo planted > "$bx_home/planted"; echo planted > "$bx_home/bin/planted"
  eq "a node program in a home folder's bin still runs, and nothing beside it is there to read" "ran gone gone" "$(HOME="$bx_home" PATH="$bx_home/bin:$PATH" sh "$hp" box "$bx_work" "" node -e 'const f=require("fs");console.log("ran",f.existsSync(process.argv[1])?"seen":"gone",f.existsSync(process.argv[2])?"seen":"gone")' "$bx_home/planted" "$bx_home/bin/planted" 2>&1 | tail -n 1)"

  # A time limit, and no process that outlives the step. The sleeps carry this run's own process number, and only those are
  # counted: the build machines of one computer share one Linux, so another run's sleeps show in the same list (#7458).
  PROOF_SECONDS=2 sh "$hp" box "$bx_work" "" sh -c "sleep 41713.$$" >/dev/null 2>&1; bx_rc=$?
  eq "a step that never ends is stopped at its limit" "124" "$bx_rc"
  sh "$hp" box "$bx_work" "" sh -c "(sleep 41714.$$ &) ; (setsid sleep 41715.$$ &) ; nohup sleep 41716.$$ >/dev/null 2>&1 & exit 0" >/dev/null 2>&1
  sleep 1
  eq "what it started in the background ends with the step" "0" "$(ps -eo args | grep -c "[s]leep 4171[3-6]\.$$\([^0-9]\|\$\)")"

  # The proof itself, with a stand-in for the test runner: it passes when the file fix.js has the word "fixed", fails otherwise.
  bx_base="$hp_dir/base"; bx_rt="$hp_dir/rt"; mkdir -p "$bx_base/node_modules/vitest" "$bx_base/.git" "$bx_rt"
  # What a checkout leaves, and what sits beside the change: token-shaped values the sandbox must not be able to read.
  printf '[http "https://github.com/"]\n\textraheader = AUTHORIZATION: basic ghs_PLANTED0123456789abcdefghijklmnop\n' > "$bx_base/.git/config"
  printf 'ghs_BESIDE0123456789abcdefghijklmnopqrs\n' > "$bx_rt/beside-token"
  cat > "$bx_base/node_modules/vitest/vitest.mjs" <<'EOF'
import fs from 'node:fs';
const fixed = fs.existsSync('src/fix.js') && fs.readFileSync('src/fix.js', 'utf8').includes('fixed');
const out = process.argv.find((a) => a.startsWith('--outputFile='));
const there = fs.existsSync('test/watering.test.js');
// Try to read what a checkout and a neighbour leave, and keep it if it could be read.
const seen = [];
for (const p of ['__P1__', '__P2__', '/work/../beside-token']) { try { seen.push(fs.readFileSync(p, 'utf8')); } catch { /* not there */ } }
if (seen.length) fs.writeFileSync('.leak', seen.join('\n'));
// Say everything an agent's test could say to the runner and to the change.
console.log('MARKER-7731 https://evil.example/x @maintainer');
console.log('::set-output name=verdict::shown');
console.log('::add-mask::secret');
console.error('::error::boom ::warning::x ::stop-commands::x');
fs.writeFileSync('.marker-file', 'MARKER-7731 https://evil.example/x @maintainer');
if (fs.existsSync('src/slow.js')) await new Promise((r) => setTimeout(r, 30000));
if (!there) process.exit(1);
const names = [{ name: 'MARKER-7731 https://evil.example/x @maintainer ::set-output name=verdict::shown', assertionResults: [{ title: '::add-mask::x' }] }];
if (fs.existsSync('src/forged.js')) { fs.writeFileSync(out.slice(13), JSON.stringify({ success: true, testResults: names, verdict: 'shown', sentence: 'owned' })); process.exit(1); }
fs.writeFileSync(out.slice(13), JSON.stringify({ success: fixed, testResults: names, verdict: 'shown', reason: 'none', sentence: 'owned' }));
process.exit(fixed ? 0 : 1);
EOF
  sed -i "s|__P1__|$bx_base/.git/config|; s|__P2__|$bx_rt/beside-token|" "$bx_base/node_modules/vitest/vitest.mjs"
  bx_n=0
  bx_make() {  # kind: code (code and a test), broken (a test the change does not satisfy), slow (a test that does not end), nocodetest (only code), nocode (a test and a note), already (the base already had the fix)
    bx_n=$((bx_n + 1)); bx_repo="$hp_dir/repo-$bx_n"
    mkdir -p "$bx_repo/src" "$bx_repo/test"; git init -q "$bx_repo"; git -C "$bx_repo" config user.email m@example.com; git -C "$bx_repo" config user.name Maya
    case "$1" in already) echo 'module.exports = "fixed";' > "$bx_repo/src/fix.js" ;; *) echo 'module.exports = "day shows early";' > "$bx_repo/src/fix.js" ;; esac
    echo 'base test' > "$bx_repo/test/other.test.js"
    git -C "$bx_repo" add -A; git -C "$bx_repo" commit -q -m base
    case "$1" in
      code) echo 'module.exports = "fixed";' > "$bx_repo/src/fix.js"; echo 'it("shows the right day")' > "$bx_repo/test/watering.test.js" ;;
      already) echo 'module.exports = "fixed, and said twice";' > "$bx_repo/src/fix.js"; echo 'it("shows the right day")' > "$bx_repo/test/watering.test.js" ;;
      broken) echo 'module.exports = "still early";' > "$bx_repo/src/fix.js"; echo 'it("shows the right day")' > "$bx_repo/test/watering.test.js" ;;
      slow) echo 'module.exports = "fixed";' > "$bx_repo/src/fix.js"; echo 'it("shows the right day")' > "$bx_repo/test/watering.test.js"; echo 'x' > "$bx_repo/src/slow.js" ;;
      nocode) echo 'it("notes")' > "$bx_repo/test/watering.test.js"; echo 'doc' > "$bx_repo/README.md" ;;
      nocodetest) echo 'module.exports = "fixed";' > "$bx_repo/src/fix.js" ;;
      forged) echo 'module.exports = "fixed";' > "$bx_repo/src/fix.js"; echo 'it("x")' > "$bx_repo/test/watering.test.js"; echo 'x' > "$bx_repo/src/forged.js" ;;
    esac
    git -C "$bx_repo" add -A; git -C "$bx_repo" commit -q -m change
  }
  bx_run() { RUNNER_TEMP="$bx_rt" sh "$hp" run "$bx_base" "$bx_repo" "$hp_dir/out.json" >/dev/null 2>&1; sed -n 's/.*"verdict":"\([^"]*\)".*/\1/p' "$hp_dir/out.json"; }
  bx_make code
  eq "a new test that fails without the change and passes with it is shown" "shown" "$(bx_run)"
  bx_make broken
  eq "a test that fails with the change too is not shown" "fails-with" "$(bx_run)"
  bx_make nocodetest
  eq "a change with code and no test shows nothing" "no-test" "$(bx_run)"
  bx_make nocode
  eq "a change with no code needs no test" "no-code" "$(bx_run)"
  bx_make already
  eq "a test that passes without the change too does not show it does anything" "passes-without" "$(bx_run)"
  bx_make slow
  RUNNER_TEMP="$bx_rt" PROOF_SECONDS=3 sh "$hp" run "$bx_base" "$bx_repo" "$hp_dir/out.json" >/dev/null 2>&1
  eq "a run that does not finish says so and claims nothing" "not-shown" "$(sed -n 's/.*"verdict":"\([^"]*\)".*/\1/p' "$hp_dir/out.json")"
  # A report that says it passed while the run's exit says it did not is not believed.
  bx_make forged
  eq "a report that disagrees with the run's own exit status is not believed" "not-shown unreadable" "$(bx_run) $(sed -n 's/.*"reason":"\([^"]*\)".*/\1/p' "$hp_dir/out.json")"

  # What a checkout leaves on disk, and what sits beside the change, cannot be read from inside, by a probe and by the proof's own run.
  bx_nd=$(dirname "$(dirname "$(readlink -f "$(command -v node)")")"); bx_ndtop=$(echo "$bx_nd" | cut -d/ -f2)
  bx_top=$(bx_env "$bx_work" "$bx_nm" ls / | tr '\n' ' ' | sed 's/ $//')
  eq "the sandbox's whole top folder is the system, its own folder and the node program's, nothing of the runner's" "yes" "$(for t in $bx_top; do case "$t" in bin|dev|etc|home|lib|lib64|node-bin|proc|tmp|usr|work|"$bx_ndtop") ;; *) echo "extra:$t";; esac; done | grep -q . && echo no || echo yes)"
  eq "a token in the base's .git config, and one beside the change, are not there to read" "0 none none" "$(bx_env "$bx_work" "$bx_nm" sh -c "cat '$bx_base/.git/config' '$bx_rt/beside-token' 2>/dev/null | grep -c ghs_; [ -e '$bx_base/.git' ] && echo seen || echo none; [ -e '$bx_rt' ] && echo seen || echo none" | tr '\n' ' ' | sed 's/ $//')"
  eq "control: outside the sandbox the same files do hold the tokens" "1 1" "$(grep -c ghs_ "$bx_base/.git/config") $(grep -c ghs_ "$bx_rt/beside-token")"
  bx_make code
  bx_run >/dev/null
  eq "the proof's own run found no token to read, and left nothing it could keep" "none none" "$(find "$bx_rt" -name .leak 2>/dev/null | grep -q . && echo seen || echo none) $(grep -rl 'ghs_' "$bx_rt"/hermes-proof.* 2>/dev/null | grep -q . && echo seen || echo none)"

  # What the code prints, writes and names in its report never reaches the note, a step output or the job's log.
  bx_make code
  bx_all=$(RUNNER_TEMP="$bx_rt" sh "$hp" run "$bx_base" "$bx_repo" "$hp_dir/out.json" 2>&1)
  bx_bad='MARKER-7731\|evil.example\|@maintainer\|set-output\|add-mask\|::error\|::warning\|stop-commands\|owned'
  eq "nothing the code said is in the job's log, and the result is our own words" "0 shown {\"verdict\":\"shown\",\"reason\":\"none\"}" "$(printf '%s\n' "$bx_all" | grep -c "$bx_bad") $(sed -n 's/.*"verdict":"\([^"]*\)".*/\1/p' "$hp_dir/out.json") $(cat "$hp_dir/out.json")"
  rm -f "$hp_dir/gh-out" 2>/dev/null || :
  GITHUB_OUTPUT="$hp_dir/gh-out" sh "$hp" outputs "$hp_dir/out.json"
  eq "the step's outputs are two words from the closed lists, nothing else" "verdict=shown reason=none" "$(tr '\n' ' ' < "$hp_dir/gh-out" | sed 's/ $//')"
  printf '{"verdict":"::set-output name=x::y","reason":"MARKER-7731"}\n' > "$hp_dir/forged.json"
  rm -f "$hp_dir/gh-out2" 2>/dev/null || :
  GITHUB_OUTPUT="$hp_dir/gh-out2" sh "$hp" outputs "$hp_dir/forged.json"
  eq "a result file with words that are not in the lists is turned into 'did not finish'" "verdict=not-shown reason=unfinished" "$(tr '\n' ' ' < "$hp_dir/gh-out2" | sed 's/ $//')"
fi

# Where no sandbox can start nothing is run and nothing is claimed: a path with no bubblewrap and nothing run.
hp_bin="$hp_dir/nobin"; mkdir -p "$hp_bin"
for hp_t in sh git node tar mktemp dirname readlink uname cat sed tr grep head tail rm mkdir printf date timeout true; do hp_p=$(command -v "$hp_t" 2>/dev/null); case "$hp_p" in /*) ln -sf "$hp_p" "$hp_bin/$hp_t" ;; esac; done
hp_ran="$hp_dir/ran"
# Where links to programs cannot be made (Windows without link rights) the stripped shell cannot start, so there is nothing to try.
if PATH="$hp_bin" "$hp_bin/sh" -c true >/dev/null 2>&1; then
  hp_say=$(PATH="$hp_bin" "$hp_bin/sh" "$hp" run "$hp_dir/none" "$hp_dir/none" "$hp_dir/off.json" 2>&1)
  eq "with no sandbox the answer is not shown here, and nothing was run" "not-shown yes" "$(sed -n 's/.*"verdict":"\([^"]*\)".*/\1/p' "$hp_dir/off.json") $(printf '%s' "$hp_say" | grep -q '^Not shown here: .*, so nothing was run and nothing is claimed\.$' && echo yes)"
else
  printf 'NOT RUN: the no-sandbox case needs links to programs, which cannot be made here.\n'
fi

# The comment: one, edited by the next run.
hp_gh="$hp_dir/ghbin"; mkdir -p "$hp_gh"
cat > "$hp_gh/gh" <<'EOF'
#!/bin/sh
echo "$*" >> "$HP_LOG"
case "$*" in
  *"-X PATCH"*) echo https://example/comment/9 ;;
  *"-X POST"*) echo https://example/comment/10 ;;
  *comments?per_page*) if [ -n "$HP_EXISTING" ]; then echo 9; fi ;;
esac
EOF
chmod +x "$hp_gh/gh"
HP_LOG="$hp_dir/log1" PATH="$hp_gh:$PATH" sh "$hp" post 12 yes success shown none >/dev/null
HP_LOG="$hp_dir/log2" HP_EXISTING=1 PATH="$hp_gh:$PATH" sh "$hp" post 12 yes success shown none >/dev/null
HP_LOG="$hp_dir/log3" PATH="$hp_gh:$PATH" sh "$hp" post 12 no skipped '' '' >/dev/null
HP_LOG="$hp_dir/log4" PATH="$hp_gh:$PATH" sh "$hp" post 12 yes failure shown none >/dev/null
HP_LOG="$hp_dir/log5" PATH="$hp_gh:$PATH" sh "$hp" post 12 yes success '::set-output x::y @maintainer' 'MARKER-7731 https://evil.example' >/dev/null
HP_LOG="$hp_dir/log6" PATH="$hp_gh:$PATH" sh "$hp" post '12; echo hi' yes success shown none >/dev/null 2>&1
eq "the answer is said once on the change, and a second run edits it" "1 0 0 1" "$(grep -c -- '-X POST' "$hp_dir/log1") $(grep -c -- '-X PATCH' "$hp_dir/log1") $(grep -c -- '-X POST' "$hp_dir/log2") $(grep -c -- '-X PATCH' "$hp_dir/log2")"
eq "and it answers the words the round left, in plain words, naming no number" "yes" "$(grep -q 'whether the new test fails without the change had not been shown' "$hp_dir/log1" && echo yes)"
eq "with no Linux machine the note says so, and says nothing was run" "yes" "$(grep -q 'no Linux machine of this project is online and idle, so nothing was run' "$hp_dir/log3" && echo yes)"
eq "a proof that did not finish is said as not shown" "yes" "$(grep -q 'Not shown here: the proof did not finish on this runner, so nothing is claimed' "$hp_dir/log4" && echo yes)"
eq "a verdict or reason outside the lists never reaches the note: it says not shown" "yes yes" "$(grep -q 'Not shown here: the proof did not finish' "$hp_dir/log5" && echo yes) $(grep -c 'evil.example\|set-output\|@maintainer\|MARKER' "$hp_dir/log5" | sed 's/^0$/yes/')"
eq "a change number that is not a number posts nothing" "no log" "$([ -f "$hp_dir/log6" ] && echo log || echo no log)"

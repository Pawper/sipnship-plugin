#!/bin/sh
# Shows, on the project's own runner, that a Hermes agent's new test fails without its change (spec 039, "Showing the new test
# fails without the change", #4672). A Hermes change is not tested on the builder's computer, so the one thing its words could
# not say is whether its new test fails without the change; this answers it where the project's checks run, in a sandbox.
#
#   hermes-proof.sh wanted PR_TEXT         yes when the change's text is a Hermes round's (its own sentence), else no
#   hermes-proof.sh can-box                says nothing and returns 0 when a sandbox can start here; else says why and returns 1
#   hermes-proof.sh run BASE CHANGE OUT    BASE: a trusted checkout of the base, its packages installed. CHANGE: a checkout of the
#                                          merge commit (HEAD^1 is the base, HEAD the change). Writes OUT, one line of JSON made
#                                          here and never by the sandbox: {"verdict":V,"reason":R}, V and R from the closed lists below.
#   hermes-proof.sh outputs OUT            puts verdict and reason on the step's outputs, only if each is in its closed list
#   hermes-proof.sh box WORK NM CMD ARGS   runs CMD in the shared sandbox (box.sh) with WORK as its only writable folder (the tests use it)
#   hermes-proof.sh post PR LINUX PROVE V R  says the answer on the change, once: a second run edits its comment, never adds one
#
# What the sandbox can say: nothing. Its output goes to files nobody reads into a word we say. The sentence on the change is
# chosen from the fixed words below by two closed lists, a verdict and a reason, which our own code sets from exit statuses and
# from one boolean in the report; no test name, message or output of the agent's code is ever echoed, written to the change, put
# on a step output or printed to the job's log (where a line starting "::" would be a command to the runner).
#
# Everything an agent wrote runs only inside `box`, never on the runner's own account, and `box` is the shared sandbox script
# beside this file (box.sh, the one the plugin's own test runs use: one implementation, so a fix to it is a fix to both). What it
# lets the code see is written at the top of box.sh and is not repeated here; in short: the system read-only, the one folder the
# step made of the change's files, the base's packages as a throwaway overlay, and the node program (its own install folder only
# when that is one, else the program file alone, never a home folder); no sign-in in its environment, no network, no writing
# outside its folder, git's settings and hooks off, one time limit (PROOF_SECONDS, 420), and nothing that outlives the step.
# Where no sandbox can start (not Linux, no bubblewrap, user namespaces off), the answer is "not shown here": nothing is run, and
# nothing is claimed. A change's own scripts are never used: this file, box.sh and the workflow come from the base checkout.

here=$(cd "$(dirname "$0")" && pwd)

MARK='<!-- sipnship-hermes-proof -->'
# The sentence plugin/scripts/checks/no-run-here.js (WORDS) puts at the start of every Hermes change's text; a test holds them together.
HERMES_SENTENCE='A Hermes agent wrote this; its tests have not been run on this computer'
TESTRE='\.(test|spec)\.[cm]?[jt]sx?$'
SUPPORTRE='(^|/)(test|tests)/'
CODERE='\.(ts|tsx|js|jsx|mjs|cjs)$'
# The closed lists: the only words a result can be made of.
VERDICTS=' shown passes-without fails-with no-test no-code not-shown '
REASONS=' none no-machine not-linux no-sandbox no-timeout cannot-start no-runner no-base no-place unpack timeout unreadable unfinished '

wanted() { case "$1" in *"$HERMES_SENTENCE"*) echo yes ;; *) echo no ;; esac; }

in_list() { case "$2" in *' '"$1"' '*) return 0 ;; esac; return 1; }  # WORD LIST

# The plain words for a reason.
reason_words() {
  case "$1" in
    no-machine) echo "no Linux machine of this project is online and idle" ;;
    not-linux) echo "this runner is not a Linux one" ;;
    no-sandbox) echo "no sandbox program is installed on this runner" ;;
    no-timeout) echo "this runner has no way to limit the time" ;;
    cannot-start) echo "the sandbox cannot start on this runner" ;;
    no-runner) echo "the project's test runner is not installed on this runner" ;;
    no-base) echo "the change could not be told from the project's main" ;;
    no-place) echo "no place to work could be made" ;;
    unpack) echo "the change could not be unpacked" ;;
    timeout) echo "the tests did not finish in the time allowed" ;;
    unreadable) echo "the tests did not give a result that can be read" ;;
    *) echo "the proof did not finish on this runner" ;;
  esac
}

# The sentence for a verdict and a reason, only ever from these words.
sentence() {
  case "$1" in
    shown) echo "Shown on the project's own runner: the new test passes with this change and fails without it. It ran in a sandbox with no network, no sign-in and an empty home." ;;
    passes-without) echo "The new test passes without the change too, so it does not show that the change does anything." ;;
    fails-with) echo "The change's own tests do not pass with the change, so nothing is shown." ;;
    no-test) echo "The change adds no test, so there is nothing to show." ;;
    no-code) echo "No code changed, so no new test is needed." ;;
    *) case "$2" in
         timeout|unreadable|unfinished) echo "Not shown here: $(reason_words "$2"), so nothing is claimed." ;;
         *) echo "Not shown here: $(reason_words "$2"), so nothing was run and nothing is claimed." ;;
       esac ;;
  esac
}

# Says why a sandbox cannot start here (a reason from the list), and returns 1; says nothing and returns 0 when one can.
can_box() {
  if [ -n "${PROOF_WHY:-}" ]; then
    if in_list "$PROOF_WHY" "$REASONS"; then echo "$PROOF_WHY"; else echo unfinished; fi
    return 1
  fi
  sh "$here/box.sh" can-box
}

# box WORK NM CMD ARGS: CMD in the sandbox, in /work (WORK), with NM's packages laid over /work/node_modules when NM is given.
box() { sh "$here/box.sh" box "$@"; }

# finish OUT VERDICT REASON: the result, made here from the closed lists, and its sentence said to the log.
finish() {
  printf '{"verdict":"%s","reason":"%s"}\n' "$2" "$3" > "$1"
  sentence "$2" "$3"
}

# Whether the report the sandbox wrote says its run passed: only the one boolean is read, and nothing else of it is kept.
report_state() {  # REPORT EXIT_STATUS -> pass, fail or none
  [ -f "$1" ] || { echo none; return 0; }
  rs=$(node -e 'try{const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.stdout.write(r&&r.success===true?"pass":(r&&r.success===false?"fail":"none"))}catch{process.stdout.write("none")}' "$1" 2>/dev/null) || rs=none
  # The report and the exit status must agree, or neither is believed.
  case "$rs:$2" in pass:0) echo pass ;; fail:0) echo none ;; fail:*) echo fail ;; *) echo none ;; esac
}

# git on the change's folder: no system or global settings, no hooks, no monitor, no outside diff or text conversion.
cg() {
  cg_dir=$1; shift
  GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git -C "$cg_dir" -c core.hooksPath=/dev/null -c core.fsmonitor=false -c core.pager=cat "$@"
}

run() {  # BASE CHANGE OUT
  r_base=$1; r_change=$2; r_out=$3
  if r_why=$(can_box); then :; else finish "$r_out" not-shown "$r_why"; return 0; fi
  [ -f "$r_base/node_modules/vitest/vitest.mjs" ] || { finish "$r_out" not-shown no-runner; return 0; }
  cg "$r_change" rev-parse --verify -q HEAD^1 >/dev/null 2>&1 || { finish "$r_out" not-shown no-base; return 0; }
  r_files=$(cg "$r_change" diff --name-only --no-renames --no-ext-diff --no-textconv HEAD^1 HEAD | tr -d '\r')
  r_tests=$(printf '%s\n' "$r_files" | grep -E "$TESTRE" | while IFS= read -r f; do cg "$r_change" cat-file -e "HEAD:$f" 2>/dev/null && printf '%s\n' "$f"; done)
  r_code=$(printf '%s\n' "$r_files" | grep -E "$CODERE" | grep -vE "$TESTRE" | grep -vE "$SUPPORTRE")
  if [ -z "$r_code" ]; then finish "$r_out" no-code none; return 0; fi
  if [ -z "$r_tests" ]; then finish "$r_out" no-test none; return 0; fi
  r_tmp=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hermes-proof.XXXXXX") || { finish "$r_out" not-shown no-place; return 0; }
  trap 'rm -rf "$r_tmp"' EXIT  # run is the last thing this process does
  mkdir -p "$r_tmp/with" "$r_tmp/without"
  # With: the change as it stands. Without: the project's main, and then the change's tests and what travels with them put back.
  cg "$r_change" archive HEAD | tar -x --no-same-owner -C "$r_tmp/with" || { finish "$r_out" not-shown unpack; return 0; }
  cg "$r_change" archive HEAD^1 | tar -x --no-same-owner -C "$r_tmp/without" || { finish "$r_out" not-shown unpack; return 0; }
  printf '%s\n' "$r_files" | grep -E "$TESTRE|$SUPPORTRE" | while IFS= read -r f; do
    cg "$r_change" cat-file -e "HEAD:$f" 2>/dev/null || continue
    mkdir -p "$r_tmp/without/$(dirname "$f")"
    cg "$r_change" show "HEAD:$f" > "$r_tmp/without/$f"
  done
  r_old_ifs=$IFS; IFS='
'
  set -- $r_tests
  IFS=$r_old_ifs
  r_rc_with=0; r_rc_without=0
  # What the sandbox prints goes to files and is never read into anything we say.
  box "$r_tmp/with" "$r_base/node_modules" node node_modules/vitest/vitest.mjs run --reporter=json --outputFile=.hermes-proof.json "$@" > "$r_tmp/with.log" 2>&1 || r_rc_with=$?
  box "$r_tmp/without" "$r_base/node_modules" node node_modules/vitest/vitest.mjs run --reporter=json --outputFile=.hermes-proof.json "$@" > "$r_tmp/without.log" 2>&1 || r_rc_without=$?
  case "$r_rc_with:$r_rc_without" in 124:*|137:*|*:124|*:137) finish "$r_out" not-shown timeout; return 0 ;; esac
  r_with=$(report_state "$r_tmp/with/.hermes-proof.json" "$r_rc_with"); r_without=$(report_state "$r_tmp/without/.hermes-proof.json" "$r_rc_without")
  if [ "$r_with" = none ] || [ "$r_without" = none ]; then finish "$r_out" not-shown unreadable; return 0; fi
  if [ "$r_with" != pass ]; then finish "$r_out" fails-with none; return 0; fi
  if [ "$r_without" = pass ]; then finish "$r_out" passes-without none; return 0; fi
  finish "$r_out" shown none
}

# outputs OUT: the verdict and the reason, each only if it is in its closed list, on the step's outputs.
outputs() {
  o_v=$(sed -n 's/.*"verdict":"\([a-z-]*\)".*/\1/p' "$1" 2>/dev/null | head -n 1)
  o_r=$(sed -n 's/.*"reason":"\([a-z-]*\)".*/\1/p' "$1" 2>/dev/null | head -n 1)
  in_list "$o_v" "$VERDICTS" || { o_v=not-shown; o_r=unfinished; }
  in_list "$o_r" "$REASONS" || o_r=unfinished
  printf 'verdict=%s\nreason=%s\n' "$o_v" "$o_r" >> "${GITHUB_OUTPUT:-/dev/stdout}"
}

# post PR LINUX PROVE VERDICT REASON: the one note, from our own words. LINUX is the look's answer, PROVE the proof job's result.
post() {
  p_pr=$1; p_linux=$2; p_prove=$3; p_v=$4; p_r=$5
  case "$p_pr" in ''|*[!0-9]*) echo "Not a change number." >&2; return 1 ;; esac
  if [ "$p_linux" != yes ]; then p_v=not-shown; p_r=no-machine
  elif [ "$p_prove" != success ]; then p_v=not-shown; p_r=unfinished; fi
  in_list "$p_v" "$VERDICTS" || { p_v=not-shown; p_r=unfinished; }
  in_list "$p_r" "$REASONS" || p_r=unfinished
  p_body="$MARK
Earlier it said that whether the new test fails without the change had not been shown. This answers it. $(sentence "$p_v" "$p_r")"
  p_id=$(gh api "repos/{owner}/{repo}/issues/$p_pr/comments?per_page=100" --jq "[.[] | select(.body | contains(\"$MARK\"))][0].id // empty" 2>/dev/null | tr -d '\r')
  if [ -n "$p_id" ]; then
    gh api -X PATCH "repos/{owner}/{repo}/issues/comments/$p_id" -f body="$p_body" --jq .html_url
  else
    gh api -X POST "repos/{owner}/{repo}/issues/$p_pr/comments" -f body="$p_body" --jq .html_url
  fi
}

cmd=$1; [ $# -eq 0 ] || shift
case "$cmd" in
  wanted) wanted "$1" ;;
  can-box) can_box ;;
  box) box "$@" ;;
  run) run "$@" ;;
  outputs) outputs "$@" ;;
  post) post "$@" ;;
  *) echo "usage: hermes-proof.sh wanted|can-box|run|outputs|box|post ..." >&2; exit 2 ;;
esac

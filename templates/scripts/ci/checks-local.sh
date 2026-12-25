#!/bin/sh
# The quick checks: the steps of the "checks" job in .github/workflows/ci.yml
# that run a project script, read from ci.yml, run side by side; one list for
# before a push (the hook) and the checks job itself (--ci), so they never drift.
# Usage: sh scripts/ci/checks-local.sh [--ci | --list] [BASE [HEAD]]   (BASE:
# where HEAD left origin/main, no fetch). --list: "side-by-side NAME" a step,
# "own-step NAME" for one CI leaves to its own step, "not-run NAME (why)".
# Before a push: body readers read .scratch/body.md (CHECKS_LOCAL_BODY), else
# the open pull request over REST unless CHECKS_LOCAL_OFFLINE=1, else run on an
# empty body. The size check runs first and alone, and its failure ends the
# run; the rest give up after CHECKS_LOCAL_SECONDS (300, or a settings file's; see
# checks-local-lib.sh), named apart, and the run exits 3, not checked; whatever
# the allowance says, it ends by itself inside the push guard's own limit. Exit 0
# passed, 1 one failed.
# In CI: every step at once, each waited for (time is a cost, never a gate);
# the body read once (PR_NUMBER); each result kept by check-log.sh in
# CHECKS_DONE, so each "Fail when ..." step shows it under its own name without
# running it again. Each check sees only its own step's settings. Left to its
# own step: one marked "# In order:" (it installs the packages), one whose
# settings this step does not carry the same (its env, the job's, a run block
# doing more than its check, a working-directory or shell), one not keeping
# its result through check-log.sh, a body reader with no body. Exit 0 always.
mode=local
case "${1:-}" in --ci|--list) mode=${1#--}; shift ;; esac
top=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "checks-local: not inside a git repository." >&2; exit 1; }
# Never itself again in the same repository: a parser that read its own step as
# a check would start copies without end.
[ "${CHECKS_LOCAL_RUNNING:-}" != "$top" ] || { echo "checks-local: already running here; not started a second time."; exit 0; }
export CHECKS_LOCAL_RUNNING="$top"
cd "$top" || exit 1
wf=.github/workflows/ci.yml
[ -f "$wf" ] || { echo "checks-local: no $wf here; nothing to run."; exit 0; }
start=$(date +%s)
tmo=; ! command -v timeout >/dev/null 2>&1 || tmo="timeout 20"
head=${2:-HEAD}
head=$(git rev-parse --verify -q "$head^{commit}") || { echo "checks-local: cannot read the commit $2." >&2; exit 1; }
if [ -n "${1:-}" ]; then base=$1
else
  base=""
  for ref in origin/main origin/master main master; do
    git rev-parse -q --verify "$ref" >/dev/null 2>&1 || continue
    base=$(git merge-base "$ref" "$head" 2>/dev/null) && break
  done
  [ -n "$base" ] || base="$head~1"
fi
# The pull request's title and body, when one can be read.
body_file=${CHECKS_LOCAL_BODY:-.scratch/body.md}
body_from=""
if [ "$mode" = ci ]; then
  CHECKS_DONE=${CHECKS_DONE:-${RUNNER_TEMP:-$top/.scratch}/checks-done}
  mkdir -p "$CHECKS_DONE" && export CHECKS_DONE || exit 0
  # Kept for pr-text.sh, so the steps after this one read the same body.
  if [ -n "${PR_NUMBER:-}" ] && pr_text=$(sh scripts/ci/pr-text.sh "$PR_NUMBER" "the quick checks"); then
    pr_body=$(printf '%s\n' "$pr_text" | sed 1d); body_from="the pull request"
    printf '%s\n' "$pr_text" > "$CHECKS_DONE/pr-text.txt"; printf '%s\n' "$pr_body" > "$CHECKS_DONE/pr-body.txt"
  fi
elif [ -f "$body_file" ]; then
  pr_text=$(cat "$body_file"); pr_body=$pr_text; body_from=$body_file
elif [ "$mode" = local ] && [ "${CHECKS_LOCAL_OFFLINE:-0}" != 1 ] && command -v gh >/dev/null 2>&1; then
  branch=$(git symbolic-ref -q --short HEAD 2>/dev/null)
  if [ -n "$branch" ]; then
    # The owner from the remote's address, which saves a call; else asked.
    owner=$(git remote get-url origin 2>/dev/null | sed -n 's#.*github\.com[:/]\([^/]*\)/.*#\1#p')
    [ -n "$owner" ] || owner=$($tmo gh api "repos/{owner}/{repo}" --jq '.owner.login' 2>/dev/null)
    if [ -n "$owner" ]; then
      got=$($tmo gh api "repos/{owner}/{repo}/pulls?state=open&head=$owner:$branch" --jq 'if length > 0 then "found\n" + .[0].title + "\n" + (.[0].body // "") else "" end' 2>/dev/null)
      case "$got" in found*)
        pr_text=$(printf '%s\n' "$got" | sed 1d); pr_body=$(printf '%s\n' "$pr_text" | sed 1d); body_from="the open pull request" ;;
      esac
    fi
  fi
fi
# The classes of the change, for a step's "contains(steps.classes...)".
classes=$(sh scripts/ci/classify.sh "$base" "$head" 2>/dev/null)
# One record per step of the checks job, fields split by the unit separator
# (an empty "if" must keep its place): S name if in-order body env-keys, then
# C command for each "sh ..." line of its run block; Q env-keys for the step
# with the id "quick", the CI run itself.
steps=$(awk '
  function flush() {
    if (inst && id == "quick") printf "Q\037%s\n", envk
    else if (inst && !uses && id != "classes") {
      printf "S\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n", name, cond, ord, body, envk, extra, reads
      for (i = 1; i <= nc; i++) printf "C\037%s\n", cmd[i]
      if (oth) printf "C\037#other\n"
    }
    inst = 0; name = ""; cond = ""; id = ""; uses = 0; body = 0; nc = 0; inrun = 0; inenv = 0; ord = 0; envk = ""; extra = 0; oth = 0; reads = ""
  }
  /^  [A-Za-z_-]+:/ { if (injob) { flush(); injob = 0 } ; if ($0 ~ /^  checks:/) { injob = 1; jenv = 0 }; next }
  !injob { next }
  # The job-level env, a "J KEY" record each.
  !inst && /^    [A-Za-z_-]+:/ { jenv = ($0 ~ /^    env:/) }
  !inst && jenv && match($0, /^      [A-Za-z_][A-Za-z0-9_]*:/) { k = $0; sub(/^ +/, "", k); sub(/:.*/, "", k); printf "J\037%s\n", k }
  /^      - / { flush(); inst = 1; line = $0; sub(/^      - /, "        ", line); $0 = line }
  !inst { next }
  {
    if ($0 ~ /^ +# In order:/) ord = 1
    # "# Reads: PATH ..." names the files the step reads (git pathspecs), so a new commit that leaves them alone keeps its pass.
    if ($0 ~ /^ +# Reads:/) { rd = $0; sub(/^ +# Reads:[ ]*/, "", rd); reads = reads " " rd }
    if (match($0, /^        [A-Za-z_-]+:/)) {
      inrun = 0; inenv = 0
      key = $0; sub(/^ +/, "", key); val = key; sub(/:.*/, "", key); sub(/^[^:]*:[ ]*/, "", val)
      if (key == "name") name = val
      else if (key == "if") cond = val
      else if (key == "id") id = val
      else if (key == "uses") uses = 1
      else if (key == "env") inenv = 1
      else if (key == "working-directory" || key == "shell") extra = 1
      else if (key == "run") { if (val == "|" || val == "|-" || val == ">") inrun = 1; else cmd[++nc] = val }
    } else if (inenv && match($0, /^          [A-Za-z_][A-Za-z0-9_]*:/)) {
      k = $0; sub(/^ +/, "", k); v = k; sub(/:.*/, "", k); sub(/^[^:]*:/, "", v); gsub(/[ \t]/, "", v); envk = envk " " k "=" v
    } else if (inrun) {
      l = $0; sub(/^ +/, "", l)
      if (l ~ /^sh [^ ]+\.sh/ || l ~ /^node [^ ]+\.m?js/) cmd[++nc] = l
      # Anything else (a setting made first, a cd) only its own step runs right: the step is never run here in part.
      else if (l != "" && l !~ /^#/ && l !~ /^[A-Z_]+=\$\(sh scripts\/ci\/pr-text\.sh [^)]*\) \|\| exit 1$/ && l !~ /^export [A-Z_ ]+$/) { extra = 1; oth = 1 }
    }
    if ($0 ~ /pull_request\.(body|title)|SPEC_TEXT|PR_TEXT|PR_BODY/) body = 1
  }
  END { if (injob) flush() }
' "$wf")
# The size check goes first: it reads line counts only, so it is quick, and
# it is the failure that most often reaches CI. Its block leads the list.
steps=$(printf '%s\n' "$steps" | awk 'function f() { if (b == "") return; if (b ~ /hotspots-check\.sh/) h = h b; else o = o b; b = "" } /^[JQ]/ { p = p $0 "\n"; next } /^S/ { f() } { b = b $0 "\n" } END { f(); printf "%s%s%s", p, h, o }')
# cond_holds IF: whether a step's "if:" holds here. A pull request event,
# the classes above and the files present; failure() and the like never
# hold; anything else unread runs the step, the safe side.
cond_holds() {
  ch=$(printf '%s' "$1" | sed 's/^\${{ *//; s/ *}}$//')
  [ -n "$ch" ] || return 0
  case "$ch" in *'failure()'*|*'cancelled()'*|*'always()'*|*'success()'*) return 1 ;; esac
  ch=$(printf '%s\n' "$ch" | CLASSES=" $classes " awk '{
    s = $0
    gsub(/github\.event_name *== *'"'"'pull_request'"'"'/, "1", s)
    gsub(/github\.event_name *!= *'"'"'pull_request'"'"'/, "0", s)
    while (match(s, /contains\(steps\.classes\.outputs\.classes, *'"'"'[^'"'"']*'"'"'\)/)) {
      t = substr(s, RSTART, RLENGTH); c = t; sub(/^[^'"'"']*'"'"'/, "", c); sub(/'"'"'.*/, "", c)
      v = (index(ENVIRON["CLASSES"], c) > 0) ? "1" : "0"
      s = substr(s, 1, RSTART - 1) v substr(s, RSTART + RLENGTH)
    }
    while (match(s, /hashFiles\('"'"'[^'"'"']*'"'"'\) *(!=|==) *'"'"''"'"'/)) {
      t = substr(s, RSTART, RLENGTH); p = t; sub(/^hashFiles\('"'"'/, "", p); sub(/'"'"'.*/, "", p)
      e = (system("test -e \"" p "\"") == 0)
      v = (t ~ /!=/) ? (e ? "1" : "0") : (e ? "0" : "1")
      s = substr(s, 1, RSTART - 1) v substr(s, RSTART + RLENGTH)
    }
    print s }')
  case "$ch" in *[!01\ \(\)\&\|!]*) return 0 ;; esac
  [ "$(awk "BEGIN { x = ($ch); print (x ? 1 : 0) }")" -ne 0 ]
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/checks-local.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 130' INT TERM HUP
export BASE="$base" CHECKS_HEAD="$head"
if [ -n "$body_from" ]; then
  SPEC_TEXT=$pr_text; PR_TEXT=$pr_text; PR_BODY=$pr_body
else
  # Set but empty: the body is known to say nothing yet.
  SPEC_TEXT=""; PR_TEXT=""; PR_BODY=""
fi
export SPEC_TEXT PR_TEXT PR_BODY
# Before a push there is no pull request number: the checks then make no
# network call of their own (no overlap read, no comment). CI keeps both.
# In CI each check's result is kept by check-log.sh (CHECK_LOG_KEEP).
if [ "$mode" = ci ]; then export CHECK_LOG_KEEP=1; else unset GH_TOKEN; fi
# Before a push the suite-parts check leaves a new block's run-alone proof to CI's own run of it (#3905).
[ "$mode" != local ] || export SUITE_NO_ALONE=1
# A step that passed is kept for this commit, working tree, body and main, for a few minutes: a second try runs the rest.
. scripts/ci/checks-local-lib.sh; main_at=$(checks_main); kept=""; passed_now=""; reused=0; passed_file="$top/.scratch/checks-local-passed.txt"
steps_file="$top/.scratch/checks-local-steps.txt"; times_file="$top/.scratch/checks-local-times.txt"; fp_now=""; times_kept=""  # a pass kept by the files a step reads (checks_inputs, #3969)
hard=$((start + $(checks_limit)))
if [ "$mode" = local ]; then
  mkdir -p "$top/.scratch" 2>/dev/null; cache_key="$head $(git status --porcelain 2>/dev/null | cksum | cut -d' ' -f1) $(printf '%s' "$pr_text" | cksum | cut -d' ' -f1) $main_at"
  kept=$(checks_kept "$passed_file" "$cache_key")
fi

n=0; later=0; skipped=""; left=""; quick_env=""
pids=""
# Before a push, where the tree holds the door to the machine's Linux, the steps are tried there first (checks-local-lib.sh).
door=; [ "$mode" != local ] || [ -n "${GITHUB_ACTIONS:-}" ] || [ ! -f plugin/tests/linux-door-checks.sh ] || door=plugin/tests/linux-door.sh
linux_steps=""
[ -z "$door" ] || . ./plugin/tests/linux-door-checks.sh
run_step() {
  rs_n=$1; rs_name=$2; rs_cmds=$3
  printf '%s\n' "$rs_name" > "$tmp/$rs_n.name"
  (
    # In CI a check never gets a setting (a token) of this step's that its own step lacks.
    [ "$mode" != ci ] || for q in $quick_env; do case " $envk " in *" ${q%%=*}="*) ;; *) unset "${q%%=*}" ;; esac; done
    [ "$nbody" = 1 ] || unset SPEC_TEXT PR_TEXT PR_BODY
    rc=0; rs_t0=$(date +%s)
    printf '%s\n' "$rs_cmds" | while IFS= read -r c; do
      [ -n "$c" ] || continue
      eval "$c" < /dev/null || exit 1
    done || rc=1
    echo $(( $(date +%s) - rs_t0 )) > "$tmp/$rs_n.secs"
    echo "$rc" > "$tmp/$rs_n.rc"
  ) > "$tmp/$rs_n.out" 2>&1 < /dev/null &
  pids="$pids $!"; echo "$!" > "$tmp/$rs_n.pid"
}
# own_step_why: why CI leaves this step to run in its own step; empty when it runs side by side.
own_step_why() {
  if [ "$ord" = 1 ]; then echo "marked to run in order"; return; fi
  if [ "$nolog" = 1 ]; then echo "it does not keep its result through check-log.sh"; return; fi
  if [ "$nbody" = 1 ] && [ -z "$body_from" ] && [ "$mode" = ci ]; then echo "the pull request's body could not be read here"; return; fi
  # A setting of the step's own that this step lacks, or holds with another value, leaves it to its own step.
  for k in $envk; do case " $quick_env " in *" $k "*) ;; *) echo "this step does not carry its setting ${k%%=*} as that step sets it"; return ;; esac; done
  # One the job sets that this step sets over, and the step's own leaves as the job set it.
  for q in $quick_env; do case " $job_env " in *" ${q%%=*} "*) case " $envk " in *" ${q%%=*}="*) ;; *) echo "this step sets the job's setting ${q%%=*} otherwise"; return ;; esac ;; esac; done
  if [ "$extra" = 1 ]; then echo "its own step does more than run its check (a setting made first, a working-directory or a shell)"; fi
}
name=""; cond=""; nbody=0; ord=0; envk=""; nolog=0; cmds=""; extra=0; job_env=""; reads=""
launch() {
  [ -n "$name" ] || return 0
  if [ -z "$cmds" ]; then :
  elif ! cond_holds "$cond"; then :
  elif [ "$mode" = local ] && [ -n "$kept" ] && at=$(checks_kept_at "$kept" "$name") && [ -n "$at" ]; then
    fp=$(checks_inputs "$name" "$cmds" "$reads" "$nbody") || fp=""; checks_keep "$at" "$fp"
  elif [ "$mode" = local ] && [ -z "${CHECKS_LOCAL_NOCACHE:-}" ] && fp=$(checks_inputs "$name" "$cmds" "$reads" "$nbody") && [ -n "$fp" ] && at=$(checks_step_at "$steps_file" "$fp") && [ -n "$at" ]; then
    checks_keep "$at" "$fp"  # its files and main are as they were when it passed a few minutes ago, whatever commit that was
  elif [ "$mode" = list ]; then
    if [ -n "$(own_step_why)" ]; then printf 'own-step %s\n' "$name"; else printf 'side-by-side %s\n' "$name"; fi
  elif [ "$mode" = ci ] && why=$(own_step_why) && [ -n "$why" ]; then left="$left
  - $name ($why)"
  elif [ "$mode" = local ] && [ "$ord" = 1 ] && [ -n "${GITHUB_ACTIONS:-}" ]; then checks_later
  else
    n=$((n + 1))
    if [ -n "$door" ] && checks_for_linux; then checks_hold_for_linux; else run_step "$n" "$name" "$cmds"; fi; date +%s > "$tmp/$n.t0"
    if [ "$mode" = local ] && fp=$(checks_inputs "$name" "$cmds" "$reads" "$nbody") && [ -n "$fp" ]; then printf '%s\n' "$fp" > "$tmp/$n.fp"; fi
    case "$mode$cmds" in local*hotspots-check.sh*)
      # Waited for outside the budget; a failure ends the run in its own words.
      hs=$!; checks_wait "$tmp" "$n" "$n" "$hs" "$hard"; pids=${pids% "$hs"}
      # One that ran out of time has no result: it is counted with the rest in the report, never as a failure.
      if [ -f "$tmp/$n.rc" ] && [ "$(cat "$tmp/$n.rc")" != 0 ]; then
        printf 'Failed: %s\n' "$name"
        grep -v '^::warning::' "$tmp/$n.out" | sed 's/^/  /'
        printf '1 of %s quick checks failed (%ss). CI runs the same steps and would fail them too.\n' "$n" "$(( $(date +%s) - start ))"
        exit 1
      fi
      [ ! -f "$tmp/$n.rc" ] || passed_now="$passed_now$(date +%s)	$name
" ;;
    esac
    [ "$nbody" != 1 ] || : > "$tmp/$n.body"
  fi
  name=""; cmds=""
}
us=$(printf '\037')
while IFS="$us" read -r kind a b c d e f g; do
  case "$kind" in
    J) job_env="$job_env $a" ;;
    Q) quick_env=$a ;;
    S) launch; name=$a; cond=$b; ord=$c; nbody=$d; envk=$e; extra=$f; reads=$g; nolog=0 ;;
    C)
      [ -n "$name" ] || continue
      cl=$(printf '%s' "$a" | sed 's/\${{ *github\.sha *}}/$CHECKS_HEAD/g')
      if [ "$mode" = local ]; then cl=$(printf '%s' "$cl" | sed 's#^sh scripts/ci/check-log\.sh ##; s/"\${{ *github\.event\.pull_request\.number *}}"/""/g')
      else
        # The number itself, not $PR_NUMBER: a check whose step has no PR_NUMBER runs without it.
        case "${PR_NUMBER:-}" in *[!0-9]*) prn="" ;; *) prn=${PR_NUMBER:-} ;; esac
        cl=$(printf '%s' "$cl" | sed "s/\${{ *github\.event\.pull_request\.number *}}/$prn/g")
        case "$cl" in "sh scripts/ci/check-log.sh "*) ;; *) nolog=1 ;; esac
      fi
      # Only the project's own scripts here (sh, node); any other step is "Not run here", never dropped unseen.
      why=""; case "$cl" in
        '#other') why="its run block has commands only its own step runs" ;;
        *'${{'*) why="it needs GitHub's own context" ;;
        *) run=${cl#sh scripts/ci/check-log.sh }
           case "$run" in "sh "*|"node "*) script=$(printf '%s' "${run#* }" | cut -d' ' -f1) ;; *) script="" ;; esac
           if [ -n "$script" ] && [ -f "$script" ]; then cmds="$cmds$cl
"; else why="it runs something other than a project script that is here"; fi ;;
      esac
      [ -z "$why" ] || ! cond_holds "$cond" || { [ "$mode" != list ] || printf 'not-run %s (%s)\n' "$name" "$why"; skipped="$skipped
  - $name ($why)"; name=""; cmds=""; } ;;
  esac
done <<EOF
$steps
EOF
launch
[ "$mode" != list ] || exit 0
[ -z "$door" ] || checks_in_linux
if [ "$mode" = ci ]; then
  # Every step is waited for, however long it takes, and kept for its own step.
  for p in $pids; do wait "$p" 2>/dev/null; done
  failed=0; i=1
  while [ "$i" -le "$n" ]; do
    if [ "$(cat "$tmp/$i.rc" 2>/dev/null || echo 1)" = 0 ]; then printf 'Passed: %s\n' "$(cat "$tmp/$i.name")"
    else printf 'Failed: %s\n' "$(cat "$tmp/$i.name")"; failed=$((failed + 1)); fi
    i=$((i + 1))
  done
  [ -z "$left$skipped" ] || printf 'Left to run in their own steps:%s%s\n' "$left" "$skipped"
  [ -z "${GITHUB_ENV:-}" ] || echo "CHECKS_DONE=$CHECKS_DONE" >> "$GITHUB_ENV"
  printf 'Side by side: %s quick checks in %ss, %s failed. Each step below shows its own check'"'"'s result under its own name.\n' "$n" "$(( $(date +%s) - start ))" "$failed"
  exit 0
fi
# Wait for every step within the allowance, naming what still runs (checks-local-lib.sh).
settings_place=.claude/settings.local.json; budget=$(checks_budget "$top")
checks_allowance "$top"
checks_wait "$tmp" 1 "$n" "$pids" "$until" "$budget"
checks_in_order
checks_report

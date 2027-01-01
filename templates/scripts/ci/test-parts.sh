#!/bin/sh
# The test parts of classes.txt's "!parts" lines, for CI.
#   sh scripts/ci/test-parts.sh matrix "CLASSES"  the JSON list of part
#       names a change of CLASSES runs ([] when none): the pull request's
#       test matrix, one entry per part
#   sh scripts/ci/test-parts.sh skipped "CLASSES"  the parts that change leaves
#       out, one line each with the reason (the checks list prints it)
#   sh scripts/ci/test-parts.sh run NAME         run one part's command
#   sh scripts/ci/test-parts.sh all               every part of every class,
#       one after another, to the end (main's full run); CI_FULL_RUN=yes is
#       set so a runner that stops at its first red runs everything
here=$(dirname "$0")
. "$here/lib.sh"
. "$here/reach-lib.sh"
. "$here/failure-lib.sh"
rules=$(cat "$here/classes.txt")
# machine_probe: how long 40 starts of sh and 40 starts of git take, in milliseconds each; "unknown" when it cannot be timed.
machine_probe() {
  mp_t0=$(date +%s%N 2>/dev/null); case "$mp_t0" in ''|*[!0-9]*) echo unknown; return 0 ;; esac
  mp_i=0; while [ "$mp_i" -lt 40 ]; do sh -c ':'; mp_i=$((mp_i + 1)); done
  mp_t1=$(date +%s%N); mp_i=0
  while [ "$mp_i" -lt 40 ]; do git --version >/dev/null 2>&1; mp_i=$((mp_i + 1)); done
  mp_t2=$(date +%s%N)
  echo "a start of sh takes $(( (mp_t1 - mp_t0) / 40000000 )) ms and a start of git $(( (mp_t2 - mp_t1) / 40000000 )) ms"
}
# block_tool: the tool that chooses blocks: BLOCK_FILES_TOOL, else the copy beside this script (a project's own suite,
# with its block-files.conf), else the plugin's own. block_cmd: what a part's command holds when it runs the suite
# (BLOCK_SUITE_CMD, else "command=" in the conf beside the tool, else tests/run.sh).
block_tool() {
  if [ -n "${BLOCK_FILES_TOOL:-}" ]; then echo "$BLOCK_FILES_TOOL"
  elif [ -f "$here/block-files.mjs" ]; then echo "$here/block-files.mjs"
  else echo plugin/tests/block-files.mjs; fi
}
block_cmd() {
  if [ -n "${BLOCK_SUITE_CMD:-}" ]; then echo "$BLOCK_SUITE_CMD"; return 0; fi
  bc_conf=$(dirname "$(block_tool)")/block-files.conf
  bc_cmd=; [ -f "$bc_conf" ] && bc_cmd=$(tr -d '\r' < "$bc_conf" | sed -n 's/^[[:space:]]*command[[:space:]]*=[[:space:]]*//p' | head -n 1)
  echo "${bc_cmd:-tests/run.sh}"
}
# touched_blocks CMD: a change runs only the blocks of the plugin suite whose files it touched (spec 009,
# "A change runs only the blocks whose files it touched"). Only a part that runs tests/run.sh, only outside
# main's full run (CI_FULL_RUN=yes runs every block), and only where the tool is (BLOCK_FILES_TOOL; a suite
# with no lists runs whole). The files are TEST_TOUCHED_FILES (a list) or what the merge commit changed.
# Off until classes.txt has a "!touched-blocks" line: then it only says what it would leave out.
touched_blocks() {
  tb_tool=$(block_tool)
  [ "$CI_FULL_RUN" = yes ] && { echo "Blocks: main's full check, every block runs."; return 0; }
  tb_run=$(block_cmd)
  case "$1" in *"$tb_run"*--part*) ;; *) return 0 ;; esac
  [ -f "$tb_tool" ] || return 0
  tb_list=${TEST_TOUCHED_FILES:-}
  if [ -z "$tb_list" ]; then
    git rev-parse -q --verify HEAD^2 >/dev/null 2>&1 || { echo "Blocks: every block runs (no merge commit to read the change from)."; return 0; }
    tb_list=${TMPDIR:-/tmp}/touched-files.$$
    git diff --name-only HEAD^1 HEAD > "$tb_list" || { echo "Blocks: every block runs (the change could not be read)."; return 0; }
  fi
  tb_say=${TMPDIR:-/tmp}/touched-say.$$
  tb_rd=; [ "$(switch_on narrow-blocks)" = yes ] && tb_rd="--reading narrow"
  tb_names=$(node "$tb_tool" select $tb_rd --file "$tb_list" 2>"$tb_say") || { echo "Blocks: every block runs (the lists could not be read)."; rm -f "$tb_say"; return 0; }
  tb_text=$(cat "$tb_say"); rm -f "$tb_say"
  if [ "$(switch_on touched-blocks)" = yes ]; then
    SUITE_BLOCKS=$tb_names
    # The chosen blocks are dealt over as few jobs as their seconds need: this job runs the blocks dealt to it, all in
    # its first part (SUITE_DEALT_PART; its other parts run none), whatever part each block belongs to.
    tb_jobs=$(deal_jobs "$(class_parts all "$rules")")
    if [ -n "$2" ] && [ -n "$tb_jobs" ] && tb_dealt=$(deal_blocks "$tb_jobs"); then
      SUITE_BLOCKS=$(printf '%s\n' "$tb_dealt" | awk -F '\t' -v j="$2" '$1 == j { print $2 }')
      SUITE_DEALT_PART=$(printf '%s' "$1" | grep -o -e '--part [A-Za-z0-9_-]*' | head -n 1 | sed 's/--part //'); export SUITE_DEALT_PART
    fi
    export SUITE_BLOCKS; echo "$tb_text"
  else
    echo "$tb_text (recorded only: leaving blocks out is not switched on)"
  fi
}
# switch_on NAME: yes when classes.txt has a line "!NAME" alone.
switch_on() { if [ "$1" = touched-blocks ] && [ "${TOUCHED_OWN:-}" = yes ]; then echo yes; return 0; fi; if printf '%s\n' "$rules" | tr -d '\r' | grep -q "^[[:space:]]*!$1[[:space:]]*\$"; then echo yes; else echo no; fi; }
# deal_jobs LINES: the plugin suite's jobs among the class_parts LINES as "NAME=part,part;NAME=part" (a job that
# runs tests/run.sh --part P, each P a part); nothing when there is none.
deal_jobs() {
  printf '%s\n' "$1" | while IFS="	" read -r dj_name dj_cmd; do
    [ -n "$dj_name" ] || continue
    printf '%s' "$dj_cmd" | grep -qF -e "$(block_cmd)" || continue
    dj_ps=$(printf '%s' "$dj_cmd" | grep -o -e '--part [A-Za-z0-9_-]*' | sed 's/--part //' | tr '\n' ',' | sed 's/,$//')
    if [ -n "$dj_ps" ]; then printf '%s=%s;' "$dj_name" "$dj_ps"; fi
  done
}
# deal_blocks JOBS: "JOB<TAB>block" lines, the chosen blocks dealt over as few of the plugin jobs as their measured
# seconds need (tests/block-files.mjs deal, TOUCHED_DEAL_TARGET seconds a job, 300 by default); fails when the tool
# cannot answer. Needs TEST_TOUCHED_FILES.
deal_blocks() {
  db_tool=$(block_tool)
  db_rd=; [ "$(switch_on narrow-blocks)" = yes ] && db_rd="--reading narrow"
  node "$db_tool" deal $db_rd --file "$TEST_TOUCHED_FILES" --jobs "$1" --target "${TOUCHED_DEAL_TARGET:-300}" 2>/dev/null
}
# parts_with_blocks LINES: the class_parts lines (NAME<TAB>COMMAND) a change still has work for. With
# "!touched-blocks" on, the change's touched files (TEST_TOUCHED_FILES, a list file; never in main's full run) and
# the tool, the chosen blocks of the plugin suite are dealt over as few of its jobs as their measured seconds need
# (an average second for a block never measured): a job that is dealt no block is left out of the matrix, so no machine
# is taken for a job that would end in seconds. Anything that is not a plugin job stays.
parts_with_blocks() {
  pw_tool=$(block_tool)
  if [ "$CI_FULL_RUN" = yes ] || [ "$(switch_on touched-blocks)" != yes ] || [ -z "${TEST_TOUCHED_FILES:-}" ] || [ ! -f "$pw_tool" ] || [ ! -f "$TEST_TOUCHED_FILES" ]; then printf '%s\n' "$1"; return 0; fi
  pw_jobs=$(deal_jobs "$1")
  if [ -z "$pw_jobs" ] || ! pw_dealt=$(deal_blocks "$pw_jobs"); then printf '%s\n' "$1"; return 0; fi
  printf '%s\n' "$1" | while IFS="	" read -r pw_name pw_cmd; do
    [ -n "$pw_name" ] || continue
    pw_keep=yes
    case "$pw_jobs" in *"$pw_name="*) printf '%s\n' "$pw_dealt" | cut -f1 | grep -qxF "$pw_name" || pw_keep=no ;; esac
    if [ "$pw_keep" = yes ]; then printf '%s\t%s\n' "$pw_name" "$pw_cmd"; fi
  done
  return 0
}
# own_trim CMD: a change's own run (TOUCHED_OWN=yes, #4989) runs the tests of the packages whose files it touched, of
# every package that uses one of them (packages_reached, reach-lib.sh) and no others. A step
# "sh scripts/ci/part-step.sh PKG-types|PKG-tests ..." of a part's command stays when PKG is one of those, or when a touched file is outside packages/ and outside docs, specs, plugin, scripts, status,
# design, .github and the markdown files (a root file such as a lockfile may reach every package). Every other command
# is unchanged. Prints an empty line when no step is left. The files are TEST_TOUCHED_FILES.
# The path reaches awk through the environment, never -v: awk reads backslashes in a -v value as escapes, so a Windows
# runner's path (C:\...\_work\_temp\touched-files.txt) came out mangled, no file was read, and the packages part was
# trimmed to nothing (#5083).
own_trim() {
  if [ "${TOUCHED_OWN:-}" != yes ] || [ -z "${TEST_TOUCHED_FILES:-}" ] || [ ! -f "$TEST_TOUCHED_FILES" ]; then printf '%s\n' "$1"; return 0; fi
  case "$1" in *"scripts/ci/part-step.sh "*) ;; *) printf '%s\n' "$1"; return 0 ;; esac
  ot_reached=$(packages_reached "$(cat "$TEST_TOUCHED_FILES")")
  printf '%s\n' "$1" | OWN_LIST="$TEST_TOUCHED_FILES" OWN_REACHED="$ot_reached" awk '
    BEGIN {
      list = ENVIRON["OWN_LIST"]
      while ((getline f < list) > 0) {
        sub(/\r$/, "", f); if (f == "") continue
        seen = 1
        if (f ~ /^packages\/[^\/]+\//) continue
        else if (f !~ /^(docs|specs|plugin|scripts|status|design|\.github)\// && f !~ /\.md$/) all = 1
      }
      if (!seen) all = 1   # a list that cannot be read keeps every step: never fewer tests than the change needs
      n = split(ENVIRON["OWN_REACHED"], r, " "); for (i = 1; i <= n; i++) hit[r[i]] = 1
    }
    {
      n = split($0, ps, / && /); out = ""; steps = 0
      for (i = 1; i <= n; i++) {
        p = ps[i]
        if (p ~ /^sh scripts\/ci\/part-step\.sh [a-z0-9]+-(types|tests) /) {
          nm = p; sub(/^sh scripts\/ci\/part-step\.sh /, "", nm); sub(/-.*/, "", nm)
          if (!all && !(nm in hit)) continue
          steps++
        }
        out = out (out == "" ? "" : " && ") p
      }
      print (steps ? out : "")
    }'
}
# own_parts LINES: the class_parts lines with each command trimmed (own_trim); a part left with nothing is dropped.
own_parts() {
  if [ "${TOUCHED_OWN:-}" != yes ]; then printf '%s\n' "$1"; return 0; fi
  printf '%s\n' "$1" | while IFS="	" read -r op_name op_cmd; do
    [ -n "$op_name" ] || continue
    op_t=$(own_trim "$op_cmd"); [ -n "$op_t" ] || continue
    printf '%s\t%s\n' "$op_name" "$op_t"
  done
  return 0
}
# blocks_miss LOG: main's full check names the failed blocks that the landed changes' lists left out.
# TEST_TOUCHED_FILES is the list of files those landings changed. The line "Block misses: N of M failed blocks"
# is the count the Cost tab reads. Never changes the part's own result.
blocks_miss() {
  bm_tool=$(block_tool)
  [ -f "$bm_tool" ] && [ -n "${TEST_TOUCHED_FILES:-}" ] && [ -f "$TEST_TOUCHED_FILES" ] || return 0
  bm_rd=; [ "$(switch_on narrow-blocks)" = yes ] && bm_rd="--reading narrow"
  bm_out=$(node "$bm_tool" miss $bm_rd --file "$TEST_TOUCHED_FILES" --log "$1" 2>&1) || true
  printf '%s\n' "$bm_out"
  # The same count as one notice on the part's job, titled "Block misses", which the service reads for Cost and the Main card.
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    bm_n=$(printf '%s\n' "$bm_out" | sed -n 's/^Block misses: \(.* failed blocks\).*$/\1/p' | head -n 1)
    case "$bm_n" in ''|"0 of 0 "*) ;; *) echo "::notice title=Block misses::$bm_n" ;; esac
  fi
}
case "$1" in
  matrix)
    # A change's own run (TOUCHED_OWN) is not a full run, so no "app" job type-checks the web package: it carries the web part
    # itself, trimmed by own_trim to a change that touched what the web reads (#5359).
    # An own run also carries the classes of every package that uses a touched one (package_classes, reach-lib.sh): a change to
    # the web that a service test reads runs the packages part, and a change the web reads runs the web part. A root file
    # reaches the web only through a package it already runs.
    mx_classes=$2
    if [ "${TOUCHED_OWN:-}" = yes ] && [ -f "${TEST_TOUCHED_FILES:-}" ]; then mx_classes="$mx_classes $(package_classes "$(cat "$TEST_TOUCHED_FILES")")"; fi
    parts_matrix "$(own_parts "$(parts_with_blocks "$(class_parts "$mx_classes" "$rules")")")" ;;
  skipped)
    # The parts a change of CLASSES leaves out, and why, one plain line each:
    # "shell-1-2: skipped, nothing changed in plugin, ci or scripts".
    ran=$(parts_matrix "$(parts_with_blocks "$(class_parts "$2" "$rules")")")
    inclass=$(parts_matrix "$(class_parts "$2" "$rules")")
    class_parts all "$rules" | cut -f1 | while read -r sp_name; do
      case "$ran" in *"\"$sp_name\""*) continue ;; esac
      case "$inclass" in *"\"$sp_name\""*) echo "$sp_name: skipped, none of the blocks it runs had a file changed"; continue ;; esac
      sp_why=$(printf '%s\n' "$rules" | tr -d '\r' | awk -v n="$sp_name" '
        { sub(/#.*/, "") } $1 != "!parts" { next }
        { rest = $0; sub(/^[ \t]*!parts[ \t]+[^ \t]+[ \t]*/, "", rest); m = split(rest, ps, ";")
          for (i = 1; i <= m; i++) { p = ps[i]; gsub(/^[ \t]+/, "", p); if (index(p, n "=") == 1) { c = $2; gsub(/,/, ", ", c); print c; exit } } }')
      echo "$sp_name: skipped, nothing changed in $sp_why"
    done ;;
  run)
    cmd=$(class_parts all "$rules" | awk -F '\t' -v n="$2" '$1 == n { print $2; exit }')
    [ -n "$cmd" ] || { echo "no test part named $2 in scripts/ci/classes.txt" >&2; exit 2; }
    cmd=$(own_trim "$cmd")
    [ -n "$cmd" ] || { echo "Part $2: no package it runs had a file changed; nothing to run on this change."; exit 0; }
    echo "Part $2: $cmd"
    # A fixed small probe, so a slow machine is told from a slow test (time is never gated): 40 starts of sh and of git.
    echo "Machine probe: $(machine_probe)"
    # A part that ends failed says why in one line, so one with no failing test is never a mystery.
    touched_blocks "$cmd" "$2"
    # A part the change chose no block for has nothing to run: it says so and marks it for the verdict, never a bare pass.
    if [ "${SUITE_BLOCKS+set}" = set ] && [ -z "$SUITE_BLOCKS" ]; then
      echo "Part $2: nothing to run for this change."
      [ -z "${PART_IDLE_FILE:-}" ] || : > "$PART_IDLE_FILE"
      exit 0
    fi
    if [ "$CI_FULL_RUN" = yes ] && [ -n "${TEST_TOUCHED_FILES:-}" ]; then
      # Main's full check: a block that fails is looked up in the lists of the changes that landed (a miss).
      pl=${TMPDIR:-/tmp}/part-log.$$
      { sh -c "$cmd"; echo $? > "$pl.rc"; } 2>&1 | tee "$pl"
      rc=$(cat "$pl.rc" 2>/dev/null || echo 1)
      [ "$rc" -eq 0 ] || blocks_miss "$pl"
      rm -f "$pl" "$pl.rc"
    else
      sh -c "$cmd"; rc=$?
    fi
    [ "$rc" -eq 0 ] || echo "Part $2 ended with exit code $rc: $(exit_words "$rc")."
    exit "$rc" ;;
  all)
    export CI_FULL_RUN=yes
    failed=
    parts=$(class_parts all "$rules")
    [ -n "$parts" ] || { echo "No test parts in scripts/ci/classes.txt."; exit 0; }
    while IFS="	" read -r name cmd; do
      echo "Part $name: $cmd"
      sh -c "$cmd" </dev/null || failed="$failed $name"
    done <<PARTS
$parts
PARTS
    [ -z "$failed" ] || { echo "Parts that failed:$failed" >&2; exit 1; }
    echo "Every part passed." ;;
  *) echo "usage: test-parts.sh matrix CLASSES | skipped CLASSES | run NAME | all" >&2; exit 2 ;;
esac

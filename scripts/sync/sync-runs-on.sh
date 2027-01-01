# Sourced by sync-templates.sh after sync-lib.sh and sync-deps.sh, whose
# ci_runs_on and workflow_needs it uses: where each workflow the sync writes
# runs, and what the sync says about it.

# workflow_runs_on PATH DEFAULT
# Where one workflow runs: the project's own choice for it when .claude/declined-steps.txt has a line
# "runs-on <workflow file> <value>" (runs-on audit.yml ubuntu-latest keeps the audit on GitHub's machines),
# else DEFAULT, the runner ci.yml names.
workflow_runs_on() {
  wr_v=$(sed 's/\r$//' .claude/declined-steps.txt 2>/dev/null | awk -v f="${1##*/}" '$1 == "runs-on" && $2 == f && NF >= 3 { $1 = ""; $2 = ""; sub(/^ +/, ""); print; exit }')
  printf '%s\n' "${wr_v:-$2}"
}

# workflow_shell PATH RUNS_ON SHELL
# The shell filled into one workflow. SHELL is the one ci.yml uses, right only on the machine ci.yml runs on: a
# workflow kept on one of GitHub's own machines (runs-on in .claude/declined-steps.txt) gets bash, which runs
# there, and not a Git Bash path that exists only on the project's Windows runner.
workflow_shell() {
  ws_r=$(workflow_runs_on "$1" "")
  case "$ws_r" in
    ubuntu-*|macos-*|windows-latest|windows-20*) [ "$ws_r" = "$2" ] || { echo bash; return 0; } ;;
  esac
  printf '%s\n' "$3"
}

# runner_moved OLD NEW FILE
# One plain sentence when a workflow's machines changed, nothing when they did not or either is unknown.
runner_moved() {
  [ -n "$1" ] && [ -n "$2" ] && [ "$1" != "$2" ] || return 0
  echo "  moved:    ${3##*/} ran on $1 and now runs on $2. To keep it where it was, add the line 'runs-on ${3##*/} $1' to .claude/declined-steps.txt and run the sync again."
}

# report_written PATH TEMPLATE RUNS DEFAULT WAS TEXT SHELL
# What the sync says after it wrote the workflow PATH from TEMPLATE as TEXT:
# what was filled in, whether its machines moved (WAS is where it ran
# before), and what the repository must set before its first run.
report_written() {
  if [ -n "$4" ] && grep -qw 'RUNS_ON' "$2"; then
    if [ "$3" = "$4" ]; then echo "  filled:   RUNS_ON in $1 from ci.yml ($3)"; else echo "  filled:   RUNS_ON in $1 as recorded in .claude/declined-steps.txt ($3)"; fi
  fi
  runner_moved "$5" "$(ci_runs_on "$6")" "$1"
  if [ -n "$7" ] && grep -qw 'RUN_SHELL' "$2"; then echo "  filled:   RUN_SHELL in $1 from ci.yml"; fi
  rw_needs=$(workflow_needs "$6")
  if [ -n "$rw_needs" ]; then echo "  needs:    $1 reads $rw_needs; set them in the repository before its first run"; fi
}

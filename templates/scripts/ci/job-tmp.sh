#!/bin/sh
# A job's temporary files stay in its own runner's temporary folder (#7344). Read by every bash step of a workflow,
# through BASH_ENV in the workflow's env block, so no script has to remember it; what the step starts inherits it.
# Git Bash keeps one /tmp for a whole Windows account, and several runners on one computer share that account: /tmp
# is then one runner's temporary folder, which that runner empties as its own jobs start and end, so another job's
# files in it could vanish mid-run. A TMPDIR a job already set to somewhere else is kept, and outside a runner
# (no RUNNER_TEMP) nothing changes. It must never fail or print: it runs ahead of every step.
if [ -n "${RUNNER_TEMP:-}" ]; then
  case "${TMPDIR:-/tmp}" in
    /tmp|/tmp/)
      jt_dir=$(cygpath -m "$RUNNER_TEMP" 2>/dev/null) || jt_dir=""
      # /c/... and never a /tmp spelling of it, which the shared mount could move to another runner's folder.
      case "$jt_dir" in [A-Za-z]:/*) jt_dir=/$(printf %s "${jt_dir%%:*}" | tr A-Z a-z)${jt_dir#*:} ;; *) jt_dir=$RUNNER_TEMP ;; esac
      TMPDIR=$jt_dir; export TMPDIR
      unset jt_dir ;;
  esac
fi

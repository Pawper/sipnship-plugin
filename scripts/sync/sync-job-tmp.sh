#!/bin/sh
# The one line a project's own ci.yml needs so its jobs keep their temporary files in their runner's own folder
# (#7344; scripts/ci/job-tmp.sh). ci.yml is the project's, so the sync adds only this line, with --apply, and keeps
# the rest. Sourced by sync-templates.sh.

JOB_TMP_FILE=.github/workflows/ci.yml

# job_tmp_env TEXT: TEXT with BASH_ENV in the workflow-level env block, made before "jobs:" when there is none.
# A workflow that already sets BASH_ENV, or whose env is written on one line, is given back as it is.
job_tmp_env() {
  if printf '%s\n' "$1" | grep -qE '^[[:space:]]*BASH_ENV:|^env:[[:space:]]*[^[:space:]#]'; then printf '%s\n' "$1"; return 0; fi
  jt_has=$(printf '%s\n' "$1" | tr -d '\r' | grep -cE '^env:[[:space:]]*(#.*)?$')
  printf '%s\n' "$1" | tr -d '\r' | awk -v has="$jt_has" '
    function add() { print "  # Each job keeps its temporary files in its own runner'"'"'s folder (scripts/ci/job-tmp.sh)."; print "  BASH_ENV: scripts/ci/job-tmp.sh" }
    has + 0 > 0 && !done && /^env:[ \t]*(#.*)?$/ { print; add(); done = 1; next }
    has + 0 == 0 && !done && /^jobs:[ \t]*(#.*)?$/ { print "env:"; add(); print ""; done = 1 }
    { print }'
}

# job_tmp_needed: "yes" when a whole sync finds a ci.yml without the line.
job_tmp_needed() {
  [ -z "${only:-}" ] && [ -f "$JOB_TMP_FILE" ] || return 0
  jt_now=$(tr -d '\r' < "$JOB_TMP_FILE")
  [ "$(job_tmp_env "$jt_now")" = "$jt_now" ] || echo yes
}

job_tmp_report() {
  [ -z "$(job_tmp_needed)" ] || echo "  line:     $JOB_TMP_FILE gets one env line, so a job's temporary files stay in its own runner's folder"
}

# job_tmp_apply: writes the line and adds the file to the sync's "written" list.
job_tmp_apply() {
  [ -n "$(job_tmp_needed)" ] || return 0
  jt_text=$(job_tmp_env "$(tr -d '\r' < "$JOB_TMP_FILE")")
  printf '%s\n' "$jt_text" > "$JOB_TMP_FILE"
  case " $written " in *" $JOB_TMP_FILE "*) ;; *) written="$written $JOB_TMP_FILE" ;; esac
}

# gate_tests_job: the name a project's main test job starts with. The template's is
# "tests"; a project whose own CI names it otherwise says so in GATE_TESTS_JOB or in
# the first line of tests-job.txt beside this script, so its green main is never read as unknown.
gate_tests_job() {
  gtj=${GATE_TESTS_JOB:-}
  if [ -z "$gtj" ] && [ -f "${here:-scripts/ci}/tests-job.txt" ]; then gtj=$(head -n 1 "${here:-scripts/ci}/tests-job.txt" | tr -d '\r'); fi
  echo "${gtj:-tests}"
}

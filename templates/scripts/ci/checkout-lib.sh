#!/bin/sh
# checkout_failed_kind: split out of gate-lib.sh (which was over its line
# limit) so each file stays small. Functions only, no network.

# checkout_failed_kind LINES: "yes" when every failed job named in LINES
# failed at its checkout/setup step and none of its own command steps ever
# ran, "no" when any failed job's own step failed (a real test or build
# problem) or LINES names no failed job. LINES is "job<TAB>conclusion<TAB>
# first-failed-step-name" per job, one line per job of the run (report-red.sh
# fetches it from the run's own jobs; this reads only what it is given, so a
# checkout that failed on the runner's network is told apart from a test
# that failed in the job's own step, as #3121 asked).
checkout_failed_kind() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F '\t' '
    NF < 3 { next }
    $2 == "failure" {
      any = 1
      if (tolower($3) !~ /checkout/) bad = 1
    }
    END { print (any && !bad) ? "yes" : "no" }'
}

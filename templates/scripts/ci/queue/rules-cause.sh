#!/bin/sh
# What stopped a failed run: the cause outside the code, read from its jobs and from the one list of a machine's
# faults (scripts/ci/machine-faults.txt). Split out of rules-drain.sh, which had reached its line limit; loaded
# by scripts/ci/batch-lib.sh beside it.

# outside_cause JOBS [SUMMARY]
# JOBS is one job of a pull request's newest CI run per line: "name<TAB>
# conclusion<TAB>the step that failed<TAB>text", where text is the job's
# annotations and the error lines of its log. Print, in a few words, the
# cause outside the code when every job that did not pass stopped for one:
# an install step that hit a Windows file lock (EPERM, EBUSY), a runner
# lost or shut down mid-run, a network error, a set-up step, or a job
# cancelled with no step of its own failed. Print nothing when any job
# failed in the code, when the lockfile is out of date (that is the
# change's own), or when no job failed. The summary job (SUMMARY, default
# "CI passed") fails whenever another does, so it is not read.
# What a log says when the machine failed (a crash such as exit 139, a process
# it could not start, a runner lost, a network error) is the one list in
# scripts/ci/machine-faults.txt (MACHINE_FAULTS_FILE, else next to these
# scripts), which the runner line's retry of a part reads too.
# machine_fault_file: the list's path.
machine_fault_file() {
  mf_file=${MACHINE_FAULTS_FILE:-${bl_dir:-scripts/ci}/machine-faults.txt}
  if [ -f "$mf_file" ]; then echo "$mf_file"; else echo /dev/null; fi
}

# machine_fault_ere: the list's patterns as one expression, for the grep that picks a log's lines. The list's
# "strip" and "ignore" lines are not faults, and are left out.
machine_fault_ere() {
  awk -F'\t' '/^#/ || NF < 2 || $1 == "strip" || $1 == "ignore" || $1 ~ /^a test that ran out of time/ { next } { printf "%s%s", sep, $2; sep = "|" }' "$(machine_fault_file)"
  printf 'x^'
}

# machine_fault_clean: a log on stdin as it is judged: each line without its leading timestamp (the list's "strip"
# lines), and without the words of a test that passed (its "ignore" lines: a line beginning "ok", a tick), so a
# passing test that talks of a lost runner or a cancelled run is never taken for the machine's fault.
machine_fault_clean() {
  awk -F'\t' -v faults="$(machine_fault_file)" '
    BEGIN {
      while ((getline line < faults) > 0) {
        if (line ~ /^#/ || line == "") continue
        i = index(line, "\t")
        if (i == 0) continue
        k = substr(line, 1, i - 1)
        if (k == "strip") { ns++; strip[ns] = substr(line, i + 1) } else if (k == "ignore") { ni++; ign[ni] = substr(line, i + 1) }
      }
    }
    { l = $0; sub(/\r$/, "", l); for (j = 1; j <= ns; j++) sub(strip[j], "", l)
      drop = 0; for (j = 1; j <= ni; j++) if (l ~ ign[j]) { drop = 1; break }
      if (!drop) print l }'
}

outside_cause() {
  of_file=$(machine_fault_file)
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v sum="${2:-CI passed}" -v faults="$of_file" '
    BEGIN {
      while ((getline line < faults) > 0) {
        if (line ~ /^#/ || line == "") continue
        i = index(line, "\t")
        if (i > 0 && substr(line, 1, i - 1) != "strip" && substr(line, 1, i - 1) != "ignore" && substr(line, 1, i - 1) !~ /^a test that ran out of time/) { nf++; flabel[nf] = substr(line, 1, i - 1); fpat[nf] = tolower(substr(line, i + 1)) }
      }
    }
    NF == 0 || $1 == sum { next }
    {
      c = tolower($2); s = tolower($3); t = tolower($4)
      if (c == "" || c == "success" || c == "skipped" || c == "neutral") next
      n++
      w = ""
      if (t ~ /outdated_lockfile|lockfile (is )?(out of date|not up to date)/) { code = 1; next }
      if ((c == "cancelled" || c == "canceled") && s == "") w = "a cancelled run"
      else if (s ~ /install|set ?up|setup|cache/ && t ~ /eperm|ebusy/) { w = (t ~ /eperm/) ? "an install error (EPERM)" : "an install error (EBUSY)" }
      else if (s ~ /^(set up job|checkout|run actions\/checkout|post )/) w = "a runner set-up step"
      if (w == "") for (m = 1; m <= nf; m++) if (t ~ fpat[m]) { w = flabel[m]; break }
      if (w == "") { code = 1; next }
      if (why == "") why = w
    }
    END { if (n > 0 && !code) print why }'
}

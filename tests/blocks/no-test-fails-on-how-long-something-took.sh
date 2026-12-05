section 'no test fails on how long something took'
# Time is watched, never gated: a measured duration is printed as a time line
# and warned about, and no check passes or fails on seconds.
eq "no -le or -ge check on a measured duration in the suite" "0" "$(suite_text "$root/tests/run.sh" | grep -nE '\[ "?\$\{?(sb_took|tl_secs|[a-z_]*took|[a-z_]*elapsed|[a-z_]*duration)\}?"? +-(le|ge)' | grep -vc 'grep -nE')"
# #3990: a number taken from the clock and compared, however the variable is named. A test that measures how long something
# took (the clock now, less a start) and compares it with a number fails on a busy machine, and turned a batch red. Found two
# ways: inline ([ $(( $(date +%s) - s )) -le 6 ]), and a value that carries such a difference into a later comparison
# (v=$( ... $(( $(date +%s) - s )) ... ); [ "${v#* }" -le 8 ]). A start set in the past by a fixed number of seconds
# ($(( $(date +%s) - 135 ))) measures nothing and is not found.
nt_find() {
  awk '
    function names(s,   o) { o = ""; while (match(s, /\$\{?[A-Za-z_][A-Za-z0-9_]*/)) { o = o " " substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH) } gsub(/[${]/, "", o); return o }
    { line[NR] = $0 }
    /^[ \t]*#/ { next }  # a comment measures nothing
    /^[ \t]*[A-Za-z_][A-Za-z0-9_]*=/ { v = $0; sub(/^[ \t]*/, "", v); sub(/=.*/, "", v); last = v; lastn = NR }
    /\$\(date \+%s\)\)? *- *\$?[A-Za-z_]/ {
      if (match($0, /[A-Za-z_][A-Za-z0-9_]*=\$\(\( *\$\(date \+%s\) *- *\$?[A-Za-z_]/)) { v = substr($0, RSTART, RLENGTH); sub(/=.*/, "", v); measured[v] = 1 }
      else if (last != "" && NR - lastn <= 3) measured[last] = 1
      if ($0 ~ /\$\(\( *\$\(date \+%s\) *- *\$?[A-Za-z_][A-Za-z0-9_]* *\)\) *-(le|lt|ge|gt) +[0-9]/) hit[NR] = 1
    }
    END {
      for (i = 1; i <= NR; i++) {
        if (line[i] !~ /-(le|lt|ge|gt) +[0-9]/ || line[i] ~ /^[ \t]*#/) continue
        s = line[i]
        # A value quoted (its expansion may hold spaces: "${v#* }") or bare, then the comparison with a number.
        while (match(s, /("\$\{?[A-Za-z_][A-Za-z0-9_]*[^"]*"|\$\{?[A-Za-z_][A-Za-z0-9_]*\}?) +-(le|lt|ge|gt) +[0-9]/)) {
          t = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
          k = split(names(t), w, " "); for (j = 1; j <= k; j++) if (w[j] in measured) hit[i] = 1
        }
      }
      for (i = 1; i <= NR; i++) if (i in hit) print i ": " line[i]
    }'
}
# No test of this shape is known; nothing may join them.
eq "no test compares a number taken from the clock with a number of seconds" "" "$(suite_text "$root/tests/run.sh" | nt_find)"
eq "the old forms of the capped-call and publish tests are found, a start set in the past is not" "3 4" "$(nt_find < "$fx/time-gated/old-forms.txt" | cut -d: -f1 | tr '\n' ' ' | sed 's/ $//')"
# #3951: a stand-in that sleeps a few fixed seconds, set against an allowance or limit in seconds in the same block, is a
# race against the clock: on a busy machine the sleep ends before the allowance is looked at again, the step finishes, and
# a check that expects "ran out of time" fails (it did, on the build machines). A stand-in for a step that is too slow waits
# for something the test controls (a file it makes) instead. Found: a line that writes a script holding a whole-line
# `sleep 1` to `sleep 9`, in a block that also sets a number of seconds as an allowance, limit, timeout or budget. A
# longer sleep is a step that never finishes, and a line marked `# waits-on-clock-ok: reason` is a wait that races nothing.
st_find() {
  awk '
    /^section / { sec++ }
    /^[ \t]*#/ { next }
    /(printf|echo) .*sleep [1-9]([^0-9;]|$)/ && !/waits-on-clock-ok/ { hit[NR] = sec; text[NR] = $0 }
    /(SECONDS|LIMIT|TIMEOUT|ALLOWANCE|BUDGET)=[0-9]/ { allow[sec] = 1 }
    END { for (i = 1; i <= NR; i++) if ((i in hit) && allow[hit[i]]) print i ": " text[i] }'
}
eq "no test sets a stand-in that sleeps a few seconds against an allowance in seconds" "" "$(suite_text "$root/tests/run.sh" | st_find)"
eq "the old form of the slow step is found, and a plain sleep, a long one, a marked one and the new form are not" "4" "$(st_find < "$fx/time-gated/slow-stand-ins.txt" | cut -d: -f1 | tr '\n' ' ' | sed 's/ $//')"
# #4072: the same race without a clock reading: a fixed number of seconds given to something to get ready (a bound of a few
# seconds on a chain of processes), and the test then fails if what it started had not got far enough. A busy machine has not.
# The bound has to be fired by the test once what it started says it is ready, so a literal bound under a minute whose next
# few lines read a marker with -s is found; a long bound, fired by the test, is not.
nt_ready_find() {
  awk '
    { line[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        if (line[i] ~ /^[ \t]*#/) continue
        if (line[i] !~ /(plan_bound_run( --errs)?|timeout( -k [0-9]+)?) +[0-9]+ /) continue
        s = line[i]; sub(/.*(plan_bound_run( --errs)?|timeout( -k [0-9]+)?) +/, "", s); sub(/ .*/, "", s)
        if (s + 0 >= 60) continue
        for (j = i + 1; j <= i + 4 && j <= NR; j++) if (line[j] ~ /\[ -s /) { print i ": " line[i]; break }
      }
    }'
}
eq "no test gives a few seconds to what it started to get ready and fails if it was not" "" "$(suite_text "$root/tests/run.sh" | nt_ready_find)"
eq "the old plan-bound form is found, a long bound fired by the test is not" "2" "$(nt_ready_find < "$fx/time-gated/old-ready-forms.txt" | cut -d: -f1 | tr '\n' ' ' | sed 's/ $//')"

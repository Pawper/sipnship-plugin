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
# Three older tests of this shape are known until #3991 changes them; nothing new may join them.
eq "no test compares a number taken from the clock with a number of seconds" "" "$(suite_text "$root/tests/run.sh" | nt_find | grep -vE 'gb_start|tt_start|ld_t')"
eq "the old forms of the capped-call and publish tests are found, a start set in the past is not" "3 4" "$(nt_find < "$fx/time-gated/old-forms.txt" | cut -d: -f1 | tr '\n' ' ' | sed 's/ $//')"

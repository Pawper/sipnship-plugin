# Which of a project's own workflows fail every time, sourced by
# workflow-breaks.sh. Pure: text in, text out.

# workflow_failing RUNS NOW
# RUNS is one finished run per line: "path<TAB>conclusion<TAB>created_epoch<TAB>id"
# (any order). NOW is epoch seconds. Print "path<TAB>count<TAB>since_epoch<TAB>id"
# for each workflow whose newest runs are all failures: five in a row, or two or
# more reaching back an hour, with no success between. id is the newest failed
# run's. One failed run alone is not "every time". A cancelled or skipped run
# ran nothing, so it neither counts nor ends the run of failures.
workflow_failing() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' 'NF >= 3' | sort -t"$(printf '\t')" -k1,1 -k3,3nr | awk -F'\t' -v now="$2" '
    ($1 in ended) { next }
    $2 == "success" { ended[$1] = 1; next }
    $2 == "failure" || $2 == "startup_failure" || $2 == "timed_out" {
      if (!($1 in n)) { newest[$1] = $4; order[++k] = $1 }
      n[$1]++; since[$1] = $3
    }
    END {
      for (i = 1; i <= k; i++) { p = order[i]
        if (n[p] >= 5 || (n[p] >= 2 && now - since[p] >= 3600)) printf "%s\t%d\t%d\t%s\n", p, n[p], since[p], newest[p] }
    }'
}

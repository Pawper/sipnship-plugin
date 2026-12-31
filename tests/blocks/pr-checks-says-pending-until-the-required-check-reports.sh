section 'pr-checks says pending until the required check reports'
# Right after a push a head can carry only the quick runs, already ended, and no required check yet. That is pending,
# as the queue reads it, never green (#7088). A fake gh stands for GitHub; Maya's rooftop-garden app.
rq_dir=$(mktemp -d "${TMPDIR:-/tmp}/rq-XXXXXX"); mkdir -p "$rq_dir/bin"
cat > "$rq_dir/bin/gh" <<'RQGHEOF'
#!/bin/sh
case "$*" in
  *pulls/41*) echo aaaa41 ;;
  *actions/runs\?head_sha=*) printf '7001\t2026-03-02T09:00:00Z\n' ;;
  *actions/runs/7001/jobs*) cat "$RQ_DIR/jobs" ;;
  *) : ;;
esac
RQGHEOF
chmod +x "$rq_dir/bin/gh"
# rq_read JOBS [REQUIRED-NAME]: one reading, "EXIT ROLLUP SAID", SAID counting the line that names the missing check.
rq_read() {
  printf '%b' "$1" > "$rq_dir/jobs"; rq_code=0
  rq_out=$(cd "$rq_dir" && PATH="$rq_dir/bin:$PATH" RQ_DIR=$rq_dir QUEUE_SUMMARY_CHECK=${2:-} SIPNSHIP_BUDGET_LOG="$rq_dir/log" sh "$root/templates/scripts/pr-checks.sh" 41 2>/dev/null) || rq_code=$?
  printf '%s %s %s' "$rq_code" "$(printf '%s\n' "$rq_out" | tail -n 1)" "$(printf '%s\n' "$rq_out" | grep -c 'has not reported on this commit yet')"
}
eq "only the quick runs ended and no required check yet reads pending" "2 pending 1" "$(rq_read 'wake\tsuccess\t1\nproof\tskipped\t2\n')"
eq "checks passed with the summary still to come reads pending" "2 pending 1" "$(rq_read 'classify\tsuccess\t1\nchecks\tsuccess\t2\n')"
eq "the required check reported makes it green" "0 green 0" "$(rq_read 'checks\tsuccess\t1\nCI passed\tsuccess\t2\n')"
eq "a failure before the required check reports stays red" "1 red 0" "$(rq_read 'checks\tfailure\t0\n')"
eq "a project that names its required check waits for that one" "2 pending 1|0 green 0" "$(rq_read 'CI passed\tsuccess\t1\n' 'All clear')|$(rq_read 'All clear\tsuccess\t1\n' 'All clear')"
rm -rf "$rq_dir"

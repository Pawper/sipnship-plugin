section 'the queue lock file has exactly one holder'
# #4496: two queues starting in the same instant both read "no lock" and both wrote. The take is
# now one exclusive step (queue/file-lock.sh). Several real processes race for one lock file.
ql_dir=$(mktemp -d)
ql_q="$root/templates/scripts/ci/queue"
cat > "$ql_dir/claim.sh" <<QLS
#!/bin/sh
. "$ql_q/rules-drain.sh"; . "$ql_q/file-lock.sh"
lock_file="\$1"; mode=drain
while [ ! -f "\$2" ]; do :; done
queue_lock_claim && { echo "\$\$" >> "\$3"; sleep 1; }
QLS
# ql_race LOCKFILE N: N processes released together; prints how many won.
ql_race() {
  rm -f "$ql_dir/go" "$ql_dir/won"; ql_i=0; ql_pids=""
  while [ "$ql_i" -lt "$2" ]; do sh "$ql_dir/claim.sh" "$1" "$ql_dir/go" "$ql_dir/won" & ql_pids="$ql_pids $!"; ql_i=$((ql_i + 1)); done
  : > "$ql_dir/go"; wait $ql_pids
  [ -f "$ql_dir/won" ] && wc -l < "$ql_dir/won" | tr -d ' ' || echo 0
}
ql_round=1; ql_bad=""
while [ "$ql_round" -le 8 ]; do rm -f "$ql_dir/lock"; [ "$(ql_race "$ql_dir/lock" 8)" = 1 ] || ql_bad="$ql_bad $ql_round"; ql_round=$((ql_round + 1)); done
eq "eight queues starting together on no lock: exactly one holds it, in each of eight rounds" "" "$ql_bad"
eq "the winner's record keeps its fields: pid, start and mode" "yes" "$(awk -F'\t' 'NF == 3 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 == "--drain" { print "yes" }' "$ql_dir/lock")"
ql_round=1; ql_bad=""
while [ "$ql_round" -le 8 ]; do
  printf '%s\t%s\t%s\n' 99999999 1000 --drain > "$ql_dir/lock"
  [ "$(ql_race "$ql_dir/lock" 8)" = 1 ] || ql_bad="$ql_bad $ql_round"; ql_round=$((ql_round + 1))
done
eq "a dead holder's lock is taken over by exactly one of eight, in each of eight rounds" "" "$ql_bad"
eq "and no guard file is left behind" "no" "$([ -e "$ql_dir/lock.brk" ] && echo yes || echo no)"
printf '%s\t%s\t%s\n' "$$" "$(date +%s)" --batch > "$ql_dir/lock"
eq "a lock whose holder is alive is never taken" "0" "$(ql_race "$ql_dir/lock" 4)"
eq "and its record is untouched" "--batch" "$(cut -f3 "$ql_dir/lock")"
eq "take_lock claims the lock before it writes, and says so on a loss" "1 1" "$(grep -c 'queue_lock_claim || queue_lock_lost' "$root/templates/scripts/ci/queue/state.sh") $(grep -c 'Another queue is running' "$ql_q/file-lock.sh")"
eq "the project's copy of the lock file part is the plugin's shipped one" "same" "$(cmp -s "$ql_q/file-lock.sh" "$root/../scripts/ci/queue/file-lock.sh" 2>/dev/null && echo same || echo "no: or the project has no copy here")"
rm -rf "$ql_dir"

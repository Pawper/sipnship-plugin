section 'the queue counts the wait from ready to landed'
. "$root/templates/scripts/ci/queue/timing.sh"
eq "the wait is the seconds from ready to landed" "540" "$(timing_wait 1000 1540)"
eq "a missing ready time waits nothing, never a made-up wait" "0 0" "$(timing_wait '' 1540) $(timing_wait 1000 '')"
eq "a landing before its ready time waits nothing" "0" "$(timing_wait 2000 1500)"
eq "a landed row carries the change, both times, the wait and its quick checks" "501	1000	1540	540	95" "$(timing_row 501 1000 1540 95)"
tm_rows=$(printf '501\taaa\t1000\t95\n502\tbbb\t1100\t80\n501\tccc\t1900\t70\n')
eq "a change pushed and ready again counts from its newest commit" "501	ccc	1900	70" "$(timing_ready_of "$tm_rows" 501)"
eq "a commit already recorded as ready is not recorded twice" "yes no" "$(timing_seen "$tm_rows" 502 bbb) $(timing_seen "$tm_rows" 502 zzz)"
tm=$(mktemp -d)
printf '501\taaa\t1000\t95\n' > "$tm/ready.tsv"
( flaky_dir="$tm"; timing_landed 501; timing_landed 999 )
eq "a landing writes one row with its wait, and one never seen ready has a zero wait" "yes yes" "$(awk -F'\t' '$1 == 501 && $2 == 1000 && $5 == 95 && $4 > 0 { f = 1 } END { print f ? "yes" : "no" }' "$tm/timing.tsv") $(awk -F'\t' '$1 == 999 && $4 == 0 { f = 1 } END { print f ? "yes" : "no" }' "$tm/timing.tsv")"
eq "the queue records ready each round" "1" "$(grep -c 'timing_ready "\$open"' "$root/templates/scripts/ci/merge-queue.sh")"
# Settling a landed change writes its row, run rather than searched for (specs/046, step 14).
printf '502\tbbb\t1000\t80\n' > "$tm/ready.tsv"; : > "$tm/timing.tsv"
( . "$root/templates/scripts/ci/queue/settle.sh"; flaky_dir=$tm; unset -f queue_note_post 2>/dev/null; settle_issues() { :; }; settle_unit_issues() { :; }; settle_merged 502 )
eq "settling a landed change writes its wait" "1" "$(awk -F'\t' '$1 == 502 && $2 == 1000' "$tm/timing.tsv" | grep -c .)"
eq "the copies under the templates are the queue's own" "yes" "$(for f in queue/timing queue/settle merge-queue; do cmp -s "$root/../scripts/ci/$f.sh" "$root/templates/scripts/ci/$f.sh" || { echo "no $f"; exit; }; done; echo yes)"


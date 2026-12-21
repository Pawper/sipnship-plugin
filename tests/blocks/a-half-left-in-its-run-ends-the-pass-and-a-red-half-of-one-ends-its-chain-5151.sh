section 'a half left in its run ends the pass, and a red half of one ends its chain (queue)'
# One pass settled a red half of one change, cut a batch of one for the next name in that half's chain, asked for its
# full run, and then landed another change alone under it (#5151). Maya's rooftop-garden app: red batch of six, its
# first half #41 "Frost alerts" alone, the rest of its chain #42 "Water the beds", #43 "Shade the seedlings",
# #44 "Mulch the paths", #45 "Label the herbs", #46 "Seed list"; #47 "Pick a theme" must land alone.
hf_q="$root/templates/scripts/ci/queue"
hf_dir=$(mktemp -d)
hf_env() {
  flaky_dir=$hf_dir/q; mkdir -p "$flaky_dir"; round=1; base=main; settled=""; members=""; in_run=""
  say() { echo "$*"; }
  queue_note_post() { :; }
  batch_line() { :; }
  close_pr() { printf 'closed %s\n' "$1" >> "$hf_dir/calls"; }
  gh_write() { return 0; }
  latest_run() { printf '501\tcompleted\n'; }
  check_lines() { printf 'ci\tfailure\nCI passed\tfailure\n'; }
  gh() { case "$*" in *"/pulls/"*"title"*) echo "a change" ;; esac; }
  old_batch_wake_note() { printf '<!-- merge-queue:halving sib:42|sib:43|sib:44,45,46 -->\n<!-- merge-queue:halving-why frost.test: warns at dawn -->\n<!-- merge-queue:wake -->\n'; }
  batch_red() { printf 'batch_red [%s]\n' "$(printf '%s' "$2" | cut -f1 | tr '\n' ' ' | sed 's/ $//')" >> "$hf_dir/calls"; }
  halving_advance() { printf 'advance [%s] prev=%s\n' "$1" "$2" >> "$hf_dir/calls"; }
}
# The red half: a batch of one, #41, whose note carries the rest of the chain.
hf_red() { ( . "$hf_q/rules-batch.sh"; . "$hf_q/halving.sh"; . "$hf_q/wake-batch.sh"; hf_env; carried=""; eval "$1"; old_batch_red 905 "$2" shaX ) 2>&1; }
rm -rf "$hf_dir"/*; hf_said=$(hf_red ':' '41')
eq "a half of one change that went red alone is the change that broke the batch: its chain does not go on" "0" "$(grep -c '^advance' "$hf_dir/calls" 2>/dev/null | awk '{ print $1 }')"
eq "and the pass says the rest go back into the round with every other green change" "1" "$(printf '%s\n' "$hf_said" | grep -c '#41 went red alone.*The other 5 (#42 #43 #44 #45 #46) are not suspected and go into the next batch together')"
rm -rf "$hf_dir"/*; hf_red ':' '41 42' >/dev/null
eq "a half of two or more still goes on with its chain when the halving did not take it, as before" "yes" "$(grep -q 'advance \[sib:42|sib:43|sib:44,45,46\] prev=1' "$hf_dir/calls" && echo yes)"
rm -rf "$hf_dir"/*; hf_red 'batch_red() { printf "batch_red\n" >> "$hf_dir/calls"; : > "$flaky_dir/half.chain-taken"; }' '41' >/dev/null
eq "a half of one whose batch_red took the chain itself is left to it" "0" "$(grep -c '^advance' "$hf_dir/calls" 2>/dev/null | awk '{ print $1 }')"

# The pass after a half is left for a wake: the new batch is read, and it is in its run, so the pass ends.
hf_after() { ( . "$hf_q/rules-batch.sh"; . "$hf_q/wait.sh"; . "$hf_q/wake-batch.sh"; hf_env; settled=" 905 41"; members=""
    turn_open_batches() { turn_batches=$(printf '%s\n' $hf_batches); }
    batch_close_held() { return 1; }; old_batch_settle() { printf 'settle %s\n' "$1" >> "$hf_dir/calls"; members="$members 42 $1"; in_run="$in_run $1"; }
    eval "$1"; drain_settle_new_halves; echo "members=[$(echo $members)] in_run=[$(echo $in_run)] half.left=$(test -f "$flaky_dir/half.left" && echo yes || echo no)"
    if batch_in_run_ends "$members" 1 >/dev/null; then echo ends; else echo goes-on; fi ) 2>&1; }
rm -rf "$hf_dir"/*; hf_batches="905 906"
hf_said=$(hf_after 'mkdir -p "$flaky_dir"; : > "$flaky_dir/half.left"')
eq "a half left in its run is settled at once: only the new batch, never one the drain already settled" "settle 906" "$(cat "$hf_dir/calls" 2>/dev/null)"
eq "its members and itself are the drain's in-run batches, and the half's mark is cleared" "yes" "$(printf '%s\n' "$hf_said" | grep -q 'members=\[42 906\] in_run=\[906\] half.left=no' && echo yes)"
eq "so the pass ends before any round merges or batches anything" "ends" "$(printf '%s\n' "$hf_said" | grep -x 'ends\|goes-on')"
rm -rf "$hf_dir"/*; hf_said=$(hf_after ':')
eq "no half left, nothing read again and nothing settled twice" "0 goes-on" "$(cat "$hf_dir/calls" 2>/dev/null | grep -c settle) $(printf '%s\n' "$hf_said" | grep -x 'ends\|goes-on')"

# The wiring: the drain settles a new half between the settling of open batches and the check that ends the pass.
for hf_f in "$root/templates/scripts/ci/merge-queue.sh"; do
  eq "merge-queue.sh settles a new half after the open batches and before it asks whether a batch is in its run" "1" "$(awk '/old_batch_settle "\$bp"/ { a = NR } /drain_settle_new_halves/ { b = NR } /batch_in_run_ends "\$members"/ { c = NR } END { print (a > 0 && a < b && b < c) ? 1 : 0 }' "$hf_f")"
done
rm -rf "$hf_dir"

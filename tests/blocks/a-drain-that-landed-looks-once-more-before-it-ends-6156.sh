section 'a drain that landed looks once more, and reads on while its picture is sent (6156)'
# The sample project is Maya's rooftop-garden app: this run landed one batch (main moved from aaa), and the next change
# is still in its checks as the run is about to end.
nc_q="$root/templates/scripts/ci/queue"; nc_dir=$(mktemp -d)
nc_do() {
  ( . "$nc_q/wait.sh"; . "$nc_q/gather.sh"; . "$nc_q/state.sh"; flaky_dir=$nc_dir; base=main; d_begin=aaa; say() { echo "$*"; }
    gitb() { printf '%s\trefs/heads/main\n' "${nc_head:-bbb}"; }; eval "$1" )
}
eq "it looks once more after a landing, and only once" "yes no" \
  "$(nc_do 'if drain_look_again >/dev/null; then a=yes; else a=no; fi; if drain_look_again >/dev/null; then b=yes; else b=no; fi; echo "$a $b"')"
eq "a run that landed nothing ends as before" "no" "$(nc_head=aaa nc_do 'drain_look_again >/dev/null && echo yes || echo no')"

# The picture is held until the test releases it: the drain reads on, and the next publish goes out after it.
eq "the drain reads on while its picture is sent, and the later publish lands after it" "read-on picture:draining picture:landing" \
  "$(nc_do 'publish_now() { if [ "$1" = draining ]; then w=0; while [ ! -e "$flaky_dir/go" ] && [ $w -lt 600 ]; do sleep 0.1; w=$((w + 1)); done; else [ -z "${bp_pid:-}" ] || batch_picture_wait || return 0; fi; printf "picture:%s\n" "$1" >> "$flaky_dir/sent"; }
    drain_picture; [ -e "$flaky_dir/sent" ] || printf "read-on "; : > "$flaky_dir/go"; publish_now landing; paste -sd" " "$flaky_dir/sent"')"
eq "the drain sends its picture that way, and looks again where it would end" "1 1 0" \
  "$(grep -c 'drain_picture; gather_lap' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'end-wait) ! drain_look_again || { round=' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'publish_now draining' "$root/templates/scripts/ci/merge-queue.sh")"
eq "the fetch, the second read and the refusal checks each have their own timing line" "1 1 1" \
  "$(grep -c "b_lap \"fetching the members' heads in one fetch\"" "$nc_q/batch.sh") $(grep -c 'b_lap "#$pr: reading it again"' "$nc_q/batch.sh") $(grep -c 'b_lap "#$pr: the refusal checks"' "$nc_q/batch.sh")"
rm -rf "$nc_dir"

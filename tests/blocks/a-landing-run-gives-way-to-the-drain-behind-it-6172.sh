section 'a landing run gives way to the drain behind it, and a lap names its calls (6172)'
# Maya's rooftop-garden app: this run landed a batch (main moved from aaa) and reaches its end.
gw_q="$root/templates/scripts/ci/queue"; gw_dir=$(mktemp -d)
gw_do() {
  ( . "$gw_q/budget.sh"; . "$gw_q/gather-time.sh"; base=main; say() { echo "$*"; }
    gitb() { printf '%s\trefs/heads/main\n' "${gw_head:-bbb}"; }
    # The mark as GitHub keeps a ref: made only when not there, gone when deleted.
    gh_write() { case "$*" in *"-X POST"*) [ "${gw_mark:-}" != refused ] && [ ! -e "$gw_dir/ref" ] && : > "$gw_dir/ref" ;; *"-X DELETE"*) rm -f "$gw_dir/ref" ;; esac; }; gh() { [ "${gw_queued:-1}" != unread ] || return 1; echo "${gw_queued:-1}"; }; eval "$1" )
}
eq "landed with a drain queued behind: the end steps are left to it" "yes" "$(gw_do 'drain_tail_left 100 160 25 aaa')"
eq "the drain behind also lands with one behind it: it does them itself, and the one after may leave them again" "no yes no" \
  "$(gw_do 'drain_tail_left 100 160 25 aaa') $(gw_do 'drain_tail_left 100 160 25 aaa') $(gw_do 'drain_tail_left 100 160 25 aaa')"
rm -f "$gw_dir/ref"
eq "a mark that cannot be written leaves nothing" "no no" "$(gw_mark=refused gw_do 'drain_tail_left 100 160 25 aaa') $(gw_mark=refused gw_do 'drain_tail_left 100 160 25 aaa')"
eq "nothing queued, nothing landed, or runs that cannot be read: done as before" "no no no" \
  "$(gw_queued=0 gw_do 'drain_tail_left 100 160 25 aaa') $(gw_head=aaa gw_do 'drain_tail_left 100 160 25 aaa') $(gw_queued=unread gw_do 'drain_tail_left 100 160 25 aaa')"
eq "over the budget they are left as before" "yes" "$(gw_queued=0 gw_do 'drain_tail_left 100 9000 25 aaa')"
printf '%s\n' 'pulls/7' 'pulls/40' 'pulls/40' 'pulls/42' 'commits/1111111111111111111111111111111111111111/status' 'pr view' > "$gw_dir/ticks"
eq "a lap's calls are named, the most frequent first, numbers and commits as N, earlier laps left out" "3 pulls/N, 1 commits/N/status, 1 pr view" \
  "$(gw_do "QUEUE_GH_TICKS='$gw_dir/ticks' gather_lap_names 1")"
eq "the drain asks at its end, and a yes counts as past the budget for the steps after" "1" "$(grep -c 'drain_tail_left .* || d_start=0' "$root/templates/scripts/ci/merge-queue.sh")"
rm -rf "$gw_dir"

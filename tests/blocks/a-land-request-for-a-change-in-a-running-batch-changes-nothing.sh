section 'a land request for a change a running batch carries changes nothing, and one unmet in its hour ends once (queue, #5092)'
# The sample project is Maya's rooftop-garden app: batch 900 is in its full run and carries 40 "Water the beds";
# 41 "Shade the seedlings" is carried by no batch.
lr_q="$root/templates/scripts/ci/queue"
lr_dir=$(mktemp -d)
lr_src() {
  . "$root/templates/scripts/ci/batch-lib.sh"; . "$lr_q/rules-serial.sh"; . "$lr_q/turn.sh"; . "$lr_q/answer.sh"; . "$lr_q/requests.sh"
  tab=$(printf '\t'); flaky_dir=$lr_dir/q; mkdir -p "$flaky_dir"; here=$root/templates/scripts/ci
  say() { printf '%s\n' "$*" >> "$lr_dir/said"; }
  requests_road_set() { req_road=none; }
  turn_batch_live() { cat "$lr_dir/live" 2>/dev/null || echo live; }
  gh() {
    printf '%s\n' "$*" >> "$lr_dir/gh.calls"
    [ ! -f "$lr_dir/down" ] || { echo "HTTP 502" >&2; return 1; }
    case "$*" in
      *"pulls?state=open"*) echo 900 ;;
      *"/pulls/900"*) printf -- '<!-- merge-queue:batch -->\n- #40 Water the beds\n' ;;
    esac
    return 0
  }
}
lr_run() { rm -rf "$lr_dir/q" "$lr_dir/said" "$lr_dir/live" "$lr_dir/down" "$lr_dir/gh.calls"; mkdir -p "$lr_dir/q"; (set -e; lr_src; eval "$1") 2>&1; echo "rc=$?"; }
lr_has() { printf '%s\n' "$2" | grep -c -F -- "$1" || true; }
lr_req() { printf 'r1\tland-now\t40\tmaya\n'; }
lr_out=$(lr_run 'requests_drop_carried "$(lr_req)"; echo "kept=$(cat "$flaky_dir/requests.kept")"; echo "done=$(cat "$flaky_dir/requests.done")"; cat "$lr_dir/said"')
eq "a land now for a member of a batch in its run is answered already landing and not kept" "1" "$(lr_has 'request: land-now #40: already-landing' "$lr_out")"
eq "its request is ended: it is recorded as done and not kept for the round" "11" "$(lr_has "done=r1" "$lr_out")$(lr_has "kept=" "$lr_out")"
lr_out=$(lr_run 'requests_drop_carried "$(printf "r2\tland-next\t41\tmaya\n")"; echo "kept=$(cat "$flaky_dir/requests.kept")"')
eq "a land next for a change no batch carries stays" "1" "$(lr_has 'kept=r2' "$lr_out")"
lr_out=$(lr_run 'printf "over\n" > "$lr_dir/live"; requests_drop_carried "$(lr_req)"; echo "kept=$(cat "$flaky_dir/requests.kept")"')
eq "a batch no longer in its run does not hold the request: it stays" "1" "$(lr_has 'kept=r1' "$lr_out")"
lr_out=$(lr_run 'touch "$lr_dir/down"; requests_drop_carried "$(lr_req)"; echo "kept=$(cat "$flaky_dir/requests.kept")"')
eq "batches that could not be read are never taken as carrying it: it stays" "1" "$(lr_has 'kept=r1' "$lr_out")"
lr_out=$(lr_run 'printf "r1\n" > "$flaky_dir/requests.done"; requests_drop_carried "$(lr_req)"; echo "kept=$(cat "$flaky_dir/requests.kept")"')
eq "a request already answered is not answered again" "0" "$(lr_has 'already-landing' "$lr_out")"
rm -rf "$lr_dir" "$lr_dir.keep" 2>/dev/null || true

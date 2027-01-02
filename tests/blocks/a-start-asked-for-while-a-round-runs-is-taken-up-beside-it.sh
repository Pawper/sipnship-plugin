section 'a start asked for while a round runs is taken up beside it (#7446)'
# The work job against a stand-in for GitHub and for the tick: run 9002 waits behind this job, its look done.
jb_dir=$(mktemp -d); mkdir -p "$jb_dir/bin" "$jb_dir/home" "$jb_dir/.scratch/drive"
# A repository of its own with a remote, as a runner's checkout has: what a job takes up is kept outside it, under home.
git -C "$jb_dir" init -q && git -C "$jb_dir" remote add origin https://example.test/rooftop-garden.git
cat > "$jb_dir/bin/gh" <<'GHEOF'
#!/bin/sh
url=$2
case "$url" in
  *"runs?status=pending"*) cat "$FAKE/pending" 2>/dev/null ;;
  *"runs?status=in_progress"*) cat "$FAKE/running" 2>/dev/null ;;
  *"/runs/9002/jobs") printf 'look\tcompleted\tsuccess\t-\ndrive\tpending\t-\t-\n' ;;
  *"/runs/9003/jobs") printf 'look\tqueued\t-\t-\n' ;;
  *"/runs/9001/jobs") printf 'look\tcompleted\tsuccess\t-\ndrive\tin_progress\t-\t%s\n' "$(cat "$FAKE/since")" ;;
esac
GHEOF
cat > "$jb_dir/tick.sh" <<'TICKEOF'
echo "tick ${SIPNSHIP_WAKE_JOIN:-first}" >> "$FAKE/ticks"
[ "${SIPNSHIP_WAKE_JOIN:-}" = yes ] && exit "${JOIN_RC:-0}"
echo approved > .scratch/drive/approval.txt
# The first tick stays at work until the one beside it has started, six seconds at most.
for jb_i in 1 2 3 4 5 6; do grep -q 'tick yes' "$FAKE/ticks" && break; sleep 1; done
sleep 1
TICKEOF
chmod +x "$jb_dir/bin/gh"; printf '9003\n9002\n' > "$jb_dir/pending"
jb_run() { (cd "$jb_dir" && : > ticks && FAKE="$jb_dir" PATH="$jb_dir/bin:$PATH" SIPNSHIP_HOME="$jb_dir/home" GITHUB_RUN_ID="$1" WORK_TICK="$jb_dir/tick.sh" WORK_POLL_SECONDS=1 WORK_STEP_SECONDS=1 WORK_SETTLE_MINUTES=0 sh "$root/scripts/drive/work-ticks.sh" > "out-$1" 2>&1); echo $?; }
eq "the running job starts one tick beside its own for the run waiting behind it, once, and ends well" "0|tick first tick yes" "$(jb_run 9001)|$(tr '\n' ' ' < "$jb_dir/ticks" | sed 's/ $//')"
eq "and says so in plain words" "1" "$(grep -c 'so they start now, beside the running round' "$jb_dir/out-9001")"
eq "the waiting run, when its own job starts, starts nothing twice" "0||1" "$(jb_run 9002)|$(cat "$jb_dir/ticks")|$(grep -c 'took up the agents this run asked for' "$jb_dir/out-9002")"
rm -rf "$jb_dir/home"; mkdir -p "$jb_dir/home"
eq "a tick beside the round that failed took nothing up, so the waiting run still does its work" "0|0|tick first" "$(JOIN_RC=1 jb_run 9001)|$(jb_run 9002)|$(tr '\n' ' ' < "$jb_dir/ticks" | sed 's/ $//')"
rm -rf "$jb_dir/home"; mkdir -p "$jb_dir/home"
eq "past the hour, a start is left to the job that waits" "0|tick first" "$(WORK_JOIN_MINUTES=0 jb_run 9001)|$(tr '\n' ' ' < "$jb_dir/ticks" | sed 's/ $//')"

# What the next round's note says of a start a look asked for.
echo 9001 > "$jb_dir/running"
jb_why() { date -u -d "@$(($(date +%s) - $1))" +%Y-%m-%dT%H:%M:%SZ > "$jb_dir/since"; (cd "$jb_dir" && . "$root/scripts/drive/short-looks-lib.sh" && . "$root/scripts/drive/work-ticks-lib.sh" && FAKE="$jb_dir" PATH="$jb_dir/bin:$PATH" SIPNSHIP_RUNNER_WAKE=1 GITHUB_RUN_ID=9002 work_start_why); }
eq "with a round running, the reason says its machine takes the agents up" "a round is already running; its machine takes these agents up within a few minutes" "$(jb_why 300)"
eq "with one running past the hour, it waits for that round to finish" "waits for the round that is running to finish" "$(jb_why 4000)"
: > "$jb_dir/running"
eq "with none running, no agent was sent" "the last look asked for a start, and no agent was sent for this one; the next look tries again" "$(jb_why 300)"
eq "the wake check does not plan again in a tick beside a running round, and says so" "1 1" "$(grep -c 'wc_join=$(work_join)' "$root/scripts/drive/wake-check.sh") $(SIPNSHIP_WAKE_JOIN=yes sh -c ". '$root/scripts/drive/work-ticks-lib.sh'; work_join" | grep -c 'is not made again')"
rm -rf "$jb_dir"
block_end

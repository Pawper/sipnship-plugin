section 'the queue'"'"'s look tries the faster place by itself, and moves nothing (spec 047)'
# Maya's rooftop-garden app: the queue runs on Windows and a Linux landing place stands idle. The look starts the
# rehearsal there, once a day at most, and remembers a pass.
pt_s="$root/templates/scripts/ci/queue/place-try.sh"; pt_w="$root/templates/.github/workflows/queue-drain.yml"
pt_dir=$(mktemp -d "$root/../.scratch/pt.XXXXXX"); mkdir -p "$pt_dir/bin"
cat > "$pt_dir/bin/gh" <<'PTGH'
#!/bin/sh
case "$*" in
  *"-X POST"*/git/refs*) [ -z "$PT_NO_MARK" ] || exit 1; printf '%s\n' "$*" | sed 's/.*ref=\([^ ]*\).*/mark \1/' >> "$PT_DIR/did" ;;
  *"-X DELETE"*) printf '%s\n' "$*" | sed 's/.*git\//unmark /' >> "$PT_DIR/did" ;;
  *"-X POST"*dispatches*) printf '%s\n' "$*" | sed 's/.*dispatches /start /' >> "$PT_DIR/did" ;;
  *matching-refs*) echo asked >> "$PT_DIR/asked"; printf '%s\n' $PT_REFS ;;
  *actions/runners*) printf '%s\n' "$PT_RUNNERS" ;;
  *runs/88/jobs*) printf '%s\n' self-hosted $PT_LABELS ;;
  *event=workflow_dispatch*) printf '%s\n' $PT_PASSED ;;
  *workflows/queue-drain.yml/runs*) printf '%s\n' 5 $PT_GOING ;;
esac
PTGH
chmod +x "$pt_dir/bin/gh"
pt_idle=$(printf 'online\tfalse\tlinux-landing')
pt_run() { # VAR=value ...: what the look did
  : > "$pt_dir/did"; : > "$pt_dir/asked"
  pt_said=$(env PATH="$pt_dir/bin:$PATH" PT_DIR="$pt_dir" GH_REPO=maya/garden GH_TOKEN=t GITHUB_SHA=abc GITHUB_RUN_ID=5 REF=main \
    PT_RUNNERS="$pt_idle" "$@" sh "$pt_s" 2>&1); pt_rc=$?
  sed 's/place-tried-[0-9]*/place-tried-N/' "$pt_dir/did" | tr '\n' ';'
}
pt_start='mark refs/queue/place-tried-N;start -f ref=main -f inputs[rehearse]=main -f inputs[runs_on]=linux-landing;'
eq "an idle place with no pass yet is rehearsed on, main only" "$pt_start" "$(pt_run)"
eq "a queue set to Windows is the same" "$pt_start" "$(pt_run QUEUE_RUNS_ON=windows)"
pt_run QUEUE_RUNS_ON=linux-build >/dev/null
eq "a queue already elsewhere asks nothing" "0 " "$(grep -c . "$pt_dir/asked") $(cat "$pt_dir/did")"
eq "a place that is busy, off or not there is left alone" "||" \
  "$(pt_run PT_RUNNERS="$(printf 'online\ttrue\tlinux-landing')")|$(pt_run PT_RUNNERS="$(printf 'offline\tfalse\tlinux-landing')")|$(pt_run PT_RUNNERS="$(printf 'online\tfalse\tself-hosted,linux-build')")"
eq "nothing is started while another run of the queue is going" "" "$(pt_run PT_GOING=9)"
eq "a start that cannot be remembered is not made" "" "$(pt_run PT_NO_MARK=1)"
pt_now=$(date -u +%s); pt_new="refs/queue/place-tried-$((pt_now - 600))"; pt_old="refs/queue/place-tried-$((pt_now - 90000))"
eq "one that did not pass is not repeated the same day" "" "$(pt_run PT_REFS="$pt_new")"
eq "a day later it is tried again, and the old mark goes" "mark refs/queue/place-tried-N;unmark refs/queue/place-tried-N;start -f ref=main -f inputs[rehearse]=main -f inputs[runs_on]=linux-landing;" "$(pt_run PT_REFS="$pt_old")"
eq "a passing rehearsal on the place is remembered" "mark refs/queue/place-passed;" "$(pt_run PT_REFS="$pt_new" PT_PASSED=88 PT_LABELS=linux-landing)"
eq "a pass on some other machine is not" "" "$(pt_run PT_REFS="$pt_new" PT_PASSED=88 PT_LABELS=shed)"
pt_run PT_REFS="refs/queue/place-passed $pt_new" >/dev/null
eq "for a day after the pass the look reads one thing and does nothing" "1 0 " "$(grep -c . "$pt_dir/asked") $pt_rc $(cat "$pt_dir/did")"
eq "a queue still on Windows a day after the pass takes it away and rehearses again" \
  "unmark refs/queue/place-passed;mark refs/queue/place-tried-N;unmark refs/queue/place-tried-N;start -f ref=main -f inputs[rehearse]=main -f inputs[runs_on]=linux-landing;" \
  "$(pt_run PT_REFS="refs/queue/place-passed $pt_old" PT_PASSED=88 PT_LABELS=linux-landing)"
eq "an old pass goes even while the place is off" "unmark refs/queue/place-passed;" \
  "$(pt_run PT_REFS="refs/queue/place-passed $pt_old" PT_RUNNERS="$(printf 'offline\tfalse\tlinux-landing')")"
eq "and an old rehearsal never brings it back" "" \
  "$(pt_run PT_REFS="$pt_old" PT_PASSED=88 PT_LABELS=linux-landing PT_RUNNERS="$(printf 'online\ttrue\tlinux-landing')")"
eq "a pass with no time of its own is left alone" "" "$(pt_run PT_REFS=refs/queue/place-passed)"
eq "the look runs it only when no drain is owed" "1" "$(grep -A2 -F 'name: Try the faster place' "$pt_w" | grep -cF "steps.due.outputs.skip == 'yes'")"
eq "it never writes the place setting" "0" "$(grep -c 'variable set\|actions/variables' "$pt_s")"
eq "the script and the workflow here are the templates'" "same same" \
  "$(cmp -s "$pt_s" "$root/../scripts/ci/queue/place-try.sh" && echo same) $(cmp -s "$pt_w" "$root/../.github/workflows/queue-drain.yml" && echo same)"
rm -rf "$pt_dir"
unset pt_dir pt_idle pt_said pt_rc pt_start pt_now pt_new pt_old
unset -f pt_run

section 'a queue run keeps its own copy of its scripts, and one that loses it fails the run (#7326)'
# Maya's rooftop-garden app, two runners on one computer. Git Bash's /tmp is one folder for every process of an
# account, here the first runner's temporary folder, which that runner empties at the start and end of each job. The
# second runner's queue run had copied its scripts there, and lost them half way through landing four green changes.
qt_w=$(mktemp -d); mkdir -p "$qt_w/first" "$qt_w/second"
qt_start() { (unset TMPDIR QUEUE_FROM_COPY; RUNNER_TEMP="$qt_w/$1" sh "$root/templates/scripts/ci/merge-queue.sh" --help >/dev/null 2>&1); }
qt_copies() { find "$qt_w/$1" -path '*/sipnship.*/ci/merge-queue.sh' | grep -c .; }
qt_start first; qt_start second
eq "each run's copy is in its own runner's temporary folder" "1 1" "$(qt_copies first) $(qt_copies second)"
find "$qt_w/first" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
eq "the first runner's job ends or is cancelled, and the second's copy is still whole" "0 1 1" "$(qt_copies first) $(qt_copies second) $(find "$qt_w/second" -path '*/ci/service-auth.sh' | grep -c .)"
eq "a temporary folder a person chose is left as chosen" "1" "$(mkdir "$qt_w/chosen"; (unset QUEUE_FROM_COPY; TMPDIR="$qt_w/chosen" RUNNER_TEMP="$qt_w/first" sh "$root/templates/scripts/ci/merge-queue.sh" --help >/dev/null 2>&1); qt_copies chosen)"

# A run whose copy is gone all the same: the last word says so, once, and the run does not end green.
qt_end() { # HERE STATUS -> what the run ends with
  ( . "$root/templates/scripts/ci/queue/state.sh"; queue_copy=$1; flaky_dir=$qt_w; log_file=$qt_w/log; mode=; have_lock=no; queue_step="drain rounds"
    trap queue_exit EXIT; exit "$2" ) >"$qt_w/said" 2>&1; echo "$?"
}
eq "a run that still has its scripts ends as it did" "0 0" "$(qt_end "$root/templates/scripts/ci" 0) $(grep -c . "$qt_w/said")"
eq "one whose scripts are gone fails, though nothing else did" "1" "$(qt_end "$qt_w/first" 0)"
eq "and says why in one plain line" "1" "$(grep -c "^The queue's copy of its own scripts is gone, so nothing more could land" "$qt_w/said")"
eq "a drain looks before each round, and the project's queue and the plugin's copy match" "1 same same same" "$(grep -c 'queue_scripts_here || exit 1' "$root/templates/scripts/ci/merge-queue.sh") $(cmp -s "$root/templates/scripts/ci/merge-queue.sh" "$root/../scripts/ci/merge-queue.sh" && echo same || echo differ) $(cmp -s "$root/templates/scripts/ci/queue/state.sh" "$root/../scripts/ci/queue/state.sh" && echo same || echo differ) $(cmp -s "$root/templates/scripts/ci/queue/run-copy.sh" "$root/../scripts/ci/queue/run-copy.sh" && echo same || echo differ)"
rm -rf "$qt_w"

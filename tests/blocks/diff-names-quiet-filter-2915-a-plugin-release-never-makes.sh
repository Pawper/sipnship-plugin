section 'diff_names_quiet_filter (#2915: a plugin release never makes another green change read as stale)'
eq "a release's version bump and known-template refresh alone are both left out" "" "$(. "$root/templates/scripts/ci/queue/choose.sh"; diff_names_quiet_filter "$(printf 'plugin/package.json\nplugin/templates/KNOWN.txt')")"
eq "a real code change riding with the release still counts" "plugin/scripts/sync/known-hashes.sh" "$(. "$root/templates/scripts/ci/queue/choose.sh"; diff_names_quiet_filter "$(printf 'plugin/package.json\nplugin/scripts/sync/known-hashes.sh')")"
eq "an unrelated change is untouched" "src/a.ts" "$(. "$root/templates/scripts/ci/queue/choose.sh"; diff_names_quiet_filter 'src/a.ts')"
eq "a release that only bumps its version and refreshes the known list never forces another green change to re-run" "no" "$(
  . "$root/templates/scripts/ci/queue/choose.sh"
  needs_rerun 'app' "$(classify_paths "$(diff_names_quiet_filter "$(printf 'plugin/package.json\nplugin/templates/KNOWN.txt')")" "$rules")" "$(rerun_free_classes "$rules")"
)"


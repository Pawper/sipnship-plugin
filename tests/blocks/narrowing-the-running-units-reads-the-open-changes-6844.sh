section 'narrowing the running units reads the open changes (6844)'
# A caller that only sourced running-files-lib.sh has no open_changes; narrow_running brings it in.
nr_out=$(
  here="$root/scripts/drive"
  . "$root/scripts/drive/areas-lib.sh"
  . "$root/scripts/drive/area-plan-lib.sh"
  . "$root/scripts/drive/bundle-lib.sh"
  . "$root/scripts/drive/guess-lib.sh"
  . "$root/scripts/drive/fit-lib.sh"
  . "$root/scripts/drive/clash-lib.sh"
  . "$root/scripts/drive/running-files-lib.sh"
  gh() { return 1; }
  unset RUNNING_NARROWED; unset -f open_changes unit_areas
  nr_list='a packages/a/
b packages/b/
c packages/c/
d packages/d/
e packages/e/
f packages/f/
g packages/g/'
  nr_started='x	maya	<!-- sipnship-proposal {"status":"started","units":[{"issues":[47],"areas":["a","b","c","d","e","f","g"]}],"held":[]} -->'
  narrow_running "$nr_list" "$nr_started" 2>&1
  command -v open_changes >/dev/null 2>&1 && echo "open_changes known"
)
eq "no missing-command line, and open_changes is known" "open_changes known" "$nr_out"

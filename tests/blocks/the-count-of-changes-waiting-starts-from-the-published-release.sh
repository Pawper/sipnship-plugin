section 'the count of changes waiting starts from the published release (4625, 4630)'
# Maya's rooftop-garden app is the sample: a release that landed but did not publish does not reset the count, and a
# failed release that was not the key stops holding back the next one once its repair is on main.
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/release-lib.sh"
pc_dir=$(mktemp -d)
(
  cd "$pc_dir" || exit 1
  git init -q . && git config user.email t@t && git config user.name t
  mkdir -p plugin/.claude-plugin
  bump() { printf '{\n  "version": "%s"\n}\n' "$1" > plugin/.claude-plugin/plugin.json; git add -A && git commit -q -m "Release the plugin as $1"; }
  change() { echo "$1" > "plugin/$1.txt"; git add -A && git commit -q -m "$2"; }
  bump 0.1.0; git branch -M main
  change a "water the beds (#1)"
  bump 0.1.1                       # published
  change b "plant the herbs (#2)"
  bump 0.1.2                       # landed, never published
  change c "mulch the paths (#3)"
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='v0.1.1' plugin_unreleased_count 2>/dev/null)" > c_pub
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='plugin-v0.1.1
v0.1.0' plugin_unreleased_count 2>/dev/null)" > c_both
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='' plugin_unreleased_count 2>/dev/null)" > c_none
  PLUGIN_PUBLISHED_TAGS='' plugin_unreleased_count 2> note >/dev/null
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='v9.9.9' plugin_unreleased_count 2>/dev/null)" > c_other
  printf '%s\n' "$(PLUGIN_PUBLISHED_TAGS='v0.1.2' plugin_unreleased_count 2>/dev/null)" > c_latest
  # a repair that names the failed release's issue, landed after it was opened
  change d "repair the release (#60)"; git commit -q --amend -m "repair the release (#60)" -m "Refs #50"
)
eq "the count starts from the newest published release, so the unpublished one's changes still count" "2" "$(cat "$pc_dir/c_pub")"
eq "matched by version, whatever the public tag is called" "2" "$(cat "$pc_dir/c_both")"
eq "a published release that is the latest counts only what came after" "1" "$(cat "$pc_dir/c_latest")"
eq "an empty public list falls back to the last version change here, never everything since the beginning" "1" "$(cat "$pc_dir/c_none")"
eq "and says so plainly" "yes" "$(grep -q 'could not be matched' "$pc_dir/note" && echo yes)"
eq "a public version this history does not hold falls back too" "1" "$(cat "$pc_dir/c_other")"
eq "the session brief hands the count the cached public release, so it makes no call" "yes" "$(grep -q 'PLUGIN_PUBLISHED_TAGS=' "$root/hooks/scripts/session-brief-local.sh" && echo yes)"
# 4630
eq "a failed release that was not the key says the next one goes out once the cause is repaired" "note: the last release did not publish (issue #77), so no release is proposed; the next one, 0.43.174, goes out once the cause is repaired and carries everything since" "$(release_red_say 77 0.43.174 cause)"
eq "a refused key keeps its note" "note: the last release did not publish (issue #77), so no release is proposed; the next one, 0.43.174, goes out when the key works again and carries everything since" "$(release_red_say 77 0.43.174 refused)"
eq "a failure that waits on the owner reads as a refused key" "refused" "$( ( gh() { printf 'refused\t2026-12-16T01:00:00Z\n'; }; release_red_state_of 1 | cut -f1 ) )"
pc_rep() { ( cd "$pc_dir" && release_red_repaired "$1" "$2" main ); }
eq "a repair that names the issue after it opened is on main" "yes" "$(pc_rep 50 2000-01-01T00:00:00Z)"
eq "no change names it before one does" "" "$(pc_rep 51 2000-01-01T00:00:00Z)"
eq "a number is not matched inside a longer one" "" "$(pc_rep 5 2000-01-01T00:00:00Z)"
rm -rf "$pc_dir"

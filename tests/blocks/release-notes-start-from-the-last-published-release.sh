section 'release notes start from the last published release'
# A release that landed and was never published is not one users have seen, so the next release's notes start from
# the one before it. Maya's rooftop-garden app is the sample: 0.1.0 and 0.2.0 published, 0.3.0 landed but not published.
rn_script="$root/../scripts/release-notes.sh"
if [ -f "$rn_script" ]; then
rn_dir=$(mktemp -d); rn_src=$rn_dir/garden
rn_git() { git -C "$rn_src" -c user.name=Maya -c user.email=maya@example.com "$@"; }
rn_change() { mkdir -p "$(dirname "$rn_src/$1")"; printf '%s\n' "$2" > "$rn_src/$1"; rn_git add -A; rn_git commit -q -m "$3"; }
(
  set -e
  git init -q -b main "$rn_src"
  rn_change plugin/beds.txt a "Plant the first beds (#1)"; rn_git tag plugin-v0.1.0
  rn_change plugin/water.txt b "Water every morning (#2)"; rn_git tag plugin-v0.2.0
  rn_change plugin/shade.txt c "Add a shade cloth (#3)"; rn_git tag plugin-v0.3.0
  rn_change plugin/herbs.txt d "Plant the basil (#4)"; rn_git tag plugin-v0.4.0
) >/dev/null 2>&1
rn_run() { ( cd "$rn_src" && env "$@" sh "$rn_script" plugin-v0.4.0 2>&1 ); }
rn_a=$(rn_run 'RELEASE_NOTES_PUBLISHED=v0.1.0
v0.2.0')
eq "notes start from the newest earlier release the public repository has" "yes yes yes" "$(printf '%s\n' "$rn_a" | grep -q 'since 0.2.0' && echo yes) $(printf '%s\n' "$rn_a" | grep -q 'Add a shade cloth (#3)' && echo yes) $(printf '%s\n' "$rn_a" | grep -q 'Plant the basil (#4)' && echo yes)"
eq "and 2 changes are listed, the unpublished release's and the new one's" "2 changes:" "$(printf '%s\n' "$rn_a" | grep 'changes:')"
# Versions are matched by version, not by text: 0.10.0 is newer than 0.9.0 and 0.1.0 is not a prefix of 0.10.0.
rn_b=$(rn_run 'RELEASE_NOTES_PUBLISHED=v0.1.0')
eq "a public list with only the first release starts from it" "yes" "$(printf '%s\n' "$rn_b" | grep -q 'since 0.1.0' && echo yes)"
# A list that is empty or unreadable never means everything since the beginning.
rn_c=$(rn_run 'RELEASE_NOTES_PUBLISHED=')
eq "an empty public list falls back to the newest earlier tag here, and says so" "yes yes" "$(printf '%s\n' "$rn_c" | grep -q 'since 0.3.0' && echo yes) $(printf '%s\n' "$rn_c" | grep -q 'release-notes: the public tag list could not be read or is empty' && echo yes)"
rn_d=$(rn_run 'RELEASE_NOTES_PUBLISHED=garbage')
eq "a list with no version in it is no list" "yes" "$(printf '%s\n' "$rn_d" | grep -q 'since 0.3.0' && echo yes)"
rn_e=$(rn_run 'RELEASE_NOTES_PUBLISHED=v9.9.9')
eq "a public list that holds none of our earlier tags falls back, and says so" "yes yes" "$(printf '%s\n' "$rn_e" | grep -q 'since 0.3.0' && echo yes) $(printf '%s\n' "$rn_e" | grep -q 'no earlier tag here is among' && echo yes)"
# The first release ever still works.
rn_f=$( ( cd "$rn_src" && RELEASE_NOTES_PUBLISHED=v0.1.0 sh "$rn_script" plugin-v0.1.0 2>&1 ) )
eq "the first release ever says no release is recorded before it" "yes" "$(printf '%s\n' "$rn_f" | grep -q 'No release before it is recorded' && echo yes)"
rm -rf "$rn_dir"
fi

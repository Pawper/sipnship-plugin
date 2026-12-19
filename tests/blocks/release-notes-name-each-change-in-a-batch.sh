section 'release notes name each change in a batch'
# A batch lands as one merge; the notes list its members by their own titles, never the batch or housekeeping, only
# plugin changes, each once. Maya's rooftop-garden app is the sample.
rn_script="$root/../scripts/release-notes.sh"
if [ -f "$rn_script" ]; then
rn_dir=$(mktemp -d); rn_src=$rn_dir/garden
rn_git() { git -C "$rn_src" -c user.name=Maya -c user.email=maya@example.com "$@"; }
rn_change() { mkdir -p "$(dirname "$rn_src/$1")"; printf '%s\n' "$2" > "$rn_src/$1"; rn_git add -A; rn_git commit -q -m "$3"; }
(
  set -e
  git init -q -b main "$rn_src"
  rn_change plugin/beds.txt a "Plant the first beds (#1)"; rn_git tag plugin-v0.1.0
  rn_git checkout -q -b member-two
  rn_change plugin/shade.txt c "Add a shade cloth (#3)"
  rn_git checkout -q -b member-three main
  rn_change docs/notes.txt d "Write the garden diary (#4)"
  rn_git checkout -q -b batch-two main
  rn_git merge -q --no-ff member-two -m "Merge PR #3 into batch-2026-01-01-000000: Add a shade cloth" >/dev/null
  rn_git merge -q --no-ff member-three -m "Merge PR #4 into batch-2026-01-01-000000: Write the garden diary" >/dev/null
  rn_change plugin/manifest.txt m "Merge PR #5 into batch-2026-01-01-000000: Refresh the shipped manifest"
  rn_git checkout -q main
  rn_git merge -q --no-ff batch-two -m "Merge pull request #9 from Maya/batch-2026-01-01-000000" >/dev/null
  rn_git tag plugin-v0.2.0
) >/dev/null 2>&1
rn_out=$( ( cd "$rn_src" && RELEASE_NOTES_PUBLISHED=v0.1.0 sh "$rn_script" plugin-v0.2.0 2>&1 ) )
eq "a batch lists its plugin member by its own title and number" "yes" "$(printf '%s\n' "$rn_out" | grep -q '^- Add a shade cloth (#3)$' && echo yes)"
eq "the batch itself, a change outside plugin and the manifest refresh are not listed" "no" "$(printf '%s\n' "$rn_out" | grep -qE 'batch|diary|manifest' && echo yes || echo no)"
eq "so one change is counted" "1 change:" "$(printf '%s\n' "$rn_out" | grep 'change')"
rm -rf "$rn_dir"
fi

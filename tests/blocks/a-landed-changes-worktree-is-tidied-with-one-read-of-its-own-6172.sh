section 'a landed change'"'"'s worktree is tidied with one read of its own branch (6172)'
# Maya's rooftop-garden app: the queue tidies the worktree of a change that landed. git and gh are stand-ins, so no
# repository is touched; gh writes down each call.
tw_dir=$(mktemp -d); mkdir -p "$tw_dir/bin"
cat > "$tw_dir/bin/git" <<'STUB'
#!/bin/sh
case "$*" in
  "worktree list --porcelain") printf 'worktree /w/rooftop\nbranch refs/heads/main\n\nworktree /w/watering\nbranch refs/heads/watering\n' ;;
  "rev-parse --show-toplevel") echo /w/rooftop ;;
  ls-remote*|show-ref*|symbolic-ref*) exit 1 ;;
esac
exit 0
STUB
cat > "$tw_dir/bin/gh" <<'STUB'
#!/bin/sh
printf '%s\n' "$2" >> "$TW_CALLS"
case "$2" in *"head={owner}:watering"*) printf 'merged\twatering\n' ;; esac
STUB
chmod +x "$tw_dir/bin/git" "$tw_dir/bin/gh"
tw_do() { : > "$tw_dir/calls"; TW_CALLS="$tw_dir/calls" PATH="$tw_dir/bin:$PATH" sh "$root/templates/scripts/worktrees.sh" prune --apply --branch "$1" 2>&1 | grep -E '^(removed|skipped)'; }
eq "its worktree goes, read with one call for that branch" "removed /w/watering 1 1" \
  "$(tw_do watering) $(grep -c . "$tw_dir/calls") $(grep -c 'pulls?state=closed&head={owner}:watering&per_page=100' "$tw_dir/calls")"
eq "a branch with no worktree here, as on a build machine: nothing is asked and nothing removed" " 0" \
  "$(tw_do seedlings) $(grep -c . "$tw_dir/calls")"
rm -rf "$tw_dir"

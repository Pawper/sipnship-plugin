section 'a look asks about every branch once, and reads no pull request for one already in main (#7187)'
# Maya's rooftop-garden app with about fifty ready issues, each with a branch: forty-eight are already in main (parts
# that landed), two hold work main lacks. What is counted is calls, never seconds.
ba_dir=$(mktemp -d); ba_repo="$ba_dir/garden"
git init -q -b main "$ba_repo"
git -C "$ba_repo" config user.name maya && git -C "$ba_repo" config user.email maya@example.test
echo beds > "$ba_repo/beds.txt"; git -C "$ba_repo" add -A; git -C "$ba_repo" commit -qm Beds
git -C "$ba_repo" update-ref refs/remotes/origin/main HEAD
ba_head=$(git -C "$ba_repo" rev-parse HEAD)
ba_work=$(git -C "$ba_repo" commit-tree -p "$ba_head" -m Shade "$ba_head^{tree}")
{ ba_n=1; while [ "$ba_n" -le 48 ]; do printf 'create refs/remotes/origin/issue-%s-bed %s\n' "$ba_n" "$ba_head"; ba_n=$((ba_n + 1)); done
  printf 'create refs/heads/issue-49-shade %s\ncreate refs/remotes/origin/fix-50 %s\n' "$ba_work" "$ba_work"; } | git -C "$ba_repo" update-ref --stdin
ba_facts=$(ba_n=1; while [ "$ba_n" -le 50 ]; do printf 'issue\t%s\tBed %s\tstate:ready\n' "$ba_n" "$ba_n"; ba_n=$((ba_n + 1)); done)
ba_run() { ( . "$root/scripts/drive/claim-lib.sh"; cd "$ba_repo" || exit 1
  gitb() { echo "git $1" >> "$ba_dir/calls"; git "$@"; }
  gh() { echo "gh $2" >> "$ba_dir/calls"; }
  ba_refs=$(git for-each-ref --format='%(refname:short)' refs/heads refs/remotes/origin)
  : > "$ba_dir/calls"
  branch_prs_ahead "$ba_facts" "$ba_refs" > "$ba_dir/ahead"; cp "$ba_dir/calls" "$ba_dir/first"; : > "$ba_dir/calls"
  BRANCH_PRS_AHEAD=$(cat "$ba_dir/ahead"); branch_ready_holds "$ba_facts" "$ba_refs" > "$ba_dir/holds" ) 2>&1; }
ba_run
eq "the read made ahead asks git once and GitHub only for the two branches with work" "1 2" \
  "$(grep -c '^git' "$ba_dir/first") $(grep -c '^gh' "$ba_dir/first")"
eq "the holds ask git once for all fifty and GitHub for nothing more" "1 0" \
  "$(grep -c '^git' "$ba_dir/calls") $(grep -c '^gh' "$ba_dir/calls")"
eq "the two issues whose branch holds work are still held" "49 50" "$(cut -f2 "$ba_dir/holds" | sort -n | tr '\n' ' ' | sed 's/ $//')"

git -C "$ba_repo" update-ref -d refs/remotes/origin/main
eq "with main unread every branch counts as holding work" "*" "$( . "$root/scripts/drive/claim-lib.sh"; cd "$ba_repo" && { gitb() { git "$@"; }; branches_ahead; } )"
rm -rf "$ba_dir"

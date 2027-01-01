section 'a look reads each shared list once, and starts no process for a branch in main (#7187)'
# Maya's rooftop-garden app. What is counted is calls and processes, never seconds.
sr_dir=$(mktemp -d); sr_d="$root/scripts/drive"
sr_list() { ( . "$sr_d/issue-reads-lib.sh"; ir_dir=$sr_dir; ir_shared_list "$@" && echo once || echo asked ); }
eq "the comments since a time, the open pull requests and the open issues are each asked once" "once once once" \
  "$(sr_list api --paginate 'repos/{owner}/{repo}/issues/comments?since=2026-12-31T15:00:00Z&per_page=100' --jq .) $(sr_list api 'repos/{owner}/{repo}/pulls?state=open&per_page=100' --jq .) $(sr_list api --paginate 'repos/{owner}/{repo}/issues?state=open&per_page=100')"
eq "one issue's comments, a changes-first read and a write are asked as before" "asked asked asked" \
  "$(sr_list api 'repos/{owner}/{repo}/issues/12/comments?per_page=100') $(sr_list api 'repos/{owner}/{repo}/issues/comments?since=2026-12-31T15:00:00Z&sort=updated&per_page=100') $(sr_list api -X POST 'repos/{owner}/{repo}/issues?state=open&per_page=100')"
( . "$sr_d/issue-reads-lib.sh"; ir_dir=$sr_dir; issue_reads_forget api -X POST 'repos/{owner}/{repo}/issues/12/labels' -f 'labels[]=x' )
eq "and after the plan writes, a list is asked again" "asked" \
  "$( ( . "$sr_d/issue-reads-lib.sh"; ir_dir=$sr_dir; ir_shared_list api 'repos/{owner}/{repo}/pulls?state=open&per_page=100' && echo once || echo asked ) )"

# A change handed to the line: the status the one query read is not read again.
sr_line() { ( . "$root/hooks/scripts/board-checks-lib.sh"; . "$sr_d/pr-read-lib.sh"; us=$(printf '\037'); tab=$(printf '\t')
  gh() { echo read >> "$sr_dir/reads"; }
  pr_heads=$(printf 'CK\03760\037abc\037completed\037skipped\037checks\0379\nST\03760\037abc\037failure')
  pr_head_jobs 60 abc; line_checks "$phj_lines" abc "$phj_said" ) ; }
: > "$sr_dir/reads"
eq "the line's word comes from the query, with no read of its own" "1 0" \
  "$(sr_line | grep -c "failure.*the line") $(grep -c . "$sr_dir/reads")"

sr_own=$(printf 'completed\tskipped\tdeploy\t9\ncompleted\tsuccess\tCI passed\t9')
eq "a commit that ran its own checks keeps its lines, whatever status is handed over" "$sr_own 0" \
  "$( . "$root/hooks/scripts/board-checks-lib.sh"; gh() { echo read >> "$sr_dir/reads"; }; : > "$sr_dir/reads"; line_checks "$sr_own" abc failure ) $(grep -c . "$sr_dir/reads")"

# Fifty ready issues, forty-eight with a branch already in main: the processes do not grow with them.
sr_repo="$sr_dir/garden"; git init -q -b main "$sr_repo"
git -C "$sr_repo" config user.name maya && git -C "$sr_repo" config user.email maya@example.test
echo beds > "$sr_repo/beds.txt"; git -C "$sr_repo" add -A; git -C "$sr_repo" commit -qm Beds
git -C "$sr_repo" update-ref refs/remotes/origin/main HEAD
sr_head=$(git -C "$sr_repo" rev-parse HEAD); sr_work=$(git -C "$sr_repo" commit-tree -p "$sr_head" -m Shade "$sr_head^{tree}")
{ sr_n=1; while [ "$sr_n" -le 48 ]; do printf 'create refs/remotes/origin/issue-%s-bed %s\n' "$sr_n" "$sr_head"; sr_n=$((sr_n + 1)); done
  printf 'create refs/heads/issue-49-shade %s\ncreate refs/remotes/origin/fix-50 %s\n' "$sr_work" "$sr_work"; } | git -C "$sr_repo" update-ref --stdin
sr_facts=$(sr_n=1; while [ "$sr_n" -le 50 ]; do printf 'issue\t%s\tBed %s\tstate:ready\n' "$sr_n" "$sr_n"; sr_n=$((sr_n + 1)); done)
: > "$sr_dir/starts"
( . "$sr_d/claim-lib.sh"; cd "$sr_repo" || exit 1
  gitb() { git "$@"; }; gh() { :; }
  for sr_p in sed awk sort tr grep head cut; do eval "$sr_p() { echo $sr_p >> \"$sr_dir/starts\"; command $sr_p \"\$@\"; }"; done
  branch_ready_holds "$sr_facts" "$(git for-each-ref --format='%(refname:short)' refs/heads refs/remotes/origin)" > "$sr_dir/holds" ) 2>&1
eq "two branches with work cost a few programs each, the forty-eight in main none" "2 yes" \
  "$(grep -c . "$sr_dir/holds") $([ "$(grep -c . "$sr_dir/starts")" -le 40 ] && echo yes || grep -c . "$sr_dir/starts")"
rm -rf "$sr_dir"

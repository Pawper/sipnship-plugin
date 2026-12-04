section 'serial merges, enforced by the queue'
eq "alone with nothing else ready may go" "" "$(serial_refusal '' '')"
eq "a reason always may go" "" "$(serial_refusal '81 82 83' migration)"
eq "others ready and no reason is refused, naming them" "3 other green pull request(s) are ready to land with it (#81 #82 #83); merge them together with --drain (or --batch), or give the reason this one must land alone: --serial N --because migration|conflict|must-land-alone|\"why\"" "$(serial_refusal '81 82 83 ' '')"
ro_out=$( ( base=main; tab=$(printf '	'); . "$root/templates/scripts/ci/queue/rules-serial.sh"; . "$root/templates/scripts/ci/queue/choose.sh"
  gh() { case "$*" in
    *"pulls?state=open"*) printf '82\tfalse\tsha82\tmain\n83\tfalse\tsha83\tmain\n' ;;
    *"pulls/82"*) printf 'queue:hold\036\n' ;;
    *"pulls/83"*) printf 'bug\036\n' ;;
    *) return 0 ;; esac; }
  pr_rollup() { echo green; }; pr_field() { echo MERGEABLE; }; mergeable_word() { echo "$1"; }; settle_held() { :; }
  ready_others "81" ) 2>&1 )
eq "serial counts only the green pull requests that are not held" "83" "$(printf '%s' "$ro_out" | tr -d ' ')"
eq "the reason goes in the squash title" "Fix the chime (#79) [serial: migration]" "$(serial_title 'Fix the chime' 79 migration)"
eq "no reason is alone" "Fix it (#80) [serial: alone]" "$(serial_title 'Fix it' 80 '')"
eq "three serial merges in an hour are a burst" "Main took 3 serial merges within an hour (reasons: alone, alone, migration). Pull requests that are ready together should land as one batch: sh scripts/ci/merge-queue.sh --drain." "$(serial_bursts "$(printf '3000\tC (#3) [serial: migration]\n2000\tB (#2) [serial: alone]\n1000\tA (#1) [serial: alone]\n500\tMerge pull request #9 from x/batch-1\n')")"
eq "two are not" "" "$(serial_bursts "$(printf '2000\tB (#2) [serial: alone]\n1000\tA (#1) [serial: alone]\n')")"
eq "three spread over a day are not" "" "$(serial_bursts "$(printf '20000\tC [serial: alone]\n10000\tB [serial: alone]\n1000\tA [serial: alone]\n')")"
eq "a conflict names its files" "conflicts with main in web/src/a.ts docs/product-brief.md; resolve it on the branch, then queue it again" "$(conflict_line 'web/src/a.ts
docs/product-brief.md')"
eq "a conflict with no files named still says so" "conflicts with main; resolve it on the branch, then queue it again" "$(conflict_line '')"
eq "the queue waits on the CI workflow's run, not the newest of any" "1" "$(grep -c -- '--workflow "${QUEUE_CI_WORKFLOW:-ci.yml}"' "$mq_all")"
eq "agent worktrees are a known place, not a stray folder" "Worktrees: 2 besides the main checkout, in 1 folder, and 1 made by Claude Code for dispatched agents in .claude/worktrees." "$(worktree_summary 'worktree C:/r/app
worktree C:/r/app-wt/a
worktree C:/r/app-wt/b
worktree C:/r/app/.claude/worktrees/agent-1')"


# With every ready issue held, an Auto Drive look ended "replied all and approved no goal", which read as an approval
# gone wrong (#6287). It says what everything is waiting on, with the plan's own count.
section 'a look with everything held says so instead of naming an approval (6287)'
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/wake-lib.sh"
eh_dir=$(mktemp -d); mkdir -p "$eh_dir/.scratch/drive" "$eh_dir/.claude" "$eh_dir/bin"
cat > "$eh_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t1\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) cat "$EH_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$eh_dir/bin/gh"
printf '{"name":"watering","paths":["app/watering/**"]}\n' > "$eh_dir/.claude/areas.txt"
eh_run() { (cd "$eh_dir" && EH_DIR="$eh_dir" WORKTREE_ACCESS_CHECK=off PATH="$eh_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1); }
eh_held='Proposal for Friday\nhold 214 Waits for the seed list\nhold 223 Waits on your answer on "Seed packets"\nstop: everything left waits'
eh_want='nothing: every ready issue is waiting on something (2 held), so there is no goal to start'
printf '2026-10-31T07:40:00Z\tmaya-drive\t%s\n' "$eh_held" > "$eh_dir/comments"
printf 'hold\t214\tWaits for the seed list\nstall: every ready issue is held (2), and nothing in it waits on you\n' > "$eh_dir/.scratch/drive/plan.txt"
eh_out=$(eh_run)
eq "a proposal with every issue held says everything ready is waiting, with the plan's count" "$eh_want" "$eh_out"
eq "the look's last line carries it" "nothing	every ready issue is waiting on something (2 held), so there is no goal to start" "$(wake_decision "$eh_out" '')"
eq "and so does the repeated-look line" "proposed 3 times running with nothing started: every ready issue is waiting on something (2 held), so there is no goal to start" \
  "$(wake_repeat_note 3 "$(wake_decision "$eh_out" '' | cut -f2)")"
printf '2026-10-31T07:40:00Z\tmaya-drive\tProposed next round: nothing to start.\\n<!-- sipnship-proposal {"status":"proposed","units":[],"held":[{"issues":[214],"why":"Waits for the seed list"},{"issues":[223,226],"why":"Waits for the seed list"}]} -->\n' > "$eh_dir/comments"
mv "$eh_dir/.scratch/drive/plan.txt" "$eh_dir/.scratch/drive/plan.was"
eq "a published round with every unit held, and no earlier proposal, counts what it lists as held" \
  "nothing: every ready issue is waiting on something (3 held), so there is no goal to start" "$(eh_run)"
printf '#!/bin/sh\necho posted >> "%s/posted"\n' "$eh_dir" > "$eh_dir/bin/post"; chmod +x "$eh_dir/bin/post"
printf '99\n2026-10-31T07:40:00Z\nno\n' > "$eh_dir/.scratch/drive/reply-answer.txt"
(cd "$eh_dir" && REPLY_ANSWER_POST="$eh_dir/bin/post" sh "$root/scripts/drive/reply-answer.sh" "$eh_want")
eq "no answer is posted as though a person's reply approved nothing" "0" "$(cat "$eh_dir/posted" 2>/dev/null | grep -c .)"

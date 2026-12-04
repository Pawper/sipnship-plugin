section 'rule switches in the hooks'
. "$root/hooks/scripts/rule-switch.sh"
rs_h="$root/hooks/scripts"
rs_proj=$(mktemp -d)
mkdir -p "$rs_proj/.claude" "$rs_proj/scripts/ci" "$rs_proj/.scratch"
git -C "$rs_proj" init -q
rs_dir=$rs_proj
rs_n=0
rs_sw() { printf '%s\n' "$rs_dir/.claude/rules-off.txt"; }
rs_set() { mkdir -p "$rs_dir/.claude"; printf '%s\n' "$@" > "$(rs_sw)"; }
rs_none() { if [ -e "$(rs_sw)" ]; then rs_n=$((rs_n + 1)); mv "$(rs_sw)" "$rs_dir/.claude/aside-$rs_n"; fi; }
rs_logs() { cat "$rs_dir/.scratch/hooks-off.log" 2>/dev/null; }
rs_last() { rs_logs | tail -n 1 | awk -F'\t' '{ print $2 " " $3 }'; }
# rs_exit HOOK JSON: the hook's exit code, run inside rs_dir.
rs_exit() { printf '%s' "$2" | (cd "$rs_dir" && CLAUDE_PROJECT_DIR="$rs_dir" sh "$rs_h/$1.sh" >/dev/null 2>&1; echo $?); }

# rule_on itself
rs_none
eq "no switches file: the rule is on" "on" "$(RULES_OFF_FILE=$(rs_sw) rule_on never-delete && echo on || echo off)"
rs_set 'generated-pages 2026-11-02'
eq "a rule not named is on" "on" "$(RULES_OFF_FILE=$(rs_sw) rule_on never-delete && echo on || echo off)"
eq "a rule named is off" "off" "$(RULES_OFF_FILE=$(rs_sw) rule_on generated-pages && echo on || echo off)"
printf '%s\r\n' '# Maya turned this off' 'generated-pages 2026-11-02' > "$(rs_sw)"
eq "a comment and a Windows line end change nothing" "off" "$(RULES_OFF_FILE=$(rs_sw) rule_on generated-pages && echo on || echo off)"
rs_set 'generated-pages-extra 2026-11-02'
eq "an id that only starts like the rule does not turn it off" "on" "$(RULES_OFF_FILE=$(rs_sw) rule_on generated-pages && echo on || echo off)"
eq "a folder where the file should be leaves the rule on" "on" "$(RULES_OFF_FILE=$rs_proj/.claude rule_on generated-pages && echo on || echo off)"

# Each hook refuses with no file, with a file naming other rules and with a
# file it cannot read; with its own rule off it lets the call through and
# notes that, and only then.
rs_hooks=0
rs_case() {
  rc_id=$1; rc_hook=$2; rc_json=$3
  rs_none
  eq "$rc_hook refuses with no switches file" "2" "$(rs_exit "$rc_hook" "$rc_json")"
  rs_set 'numbering 2026-11-02'
  eq "$rc_hook refuses while only other rules are off" "2" "$(rs_exit "$rc_hook" "$rc_json")"
  rs_none; mkdir "$(rs_sw)"
  eq "$rc_hook refuses when the file cannot be read" "2" "$(rs_exit "$rc_hook" "$rc_json")"
  rs_n=$((rs_n + 1)); mv "$(rs_sw)" "$rs_dir/.claude/aside-$rs_n"
  rc_before=$(rs_logs | wc -l | tr -d ' ')
  rs_set "$rc_id 2026-11-02"
  eq "$rc_hook lets the call through when $rc_id is off" "0" "$(rs_exit "$rc_hook" "$rc_json")"
  eq "$rc_hook notes what it let through" "$rc_hook $rc_id" "$(rs_last)"
  eq "$rc_hook notes exactly one line" "$((rc_before + 1))" "$(rs_logs | wc -l | tr -d ' ')"
  rs_hooks=$((rs_hooks + 1))
}
: > "$rs_proj/scripts/ci/merge-queue.sh"
printf '#!/bin/sh\necho "the beds are too long" >&2\nexit 1\n' > "$rs_proj/scripts/ci/checks-local.sh"
git -C "$rs_proj" checkout -q -b rooftop-beds
rs_case never-delete block-delete '{"command":"rm -rf old-beds","description":"x"}'
rs_case never-force-push block-force-push '{"command":"git push --force origin rooftop-beds","description":"x"}'
rs_case tests-one-file block-full-test-sweep '{"command":"npm test","description":"x"}'
rs_case generated-pages block-generated-page '{"file_path":"STATUS.md"}'
rs_case issue-has-state require-state-label '{"command":"gh issue create --title Water-the-roof --body x","description":"x"}'
rs_case land-through-queue require-batch-merge '{"command":"gh pr merge 5","description":"x"}'
rs_case work-has-ending block-loose-ends '{"command":"gh pr close 5","description":"closing"}'
rs_case work-has-ending block-loose-ends '{"command":"git worktree add --detach ../beds","description":"adding"}'
rs_case shell-says-what block-loose-ends '{"command":"ls beds"}'
rs_case agent-model require-agent-model '{"tool_name":"Agent","subagent_type":"general-purpose","description":"Find the watering plan","prompt":"find the watering plan file","model":""}'
rs_case quick-checks require-local-checks "{\"command\":\"git push origin rooftop-beds\",\"cwd\":\"$rs_proj\"}"
eq "every hook but two is asked, one case each" "11" "$rs_hooks"

# The budget hook refuses only when the budget is low.
rs_budget() { printf '%s\t%s\t5000\t%s\t4000\t5000\t0\n' "$(date +%s)" "$1" "$(( $(date +%s) + 600 ))" > "$rs_proj/.scratch/gh-budget.txt"; }
rs_none; rs_budget 100
eq "require-gh-budget refuses with the budget low" "2" "$(rs_exit require-gh-budget '{"command":"gh issue list","description":"x"}')"
rs_budget 100; rs_set 'github-budget 2026-11-02'
eq "require-gh-budget lets the call through when github-budget is off" "0" "$(rs_exit require-gh-budget '{"command":"gh issue list","description":"x"}')"
eq "require-gh-budget notes it" "require-gh-budget github-budget" "$(rs_last)"
rs_budget 4000
rs_cnt=$(rs_logs | wc -l | tr -d ' ')
rs_exit require-gh-budget '{"command":"gh issue list","description":"x"}' >/dev/null
eq "with the budget fine, an off rule notes nothing" "$rs_cnt" "$(rs_logs | wc -l | tr -d ' ')"

# REST (#2558): with few REST requests left, a read waits and a write goes through.
rs_none
printf '%s\t4000\t5000\t%s\t90\t5000\t%s\n' "$(date +%s)" "$(( $(date +%s) + 600 ))" "$(( $(date +%s) + 600 ))" > "$rs_proj/.scratch/gh-budget.txt"
eq "a REST read is refused with the REST budget low" "2" "$(rs_exit require-gh-budget '{"command":"gh api repos/{owner}/{repo}/issues/7","description":"x"}')"
eq "a REST write goes through with the REST budget low" "0" "$(rs_exit require-gh-budget '{"command":"gh api -X POST repos/{owner}/{repo}/issues/7/comments -F body=@.scratch/b.md","description":"x"}')"
eq "the budget's own reading goes through" "0" "$(rs_exit require-gh-budget '{"command":"gh api rate_limit","description":"x"}')"
# The checks script and the board read count their own calls inside the script, so the hook adds none of its own for them (#3430).
rs_hl=$(mktemp); rs_budget 4000
SIPNSHIP_BUDGET_LOG=$rs_hl rs_exit require-gh-budget '{"command":"sh scripts/pr-checks.sh 7","description":"x"}' >/dev/null
SIPNSHIP_BUDGET_LOG=$rs_hl rs_exit require-gh-budget '{"command":"sh hooks/scripts/board-now.sh","description":"x"}' >/dev/null
SIPNSHIP_BUDGET_LOG=$rs_hl rs_exit require-gh-budget '{"command":"sh scripts/ci/merge-queue.sh --drain","description":"x"}' >/dev/null
eq "the hook counts the queue's command but not the checks script's or the board read's" "queue" "$(grep '^C' "$rs_hl" | cut -f3 | tr '
' ' ' | sed 's/ $//')"
rs_budget 4000

# A hook that holds two rules still refuses the one that is on.
rs_set 'work-has-ending 2026-11-02'
eq "with work-has-ending off, a call with no description is still refused" "2" "$(rs_exit block-loose-ends '{"command":"ls beds"}')"
rs_set 'shell-says-what 2026-11-02'
eq "with shell-says-what off, a closed pull request is still refused" "2" "$(rs_exit block-loose-ends '{"command":"gh pr close 5","description":"closing"}')"

# The clean folder, in a linked worktree with a file left in it.
rs_main=$(mktemp -d); rs_wt=$(mktemp -d)
git -C "$rs_main" init -q
: > "$rs_main/beds.txt"
git -C "$rs_main" add -A
git -C "$rs_main" -c user.name=Maya -c user.email=maya@example.com commit -q -m first
git -C "$rs_main" worktree add -q -b task-beds "$rs_wt"
: > "$rs_wt/herbs.txt"
rs_dir=$rs_wt
eq "require-clean-worktree refuses a folder with a loose file" "2" "$(rs_exit require-clean-worktree '{"hook_event_name":"SubagentStop"}')"
rs_set 'clean-folder 2026-11-02'
eq "require-clean-worktree lets it through when clean-folder is off" "0" "$(rs_exit require-clean-worktree '{"hook_event_name":"SubagentStop"}')"
eq "require-clean-worktree notes it" "require-clean-worktree clean-folder" "$(rs_last)"
rs_dir=$rs_proj


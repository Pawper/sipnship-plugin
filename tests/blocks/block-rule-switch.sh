section 'block-rule-switch'
# Defines what it uses, so it passes alone as well as inside its part.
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
rs_exit() { printf '%s' "$2" | (cd "$rs_dir" && CLAUDE_PROJECT_DIR="$rs_dir" sh "$rs_h/$1.sh" >/dev/null 2>&1; echo $?); }
rs_refuse() { eq "refused: $1" "yes" "$([ -n "$(rule_switch_reason "$1")" ] && echo yes || echo no)"; }
rs_allow() { eq "allowed: $1" "no" "$([ -n "$(rule_switch_reason "$1")" ] && echo yes || echo no)"; }
rs_refuse 'gh variable set RULES_OFF --body "never-delete 2026-11-03"'
rs_refuse 'gh variable set RULES_LOCKS --body released'
rs_refuse 'gh variable delete RULES_OFF'
rs_refuse 'gh api -X PATCH repos/Pawper/rooftop-garden/actions/variables/RULES_OFF -f value=x'
rs_refuse 'gh api repos/Pawper/rooftop-garden/actions/variables -f name=RULES_LOCKS -f value=released'
rs_refuse 'gh api --method=POST repos/Pawper/rooftop-garden/actions/variables/RULES_OFF'
rs_refuse 'echo never-delete 2026-11-03 >> .claude/rules-off.txt'
rs_refuse 'sed -i s/never-delete// .claude/rules-off.txt'
rs_refuse 'mv .claude/rules-off.txt.new .claude/rules-off.txt'
rs_refuse 'cd beds && printf x | tee .claude/rules-off.txt'
rs_refuse 'sh scripts/rules.sh off never-delete "the beds"'
rs_refuse 'sh scripts/rules.sh on never-delete'
rs_allow 'gh variable list'
rs_allow 'gh variable set DEPLOY_TIMING --body night'
rs_allow 'gh api repos/Pawper/rooftop-garden/actions/variables/RULES_OFF'
rs_allow 'cat .claude/rules-off.txt'
rs_allow 'git add .claude/rules-off.txt'
rs_allow 'git commit -m "notes on RULES_OFF"'
rs_allow 'sh scripts/rules.sh build'
rs_allow 'sh scripts/rules.sh check'
eq "a Windows path to the switches file is the file" ".claude/rules-off.txt" "$(rule_switch_path_reason 'C:\Users\Maya\beds\.claude\rules-off.txt' | sed 's|.*/\.claude/|.claude/|')"
eq "another file is not" "" "$(rule_switch_path_reason 'C:/Users/Maya/beds/rules.txt')"
rs_none
eq "the hook refuses a variable set" "2" "$(rs_exit block-rule-switch '{"command":"gh variable set RULES_OFF --body x","description":"x"}')"
eq "the hook refuses an edit of the switches file" "2" "$(rs_exit block-rule-switch '{"file_path":".claude/rules-off.txt"}')"
eq "the hook lets an ordinary command through" "0" "$(rs_exit block-rule-switch '{"command":"ls beds","description":"x"}')"
eq "the hook lets an ordinary edit through" "0" "$(rs_exit block-rule-switch '{"file_path":"beds/README.md"}')"
rs_set 'never-delete 2026-11-02'
eq "the hook has no switch: it refuses with a rule off" "2" "$(rs_exit block-rule-switch '{"command":"gh variable set RULES_OFF --body x","description":"x"}')"
eq "it is registered for edits, and for Bash through the Node program" "1 1" "$(grep -c 'block-rule-switch.sh' "$root/hooks/hooks.json") $(grep -c "'block-rule-switch'" "$root/hooks/node/checks.js")"


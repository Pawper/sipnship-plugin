section 'the rules guard'
rc_lib="$root/templates/scripts/ci/rules-lib.sh"
rg=$(mktemp -d)
rg_run() { (cd "$rg" && RULES_OFF="$1" RULES_LOCKS="$2" sh "$root/templates/scripts/ci/rules-guard.sh" base HEAD 2>&1; echo "exit $?"); }
git -C "$rg" init -q
mkdir -p "$rg/.claude" "$rg/scripts/ci"
cp "$rc_lib" "$rg/scripts/ci/rules-lib.sh"
printf '%s\n' 'id: never-delete' 'locked: yes' '' 'id: numbering' 'locked: no' > "$rg/.claude/rules.txt"
: > "$rg/beds.txt"
git -C "$rg" add -A
git -C "$rg" -c user.name=Maya -c user.email=maya@example.com commit -q -m first
git -C "$rg" tag base
cp "$root/templates/scripts/ci/rules-guard.sh" "$rg/scripts/ci/rules-guard.sh"
eq "a pull request that leaves the file alone passes, whatever the variable says" "The rule switches are unchanged.
exit 0" "$(rg_run 'numbering' '')"
printf '%s\n' 'numbering 2026-11-03' > "$rg/.claude/rules-off.txt"
git -C "$rg" add -A
git -C "$rg" -c user.name=Maya -c user.email=maya@example.com commit -q -m second
eq "a file that matches the variable passes" "The rule switches match the ones set in the app.
exit 0" "$(rg_run 'numbering' '')"
eq "a file that differs from the variable fails" "1" "$(rg_run '' '' | tail -n 1 | sed 's/exit //')"
eq "and says it was edited by hand" "1" "$(rg_run '' '' | grep -c 'never by editing the file')"
eq "a variable naming more than the file fails too" "1" "$(rg_run 'numbering spec' '' | tail -n 1 | sed 's/exit //')"
printf '%s\n' 'never-delete 2026-11-03' > "$rg/.claude/rules-off.txt"
git -C "$rg" add -A
git -C "$rg" -c user.name=Maya -c user.email=maya@example.com commit -q -m third
eq "a locked rule off, the variable agreeing, the locks on, fails" "1" "$(rg_run 'never-delete' '' | tail -n 1 | sed 's/exit //')"
eq "and names the rule and the locks" "1" "$(rg_run 'never-delete' '' | grep -c 'locked rule (never-delete) while the safety locks are on')"
eq "the same with the locks released passes" "The rule switches match the ones set in the app.
exit 0" "$(rg_run 'never-delete' 'released')"
eq "with no variables in the environment it leaves the check to CI" "The rule switches changed; the variables are read in CI, so they are checked there.
exit 0" "$(cd "$rg" && env -u RULES_OFF -u RULES_LOCKS sh scripts/ci/rules-guard.sh base HEAD 2>&1; echo "exit $?")"
eq "the rules step runs the guard on pull requests, in the workflow and its template" "1" "$(grep -c 'rules-guard.sh' "$root/templates/.github/workflows/ci.yml")"


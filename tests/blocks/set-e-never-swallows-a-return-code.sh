section 'set -e never swallows a return code'
eq "no bare msg=\$(f); code=\$? in the queue" "0" "$(grep -c '=\$([^)]*); *code=\$?' "$mq_all")"
eq "a pending run says it is waiting, in both waits" "2" "$(grep -cF 'code=0; msg=$(diagnose "$run_id") || code=$?' "$mq_all")"
eq "the drain drops what settling merged or closed" "1" "$(grep -c 'drop_members "$listed" "$members $settled"' "$mq_all")"
eq "a batch skips a pull request already merged" "1" "$(grep -c '"skipped" "already merged"' "$mq_all")"
eq "settled batch and its members leave the list" "301	false	sha	main" "$(drop_members "$(printf '301\tfalse\tsha\tmain\n320\tfalse\tsha\tmain\n328\tfalse\tsha\tmain')" ' 328 320')"
eq "a batch of one merges serially" "1" "$(grep -c 'merging it serially instead of opening a batch of one' "$mq_all")"
sn_dir=$(mktemp -d)
printf 'jobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n      - name: Plant the beds\n        run: echo beds\n      - run: echo unnamed\n  b:\n    steps:\n      - name: Water\n        run: echo water\n' > "$sn_dir/bad.yml"
printf 'jobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n      - name: Plant the beds\n        run: echo beds\n' > "$sn_dir/good.yml"
eq "a workflow step that runs a script with no name fails the check, naming its line" "1 bad.yml:7" "$(sh "$root/templates/scripts/ci/step-names-check.sh" "$sn_dir/bad.yml" >/dev/null 2>"$sn_dir/err"; echo "$? $(grep -o 'bad.yml:[0-9]*' "$sn_dir/err")")"
eq "named steps, and a step that only uses an action, pass" "0" "$(sh "$root/templates/scripts/ci/step-names-check.sh" "$sn_dir/good.yml" >/dev/null 2>&1; echo $?)"
eq "the checks job runs it, here and in the template" "1 1" "$(grep -c 'step-names-check.sh' "$root/../.github/workflows/ci.yml") $(grep -c 'step-names-check.sh' "$root/templates/.github/workflows/ci.yml")"
eq "worktrees.sh never stops without a word" "1" "$(grep -c 'stopped with exit \$rc at' "$root/templates/scripts/worktrees.sh")"
eq "no loop in worktrees.sh ends on a bare test" "0" "$(grep -c '^ *\[ [^]]*\] && printf' "$root/templates/scripts/worktrees.sh")"
eq "close says a pull request was already closed" "1" "$(grep -c 'was already closed; added the reason' "$root/templates/scripts/worktrees.sh")"
eq "close reads and closes over REST" "0" "$(grep -c 'gh pr view\|gh pr close' "$root/templates/scripts/worktrees.sh")"
# #2871's audit of every function in halve.sh for the same shape (a pipe
# ending in grep -c or grep -o that returns nonzero on an empty, legitimate
# answer): the two more it found, beside redmain_found's own run-link read
# (tested with its block, above).
eq "batch_red's member count never aborts the batch when none are carried" "1" "$(sed -n '/^batch_red()/,/^}/p' "$root/templates/scripts/ci/queue/halve.sh" | grep -c 'grep -c \.) || true')"
eq "batch_suspect's main-commit lookup never aborts when the base ref is not fetched" "1" "$(sed -n '/^batch_suspect()/,/^}/p' "$root/templates/scripts/ci/queue/halve.sh" | grep -c "rev-parse.*|| true")"
eq "the project's halve.sh and the plugin's shipped copy still match" "0" "$(diff "$root/templates/scripts/ci/queue/halve.sh" "$root/../scripts/ci/queue/halve.sh" | wc -l | tr -d ' ')"




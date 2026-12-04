section 'status check'
proj=$(mktemp -d)
cp -R "$root/templates/status" "$proj/status"
check=$(cd "$proj" && sh status/check.sh 2>&1; echo "exit $?")
eq "missing page fails" "STATUS.md is missing: run sh status/build.sh and commit the result.
exit 1" "$check"
(cd "$proj" && sh status/build.sh >/dev/null)
check=$(cd "$proj" && sh status/check.sh 2>&1; echo "exit $?")
eq "fresh page passes" "STATUS.md is current.
exit 0" "$check"
printf 'name: New\nstate: not started\n' > "$proj/status/stubs/new.md"
check=$(cd "$proj" && sh status/check.sh 2>&1; echo "exit $?")
eq "stale page fails" "STATUS.md is stale: run sh status/build.sh and commit the result.
exit 1" "$check"


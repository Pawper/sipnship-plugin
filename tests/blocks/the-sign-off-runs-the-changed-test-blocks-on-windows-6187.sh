section 'the sign off runs the changed test blocks on windows where main is checked'
# A change whose parts passed on the Linux machine, and the sign-off on a Windows one (#6187): the test block the
# change edits is run there, so one that fails only on Windows never lands. A small repository of Maya's
# rooftop-garden app with its own suite; uname stands in for the system the sign-off runs on.
os_d=$(mktemp -d); os_r=$os_d/repo; os_ci=$os_d/ci
mkdir -p "$os_r/app/tests/blocks" "$os_ci"
# The suite: run.sh --block NAME runs the block whose section line names it, and writes down what it saw.
cat > "$os_r/app/tests/run.sh" <<'OSEOF'
section() { :; }
printf '%s|%s|%s\n' "$2" "${GH_TOKEN:-none}" "${SECRETS_JSON:-none}" >> "$OS_RAN"
for f in tests/blocks/*.sh; do grep -q "^section '$2'" "$f" && { . "./$f"; exit $?; }; done
exit 3
OSEOF
printf "section 'beds are watered'\nfalse\n" > "$os_r/app/tests/blocks/water.sh"
printf "section 'beds have names'\ntrue\n" > "$os_r/app/tests/blocks/names.sh"
( cd "$os_r" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false \
  && git add -A && git commit -q -m beds && printf '# more\n' >> app/tests/blocks/names.sh && git commit -q -am names ) >/dev/null 2>&1
# os_sign SYSTEM: the sign-off's words for a change whose one part passed, in the repository as it stands.
os_sign() {
  : > "$os_d/ran"
  ( cd "$os_r" && . "$root/templates/scripts/ci/dispatched-part.sh"
    here=$os_ci one=signoff needed=checks sha=abc run_url="" base="" base_ref=main OS_RAN=$os_d/ran OS_SYS=$1; export OS_RAN
    uname() { echo "$OS_SYS"; }
    say() { :; }
    gh() { printf 'CI part: checks\tsuccess\t\tPassed\n'; }
    verdict() { printf '%s|%s\n' "$1" "$2"; exit 0; }
    GH_TOKEN=tok SECRETS_JSON=secret; export GH_TOKEN SECRETS_JSON
    part_plan ) 2>/dev/null
}
printf 'shell-1\n' > "$os_ci/linux-parts.txt"
eq "a changed block that passes on Windows: passed, and it ran without the sign-in or the secrets" "success|Passed: checks. beds have names|none|none" \
  "$(os_sign MINGW64_NT-10.0) $(cat "$os_d/ran")"
( cd "$os_r" && printf '# more\n' >> app/tests/blocks/water.sh && git commit -q -am water ) >/dev/null 2>&1
eq "a changed block that fails on Windows: the change is red and says where and which" "failure|Fails on Windows, where main is checked: beds are watered" "$(os_sign MINGW64_NT-10.0)"
eq "the block the change did not edit is not run" "1" "$(grep -c . "$os_d/ran")"
eq "a sign-off that is not on Windows runs nothing" "success|Passed: checks. 0" "$(os_sign Linux) $(grep -c . "$os_d/ran")"
printf '# none\n' > "$os_ci/linux-parts.txt"
eq "a project with no part on a Linux machine runs nothing" "success|Passed: checks. 0" "$(os_sign MINGW64_NT-10.0) $(grep -c . "$os_d/ran")"
eq "the repository and the template sign off alike" "same" "$(cmp -s "$root/../scripts/ci/dispatched-part.sh" "$root/templates/scripts/ci/dispatched-part.sh" && echo same)"
rm -rf "$os_d"

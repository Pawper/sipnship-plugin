section 'the delete check'
dc="$root/templates/scripts/ci/delete-check.sh"
dr=$(mktemp -d)
git -C "$dr" init -q
git -C "$dr" config user.email t@example.com
git -C "$dr" config user.name t
printf 'one\ntwo\nthree\nfour\nfive\n' > "$dr/a.txt"
printf 'keep\n' > "$dr/b.txt"
git -C "$dr" add -A
git -C "$dr" commit -q -m base
base_sha=$(git -C "$dr" rev-parse HEAD)
git -C "$dr" mv a.txt moved.txt
git -C "$dr" commit -q -m move
move_sha=$(git -C "$dr" rev-parse HEAD)
git -C "$dr" rm -q b.txt
git -C "$dr" commit -q -m remove
del_sha=$(git -C "$dr" rev-parse HEAD)
eq "a rename is not a delete" "0" "$(cd "$dr" && PR_BODY= sh "$dc" "$base_sha" "$move_sha" >/dev/null 2>&1; echo $?)"
eq "a plain delete fails" "1" "$(cd "$dr" && PR_BODY= sh "$dc" "$move_sha" "$del_sha" >/dev/null 2>&1; echo $?)"
eq "a delete with a Deletes line passes" "0" "$(cd "$dr" && PR_BODY="Closes #1
Deletes: the file was a stray copy" sh "$dc" "$move_sha" "$del_sha" >/dev/null 2>&1; echo $?)"
eq "an empty Deletes line does not pass" "1" "$(cd "$dr" && PR_BODY="Deletes:" sh "$dc" "$move_sha" "$del_sha" >/dev/null 2>&1; echo $?)"
dc_body=$(batch_pr_body "$(printf '7\tTidy\n9\tRetire a file\n')" "$(carried_refs 'Closes #3' 7)
$(carried_refs 'Closes #4
Spec: specs/001-x
Deletes: the file was a stray copy
Mock: unchanged, copy only' 9)")
eq "a batch carries a member's check lines under its number" "From #9:
Deletes: the file was a stray copy
Mock: unchanged, copy only" "$(printf '%s\n' "$dc_body" | tail -n 3)"
eq "a batch of a member that retires a file with its reason stated passes" "0" "$(cd "$dr" && PR_BODY="$dc_body" sh "$dc" "$move_sha" "$del_sha" >/dev/null 2>&1; echo $?)"
eq "a batch whose members state no reason still fails" "1" "$(cd "$dr" && PR_BODY="$(batch_pr_body "$(printf '7\tTidy\n')" "$(carried_refs 'Closes #3' 7)")" sh "$dc" "$move_sha" "$del_sha" >/dev/null 2>&1; echo $?)"
eq "a carried Mock line reads as the member's" "copy only" "$(mock_escape "$dc_body")"
eq "a single pull request's body is read as before" "0" "$(cd "$dr" && PR_BODY="Deletes: the file was a stray copy" sh "$dc" "$move_sha" "$del_sha" >/dev/null 2>&1; echo $?)"
eq "without a number no header is added" "Deletes: x" "$(carried_refs 'Deletes: x')"

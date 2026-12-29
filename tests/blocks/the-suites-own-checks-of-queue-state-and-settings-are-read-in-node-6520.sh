# The two checks a run ends with, the queue's state and the repository's git settings, are read by one Node program
# (tests/suite-guard.mjs, #6520), tried here on a repository of its own.
section 'the queue state and git settings a run must leave alone are read by one Node program (6520)'
sg_repo=$(mktemp -d); git -C "$sg_repo" init -q
sg_file="$sg_repo.guard"
guard_take "$sg_repo" "$sg_file"
git -C "$sg_repo" config --local branch.beds.remote origin
eq "a run that wrote nothing finds no queue state either time, and a branch entry is not a test's write" "absent|absent||" \
  "$(guard_check "$sg_repo" "$sg_file" | tr '\n' '|')"
git -C "$sg_repo" config --local http.https://github.com/.extraheader "AUTHORIZATION: basic not-a-real-value"
eq "a sign-in left in the settings is named, without its value" "http.https://github.com/.extraheader" \
  "$(guard_check "$sg_repo" "$sg_file" | sed -n 3p)"
guard_take "$sg_repo" "$sg_file"
eq "no value of a setting is written down" "0" "$(grep -c 'not-a-real-value' "$sg_file")"
mkdir -p "$sg_repo/.scratch/queue"; printf 'tomatoes\n' > "$sg_repo/.scratch/queue/round"
guard_take "$sg_repo" "$sg_file"
eq "a queue state left alone reads the same both times" "same" \
  "$(guard_check "$sg_repo" "$sg_file" | { IFS= read -r a; IFS= read -r b; [ "$a" = "$b" ] && echo same; })"
printf 'basil\n' >> "$sg_repo/.scratch/queue/round"
eq "a queue file written after the first reading changes the picture" "changed" \
  "$(guard_check "$sg_repo" "$sg_file" | { IFS= read -r a; IFS= read -r b; [ "$a" = "$b" ] || echo changed; })"
: > "$sg_repo/.scratch/queue/lock"
eq "a queue that takes the checkout after the first reading is noticed" "skipped" "$(guard_check "$sg_repo" "$sg_file" | sed -n 2p)"
guard_take "$sg_repo" "$sg_file"
eq "nothing is compared while a queue holds the checkout" "skipped|skipped||" \
  "$(guard_check "$sg_repo" "$sg_file" | tr '\n' '|')"
eq "a check with nothing written down fails rather than passing" "1" \
  "$(guard_check "$sg_repo" "$sg_repo.none" >/dev/null 2>&1; echo $?)"
guard_take "$sg_repo" "$sg_file"
eq "with no file of what was sent, nothing was" "" "$(guard_check "$sg_repo" "$sg_file" "$sg_repo.sent" | sed -n 4p)"
printf 'https://sipnship.dev/v1/a\nhttps://sipnship.dev/v1/b\n' > "$sg_repo.sent"
eq "what was sent to the service is named on one line" "https://sipnship.dev/v1/a https://sipnship.dev/v1/b" \
  "$(guard_check "$sg_repo" "$sg_file" "$sg_repo.sent" | sed -n 4p)"
rm -rf "$sg_repo" "$sg_file" "$sg_repo.sent"

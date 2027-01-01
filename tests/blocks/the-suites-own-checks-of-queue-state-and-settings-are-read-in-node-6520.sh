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
# The "nothing left running" check is read by the same program (#6838), tried with a stand-in for the machine's processes.
sg_alive() { node --input-type=module -e "
const { pathToFileURL } = await import('node:url'); const { spawnedAlive } = await import(pathToFileURL(process.argv[2]).href);
const up = new Set(['11', '12', '13']);
const run = { isAlive: (p) => up.has(p), idOf: (p) => (p === '12' ? 'other 1970' : 'sleep Thu 1'), end: (p) => up.delete(p), wait: () => up.delete('13') };
if (process.argv[3]) run.end = () => process.stdout.write('ended ');
process.stdout.write(spawnedAlive(process.argv[1].replace(/@/g, '\t').replace(/;/g, '\n'), '99', '98', run, 'roof.1').join('|'));
" "$1" "$parts_lib_root/tests/suite-guard.mjs" ${2:-}; }
eq "a process still the one written down is named with what started it" "11 sleep Thu 1 (started as: watering check)" "$(sg_alive '11@sleep Thu 1@roof.1@watering check')"
eq "a number that now belongs to another process is not named" "" "$(sg_alive '12@sleep Thu 1@roof.1@watering check')"
eq "the check's own shell and its parent are never named" "" "$(sg_alive '99@sleep Thu 1@roof.1@this shell;98@sleep Thu 1@roof.1@its parent')"
eq "a process that ends within the moment given is not named" "" "$(sg_alive '13@sleep Thu 1@roof.1@soil probe')"
eq "a line with no written identity ends nothing" "" "$(sg_alive '11@@roof.1@watering check' watch)"
eq "a process another run wrote down is never ended" "" "$(sg_alive '11@sleep Thu 1@shed.2@watering check' watch)"
eq "and the run's own is" "ended 11 sleep Thu 1 (started as: watering check)" "$(sg_alive '11@sleep Thu 1@roof.1@watering check' watch)"

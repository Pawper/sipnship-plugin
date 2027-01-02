section 'a folder every change adds a file to never puts all the work in one line (drive, #4922)'
# Maya's rooftop-garden plugin: every change adds a test block of its own to one folder and one line to two lists, so a
# change naming that folder shared nothing with another that names it, yet the plan held almost every change behind the one
# running and offered one agent. The project names such paths in its own file (.claude/add-only.txt); the plan reads them
# from there and its code names none.
. "$root/scripts/drive/bundle-lib.sh"
ao_run=$(printf 'Water the tomato bed by the weather\tplugin/scripts/drive/plan.sh,plugin/tests/blocks\t10\n')
ao_ready=$(printf '1\tTell Maya when the hose is left on\tplugin/hermes/checks.py,plugin/tests/blocks\n2\tName the beds by their sun\tplugin/scripts/drive/guess-lib.sh,plugin/tests/blocks,plugin/tests/blocks.list\n3\tCount the tomato plants\tplugin/scripts/drive/plan.sh,plugin/tests/blocks\n')
ao_held() { printf '%s\n' "$1" | awk -F'\t' -v n="$2" '$1 == "hold" && $2 == n { print "held" }'; }
ao_before=$(PLAN_LISTED=" 1 2 3 10" plan_units "$ao_ready" "$ao_run")
eq "on a project that names no such path, the folder holds a change behind the running one, as before" "held held held" "$(ao_held "$ao_before" 1) $(ao_held "$ao_before" 2) $(ao_held "$ao_before" 3)"
ao_after=$(PLAN_ADD_ONLY="plugin/tests/blocks plugin/tests/blocks.list plugin/tests/parts.txt" PLAN_LISTED=" 1 2 3 10" plan_units "$ao_ready" "$ao_run")
eq "a change naming only the folder or the list is never held behind the running one" "" "$(ao_held "$ao_after" 1)$(ao_held "$ao_after" 2)"
eq "a change that also changes the running one's script is still held, naming the script" "held plugin/scripts/drive/plan.sh" "$(ao_held "$ao_after" 3) $(printf '%s\n' "$ao_after" | awk -F'\t' '$1 == "hold" && $2 == 3 { s = $0; sub(/^.*\[shares: /, "", s); sub(/\].*$/, "", s); print s }')"
ao_two=$(PLAN_ADD_ONLY="plugin/tests/blocks plugin/tests/blocks.list" PLAN_LISTED=" 1 2" plan_units "$(printf '1\tTell Maya when the hose is left on\tplugin/hermes/checks.py,plugin/tests/blocks\n2\tName the beds by their sun\tplugin/scripts/drive/guess-lib.sh,plugin/tests/blocks\n')" "")
eq "two changes that only add a block each are two units, not one" "2" "$(printf '%s\n' "$ao_two" | grep -c '^unit')"
ao_no=$(PLAN_LISTED=" 1 2" plan_units "$(printf '1\tTell Maya when the hose is left on\tplugin/hermes/checks.py,plugin/tests/blocks\n2\tName the beds by their sun\tplugin/scripts/drive/guess-lib.sh,plugin/tests/blocks\n')" "")
eq "before: with no such path named, the same two were one unit" "1" "$(printf '%s\n' "$ao_no" | grep -c '^unit')"
ao_same=$(PLAN_ADD_ONLY="plugin/tests/blocks" PLAN_LISTED=" 1 2" plan_units "$(printf '1\tTell Maya when the hose is left on\tplugin/tests/blocks/hose.sh\n2\tName the beds by their sun\tplugin/tests/blocks/hose.sh\n')" "")
eq "two changes to the same block are still one unit" "1" "$(printf '%s\n' "$ao_same" | grep -c '^unit')"
ao_script=$(PLAN_ADD_ONLY="plugin/tests/blocks" PLAN_LISTED=" 1 2" plan_units "$(printf '1\tTell Maya when the hose is left on\tplugin/scripts/drive/plan.sh,plugin/tests/blocks\n2\tName the beds by their sun\tplugin/scripts/drive/plan.sh,plugin/tests/blocks\n')" "")
eq "two changes to the same script are still one unit" "1" "$(printf '%s\n' "$ao_script" | grep -c '^unit')"
ao_w1=$(PLAN_LISTED=" 1 10" plan_units "$(printf '1\tTell Maya when the hose is left on\tplugin/hermes/a.py,plugin/scripts/drive/plan.sh,plugin/scripts/drive/guess-lib.sh\n')" "$(printf 'Water the tomato bed by the weather\tplugin/scripts/drive/guess-lib.sh,plugin/scripts/drive/plan.sh\t10\n')" | grep -o 'shares: [^]]*')
ao_w2=$(PLAN_LISTED=" 1 10" plan_units "$(printf '1\tTell Maya when the hose is left on\tplugin/scripts/drive/plan.sh,plugin/scripts/drive/guess-lib.sh\n')" "$(printf 'Water the tomato bed by the weather\tplugin/scripts/drive/plan.sh,plugin/scripts/drive/guess-lib.sh\t10\n')" | grep -o 'shares: [^]]*')
eq "a hold names the first shared path by name, so two looks word it alike" "shares: plugin/scripts/drive/guess-lib.sh shares: plugin/scripts/drive/guess-lib.sh" "$ao_w1 $ao_w2"
eq "the plan reads the project's own file and names no path itself" "1 0" "$(grep -c 'PLAN_ADD_ONLY=$(add_only_paths)' "$root/scripts/drive/plan.sh") $(grep -c 'tests/blocks' "$root/scripts/drive/bundle-lib.sh")"
# A list every change adds a line to is found from the history alone, with nothing for the project to set up (#7376).
. "$root/scripts/drive/add-only-lib.sh"
ao_log=$(printf '1\t0\tscripts/ci/mocks.txt\n5\t2\tsrc/beds.ts\n\n1\t0\tscripts/ci/mocks.txt\n3\t0\tsrc/hose.ts\n1\t1\tdesign/plants.txt\n\n2\t0\tscripts/ci/mocks.txt\n3\t0\tsrc/hose.ts\n1\t0\tdesign/plants.txt\n3\t0\tsrc/hose.ts\n1\t0\tdesign/plants.txt\n1\t0\tnotes.txt\n')
eq "a list changed three times by added lines only is one; code, a list that loses lines and a new one are not" "scripts/ci/mocks.txt" "$(add_only_lists "$ao_log")"
ao_four=$(printf '1\tShow the watering screen\tpackages/web/src/water.ts,scripts/ci/mocks.txt\n2\tCount the tomato plants\tplugin/hermes/checks.py,scripts/ci/mocks.txt\n3\tName the beds by their sun\tsrc/beds.ts,scripts/ci/mocks.txt\n4\tOnly add a screen to the list\tscripts/ci/mocks.txt\n')
ao_bare=$(without_add_only "$ao_four" "scripts/ci/mocks.txt")
eq "the list is left out of every issue that names other files, and kept by one that names only it" "1 1" "$(printf '%s\n' "$ao_bare" | grep -c 'mocks.txt') $(printf '%s\n' "$ao_bare" | grep -c '^4.*mocks.txt')"
eq "four unrelated changes that share only a list are four agents" "4" "$(PLAN_ADD_ONLY="scripts/ci/mocks.txt" plan_units "$ao_bare" "" | grep -c '^unit')"
eq "before: with the list read as a shared file they were one" "1" "$(plan_units "$ao_four" "" | grep -c '^unit')"
unset -f ao_held

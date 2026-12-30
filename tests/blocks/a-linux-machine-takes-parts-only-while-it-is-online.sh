section 'a Linux machine takes parts only while it is online'
# A project that has a build machine inside its Linux names the test parts that run there, and ci.yml sends
# them only while that machine is online and idle; every part runs where it always ran otherwise. Maya's
# rooftop-garden app has the parts "beds", "trellis" and "compost"; the beds and the compost go to the Linux
# machine. gh is a stand-in that lists the runners the garden's repository would show.
lm="$root/templates/scripts/ci/linux-machine.sh"
lm_dir=$(mktemp -d)
printf '# the parts that run on the Linux machine\nbeds\ncompost  # slow in Windows\n' > "$lm_dir/parts.txt"
: > "$lm_dir/none.txt"
mkdir -p "$lm_dir/bin"
cat > "$lm_dir/bin/gh" <<'LMGH'
#!/bin/sh
[ "${LM_GH_FAILS:-}" = yes ] && exit 1
printf '%b' "${LM_RUNNERS:-}"
LMGH
chmod +x "$lm_dir/bin/gh"
lm_split() { LINUX_PARTS_FILE=$1 LINUX_ONLINE=$2 sh "$lm" split '["beds","trellis","compost"]' | paste -sd' ' -; }
lm_online() { PATH="$lm_dir/bin:$PATH" GH_TOKEN=${LM_TOKEN-t} GITHUB_REPOSITORY=maya/garden LINUX_PARTS_FILE=${LM_FILE:-$lm_dir/parts.txt} sh "$lm" online; }
eq "while the machine is online the listed parts go to it and the rest stay" 'win=["trellis"] linux=["beds","compost"]' "$(lm_split "$lm_dir/parts.txt" yes)"
eq "while it is not, every part runs where it always ran" 'win=["beds","trellis","compost"] linux=[]' "$(lm_split "$lm_dir/parts.txt" no)"
eq "a project with no list keeps every part, machine or not" 'win=["beds","trellis","compost"] linux=[]' "$(lm_split "$lm_dir/none.txt" yes)"
eq "no parts stay no parts" 'win=[] linux=[]' "$(LINUX_ONLINE=yes LINUX_PARTS_FILE=$lm_dir/parts.txt sh "$lm" split '[]' | paste -sd' ' -)"
eq "an idle online machine with the Linux label is online" "yes" "$(LM_RUNNERS='garden-7\tonline\tfalse\tself-hosted,linux,linux-build\n' lm_online)"
eq "a busy one is not, so a part never waits behind another" "no" "$(LM_RUNNERS='garden-7\tonline\ttrue\tself-hosted,linux,linux-build\n' lm_online)"
eq "a busy one is read again for the wait it is given, and an idle moment then counts" "yes" "$(printf '#!/bin/sh\nn=$(cat "$LM_COUNT" 2>/dev/null || echo 0); echo $((n+1)) > "$LM_COUNT"\nif [ "$n" -ge 1 ]; then printf "garden-7\\tonline\\tfalse\\tlinux-build\\n"; else printf "garden-7\\tonline\\ttrue\\tlinux-build\\n"; fi\n' > "$lm_dir/bin/gh"; rm -f "$lm_dir/count"; LM_COUNT="$lm_dir/count" LINUX_IDLE_WAIT=5 LINUX_IDLE_STEP=1 lm_online)"
eq "a busy one is still no when no wait is given" "no" "$(LINUX_IDLE_WAIT= LM_COUNT="$lm_dir/count0" lm_online)"
printf '#!/bin/sh\n[ "${LM_GH_FAILS:-}" = yes ] && exit 1\nprintf "%%b" "${LM_RUNNERS:-}"\n' > "$lm_dir/bin/gh"
# Main's own check (#6880): a busy Linux machine counts, so its listed parts wait for Linux; only none online is no.
eq "for main's own check a busy machine counts, without waiting" "yes" "$(LINUX_BUSY_OK=yes LINUX_IDLE_WAIT=60 LM_RUNNERS='garden-7\tonline\ttrue\tself-hosted,linux,linux-build\n' lm_online)"
eq "and with none online its parts run where they always ran" "no" "$(LINUX_BUSY_OK=yes LM_RUNNERS='garden-7\toffline\tfalse\tself-hosted,linux,linux-build\ngarden-1\tonline\tfalse\tself-hosted,windows\n' lm_online)"
lm_share() { PATH="$lm_dir/bin:$PATH" GH_TOKEN=t GITHUB_REPOSITORY=maya/garden sh "$lm" share ${1:-}; }
lm_shed='garden-1\tonline\ttrue\tself-hosted,windows\ngarden-2\tonline\tfalse\tself-hosted,windows\nshed-1\tonline\ttrue\tself-hosted,linux,linux-build\nshed-2\tonline\tfalse\tself-hosted,linux,linux-build\nshed-3\tonline\tfalse\tself-hosted,linux,linux-build\n'
eq "main's check runs on one machine of each kind fewer than are online" "1 2" "$(LM_RUNNERS=$lm_shed lm_share) $(LM_RUNNERS=$lm_shed lm_share linux)"
eq "and on the one there is" "1" "$(LM_RUNNERS='shed-1\tonline\tfalse\tself-hosted,linux,linux-build\n' lm_share linux)"
eq "an offline one is not" "no" "$(LM_RUNNERS='garden-7\toffline\tfalse\tself-hosted,linux,linux-build\n' lm_online)"
eq "a Windows machine without the label is not" "no" "$(LM_RUNNERS='garden-1\tonline\tfalse\tself-hosted,windows,x64\n' lm_online)"
eq "a read that fails, or no token, or an empty list says no" "no no no" "$(LM_GH_FAILS=yes lm_online) $(LM_TOKEN= LM_RUNNERS='garden-7\tonline\tfalse\tlinux-build\n' lm_online) $(LM_FILE=$lm_dir/none.txt LM_RUNNERS='garden-7\tonline\tfalse\tlinux-build\n' lm_online)"
# A job that is not a test part, the quick checks, is placed by its name in the same list and the same read.
lm_placed() { LINUX_PARTS_FILE=$1 LINUX_ONLINE=$2 sh "$lm" placed "$3"; }
printf 'checks\n' > "$lm_dir/withchecks.txt"
eq "the quick checks go to the Linux machine only when they are listed and it is online" "yes no no no" \
  "$(lm_placed "$lm_dir/withchecks.txt" yes checks) $(lm_placed "$lm_dir/withchecks.txt" no checks) $(lm_placed "$lm_dir/parts.txt" yes checks) $(lm_placed "$lm_dir/none.txt" yes checks)"
# The Linux door (#4984): one entry point, one word back. A listed job goes through only while a Linux machine is online
# and idle; an unlisted one, or any with the machine off, stays on Windows; with no name it is the machine's own state.
lm_door() { LINUX_PARTS_FILE=$1 LINUX_ONLINE=$2 sh "$lm" door ${3:-}; }
eq "the door says linux for a listed job while the machine is online, windows otherwise" "linux windows windows windows" \
  "$(lm_door "$lm_dir/withchecks.txt" yes checks) $(lm_door "$lm_dir/withchecks.txt" no checks) $(lm_door "$lm_dir/withchecks.txt" yes trellis) $(lm_door "$lm_dir/none.txt" yes checks)"
eq "with no name the door answers for the machine alone" "linux windows" "$(lm_door "$lm_dir/withchecks.txt" yes) $(lm_door "$lm_dir/withchecks.txt" no)"
# The workflow: the Linux job exists beside the tests job under the same check name, asks for the label, reads its
# parts from the split, and the gate and the classify job both make that split.
lm_ci="$root/templates/.github/workflows/ci.yml"
eq "the gate counts a busy Linux machine and caps the Linux parts" "1 1 1" \
  "$(grep -c "LINUX_BUSY_OK: 'yes'" "$lm_ci") $(grep -cF 'sh scripts/ci/linux-machine.sh share linux' "$lm_ci") $(grep -cF "max-parallel: \${{ fromJSON(needs.gate.outputs.linux_max || '256') }}" "$lm_ci")"
eq "ci.yml has a Linux job named like the tests job, on the Linux label, reading the Linux parts" "1 1 2" \
  "$(grep -c '^  tests-linux:' "$lm_ci") $(grep -c 'runs-on: \[self-hosted, linux, linux-build\]' "$lm_ci") $(grep -c 'needs.classify.outputs.linux_parts || needs.gate.outputs.linux_parts' "$lm_ci")"
eq "the tests job takes only the rest, and both the gate and the classify job make the split" "2 2 2" \
  "$(grep -c 'needs.classify.outputs.win_parts || needs.gate.outputs.win_parts' "$lm_ci") $(grep -c 'sh scripts/ci/linux-machine.sh split' "$lm_ci") $(grep -c 'id: linux' "$lm_ci")"
eq "the sign-off waits for the Linux job and fails when a change's parts ran in neither" "1 1" \
  "$(grep -c 'needs: \[checks, classify, app, tests, tests-linux, screens\]' "$lm_ci") $(grep -c "needs.tests.result == 'skipped' && needs.tests-linux.result == 'skipped'" "$lm_ci")"
rm -rf "$lm_dir"
# The build's own install, type-check and production build (the "app" job) is placed the same way: by name, on
# the Linux machine while it is online and idle, on the usual machine otherwise.
lm_app=$(mktemp -d)
printf 'beds\napp\n' > "$lm_app/parts.txt"
eq "the garden's app build goes to the Linux machine only when listed and online" "yes no no" \
  "$(LINUX_PARTS_FILE=$lm_app/parts.txt LINUX_ONLINE=yes sh "$lm" placed app) $(LINUX_PARTS_FILE=$lm_app/parts.txt LINUX_ONLINE=no sh "$lm" placed app) $(LINUX_PARTS_FILE=$lm_app/parts.txt LINUX_ONLINE=yes sh "$lm" placed trellis)"
rm -rf "$lm_app"
# The sign-off (it only reads each part's word and posts one) may be listed too: it is placed by its name, and it is
# no test part, so the matrix's split never carries it into a change's run or main's.
lm_sign=$(mktemp -d)
printf 'beds\nsignoff\n' > "$lm_sign/parts.txt"
eq "the garden's sign-off goes to the Linux machine only when listed and online" "yes no no" \
  "$(LINUX_PARTS_FILE=$lm_sign/parts.txt LINUX_ONLINE=yes sh "$lm" placed signoff) $(LINUX_PARTS_FILE=$lm_sign/parts.txt LINUX_ONLINE=no sh "$lm" placed signoff) $(LINUX_PARTS_FILE=$lm_dir/../none-$$.txt LINUX_ONLINE=yes sh "$lm" placed signoff)"
eq "a listed sign-off never turns up in the split of the test parts" 'win=["trellis"] linux=["beds"]' "$(LINUX_PARTS_FILE=$lm_sign/parts.txt LINUX_ONLINE=yes sh "$lm" split '["beds","trellis"]' | paste -sd' ' -)"
rm -rf "$lm_sign"
# This repository's own workflow: the app job asks for the Linux machine when the classify job said yes, takes the
# same shell either way, and the list names it with the packages part.
lm_own="$root/../.github/workflows/ci.yml"
lm_ownlist="$root/../scripts/ci/linux-parts.txt"
if [ -f "$lm_own" ] && [ -f "$lm_ownlist" ]; then
  eq "the app job is placed by the classify job's read and keeps the Windows line as its fallback, and the list names it" "1 1 1 1 1" \
    "$(grep -c "needs.classify.outputs.app_linux == 'yes' && '\[\"self-hosted\",\"linux\",\"linux-build\"\]'" "$lm_own") $(grep -c "shell: \${{ needs.classify.outputs.app_linux == 'yes' && 'bash --noprofile" "$lm_own") $(grep -c 'placed app' "$lm_own") $(grep -cx 'app' "$lm_ownlist") $(grep -cx 'packages' "$lm_ownlist")"
fi
# The template's quick checks are placed the same way, for any project: the classify job reads the placement, the checks
# job takes the Linux machine when it said yes, and its fallback is the project's own runner and shell, written by the sync
# into the expression (RUNS_ON_JSON as the list fromJSON reads, RUN_SHELL_QUOTED as the text between its quotes).
eq "the template's checks job waits on the classify job's read and keeps the project's own line as its fallback" "1 1 1 1" \
  "$(grep -c "runs-on: \${{ fromJSON(needs.classify.outputs.checks_linux == 'yes' && '\[\"self-hosted\",\"linux\",\"linux-build\"\]' || 'RUNS_ON_JSON') }}" "$lm_ci") $(grep -c "shell: \${{ needs.classify.outputs.checks_linux == 'yes' && 'bash --noprofile --norc -eo pipefail {0}' || 'RUN_SHELL_QUOTED' }}" "$lm_ci") $(grep -c 'checks_linux: ${{ steps.linux.outputs.checks }}' "$lm_ci") $(grep -c 'sh scripts/ci/linux-machine.sh placed checks' "$lm_ci")"
lm_sync=$(
  . "$root/scripts/sync/sync-lib.sh"
  lm_tpl=$(cat "$lm_ci")
  lm_wsh="'C:\\PROGRA~1\\Git\\bin\\bash.exe --noprofile --norc -eo pipefail {0}'"
  lm_win=$(filled_text "$lm_tpl" '[self-hosted, windows]' "$lm_wsh")
  lm_hosted=$(filled_text "$lm_tpl" 'ubuntu-latest' 'bash')
  a=$(printf '%s\n' "$lm_win" | grep -c "|| '\[\"self-hosted\",\"windows\"\]') }}")
  b=$(printf '%s\n' "$lm_win" | grep -cF "|| 'C:\\PROGRA~1\\Git\\bin\\bash.exe --noprofile --norc -eo pipefail {0}' }}")
  c=$(printf '%s\n' "$lm_hosted" | grep -c "|| '\[\"ubuntu-latest\"\]') }}")
  d=$(printf '%s\n' "$lm_hosted" | grep -c "|| 'bash' }}")
  e=$(printf '%s\n' "$lm_win" | grep -E '^[ 	]*(runs-on|shell):' | grep -cw 'RUNS_ON\|RUN_SHELL\|RUNS_ON_JSON\|RUN_SHELL_QUOTED')
  f=$(same_text "$(unfill_text "$lm_win" '[self-hosted, windows]' "$lm_wsh")" "$lm_tpl" | tr -d '\n')
  g=$(same_text "$(unfill_text "$lm_hosted" 'ubuntu-latest' 'bash')" "$lm_tpl" | tr -d '\n')
  echo "$a $b $c $d $e $f $g"
)
eq "the sync writes the project's own runner and shell into the expression, leaves no placeholder, and reads it back to the template" "1 1 1 1 0 yes yes" "$lm_sync"

# Main's own check leaves one machine for the queue (#6128): six of the garden's Windows machines online, one of them
# off, two Linux build machines and the two machines kept for one job each.
ls_rows='g1\tonline\ttrue\tself-hosted,Windows\ng2\tonline\tfalse\tself-hosted,Windows,kept\ng3\tonline\ttrue\tself-hosted,Windows,pr\ng4\toffline\tfalse\tself-hosted,Windows\ng7\tonline\tfalse\tself-hosted,Linux,linux-build\nsignoff\tonline\tfalse\tsignoff\n'
ls_dir=$(mktemp -d); printf '#!/bin/sh\n[ "${LM_GH_FAILS:-}" = yes ] && exit 1\nprintf "%%b" "${LM_RUNNERS:-}"\n' > "$ls_dir/gh"; chmod +x "$ls_dir/gh"
ls_share() { PATH="$ls_dir:$PATH" GH_TOKEN=t GITHUB_REPOSITORY=maya/garden sh "$lm" share; }
eq "main's check gets one machine fewer than are online, never none, and no number when they cannot be read" "2 1 |" \
  "$(LM_RUNNERS=$ls_rows ls_share) $(LM_RUNNERS='g1\tonline\tfalse\tself-hosted,windows\n' ls_share) $(LM_GH_FAILS=yes ls_share)|"
eq "the gate says that number and the tests job keeps to it, a change's own run untouched" "1 1 1" \
  "$(grep -c 'win_max: ${{ steps.linux.outputs.win_max }}' "$lm_ci") $(grep -c 'sh scripts/ci/linux-machine.sh share)' "$lm_ci") $(grep -cF "max-parallel: \${{ fromJSON(needs.gate.outputs.win_max || '256') }}" "$lm_ci")"
rm -rf "$ls_dir"
